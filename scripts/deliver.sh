#!/usr/bin/env bash
# deliver.sh —— 交付层：生成启动器 + .desktop + 图标，写 deliver.json。
#
# 用法：
#   deliver.sh --run-dir <run-dir> --app "<名称>" --prefix <P> --exe <exe>
#              [--name <slug>] [--app-id <desktop名>] [--vdesk WxH]
#              [--icon <png>] [--launcher <已有脚本>] [--skip]
#              [--dry-run] [--yes] [--json]
#
# 为什么需要它：
#   verify 通过不等于“用户点得到”。启动器、.desktop、Icon、StartupWMClass、app_id
#   必须一致，否则会出现「图标空白 / 任务栏分裂 / 点了没反应」。本脚本把这几步固定下来，
#   并把产物写进 run-dir，route 才能从 verify 进入 evolve。
#
# 行为：
#   · 先确认 baseline.json 存在且不是 auto-fail（auto-fail 先修，不交付）。
#   · 默认 dry-run；--yes 才写 ~/.local/bin、~/.local/share/applications、icons。
#   · 启动器默认由 new-app-launcher.sh 生成；可用 --launcher 指定已有脚本。
#   · --skip 写一个 status=skipped 的 deliver.json（明确放弃桌面集成，不假装交付）。
#
# 退出码：0 成功或 dry-run；1 生成/写文件失败；2 参数错误；3 前置条件不满足（未验证/auto-fail）
# shellcheck shell=bash

set -uo pipefail
# shellcheck source=lib/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

RUN_DIR=""; APP=""; PREFIX=""; EXE=""; NAME=""; APP_ID=""; VDESK=""
ICON=""; LAUNCHER=""; SKIP=0; YES=0; JSON=0

usage() { sed -n '2,26p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while [ "$#" -gt 0 ]; do
    case "$1" in
        --run-dir)  [ "$#" -ge 2 ] || { wpa_err "--run-dir 缺少取值"; exit 2; }; RUN_DIR="$2"; shift 2 ;;
        --app)      [ "$#" -ge 2 ] || { wpa_err "--app 缺少取值"; exit 2; }; APP="$2"; shift 2 ;;
        --prefix)   [ "$#" -ge 2 ] || { wpa_err "--prefix 缺少取值"; exit 2; }; PREFIX="$2"; shift 2 ;;
        --exe)      [ "$#" -ge 2 ] || { wpa_err "--exe 缺少取值"; exit 2; }; EXE="$2"; shift 2 ;;
        --name)     [ "$#" -ge 2 ] || { wpa_err "--name 缺少取值"; exit 2; }; NAME="$2"; shift 2 ;;
        --app-id)   [ "$#" -ge 2 ] || { wpa_err "--app-id 缺少取值"; exit 2; }; APP_ID="$2"; shift 2 ;;
        --vdesk)    [ "$#" -ge 2 ] || { wpa_err "--vdesk 缺少取值"; exit 2; }; VDESK="$2"; shift 2 ;;
        --icon)     [ "$#" -ge 2 ] || { wpa_err "--icon 缺少取值"; exit 2; }; ICON="$2"; shift 2 ;;
        --launcher) [ "$#" -ge 2 ] || { wpa_err "--launcher 缺少取值"; exit 2; }; LAUNCHER="$2"; shift 2 ;;
        --skip)     SKIP=1; shift ;;
        --dry-run)  YES=0; shift ;;
        --yes)      YES=1; shift ;;
        --json)     JSON=1; shift ;;
        -h|--help)  usage; exit 0 ;;
        *) wpa_err "未知参数: $1"; usage >&2; exit 2 ;;
    esac
done

[ -n "$RUN_DIR" ] || { wpa_err "缺少 --run-dir"; exit 2; }
[ -d "$RUN_DIR" ] || { wpa_err "run-dir 不存在: $RUN_DIR"; exit 2; }
mkdir -p "$RUN_DIR/logs" 2>/dev/null || true
[ -n "$APP" ] || { wpa_err '缺少 --app "<名称>"'; exit 2; }
[ -n "$PREFIX" ] || { wpa_err "缺少 --prefix"; exit 2; }
PREFIX_ABS="$(readlink -f "$PREFIX" 2>/dev/null || printf '%s' "$PREFIX")"
[ -d "$PREFIX_ABS" ] || { wpa_err "prefix 不存在: $PREFIX"; exit 2; }

NAME="$(wpa_slug "${NAME:-$APP}")"
[ -n "$NAME" ] || NAME="app"
APP_ID="$(wpa_slug "${APP_ID:-$NAME}")"
[ -n "$APP_ID" ] || APP_ID="$NAME"

BIN_DIR="$HOME/.local/bin"
APP_DIR="$HOME/.local/share/applications"
ICON_DIR="$HOME/.local/share/icons/hicolor/256x256/apps"
LAUNCH_PATH="$BIN_DIR/$NAME"
DESKTOP_PATH="$APP_DIR/$APP_ID.desktop"
ICON_PATH="$ICON_DIR/$APP_ID.png"

wpa_head "交付层"
wpa_note "run-dir  : $RUN_DIR"
wpa_note "软件     : $APP"
wpa_note "prefix   : $PREFIX_ABS"
wpa_note "启动器   : $LAUNCH_PATH"
wpa_note ".desktop : $DESKTOP_PATH"
wpa_note "app_id   : $APP_ID"

BASELINE="$RUN_DIR/baseline.json"
if [ "$SKIP" -eq 0 ]; then
    [ -f "$BASELINE" ] || {
        wpa_err "没有 baseline.json：先跑 scripts/verify-app.sh，再交付"
        wpa_next \
            "scripts/verify-app.sh --prefix \"$PREFIX_ABS\" --exe \"<exe>\" --run-dir \"$RUN_DIR\"" \
            "references/acceptance.md §自动项" \
            "自动项 fail → 先 --auto-fix 或按层修复" \
            "未验证就生成启动器并宣布完成"
        exit 3
    }
    BVERDICT="$(wpa_json_get "$BASELINE" verdict 2>/dev/null || echo unknown)"
    wpa_note "baseline : $BVERDICT"
    if [ "$BVERDICT" = "auto-fail" ]; then
        wpa_err "baseline=auto-fail：先修自动项，再交付"
        wpa_ask \
            "自动冒烟失败，交付会掩盖真实问题" \
            "(1) 加 --auto-fix 重验；(2) 按 failed_layers 人工修；(3) 明确 --skip 放弃桌面集成" \
            "选 (2)：先修第 1 层，再重跑 verify-app" \
            "把 auto-fail 当作可用交付"
        exit 3
    fi
else
    BVERDICT="skipped"
    wpa_warn "已按 --skip 放弃启动器/.desktop 交付（会在 deliver.json 留痕）"
fi

# exe 必须能转成相对 drive_c 的路径，new-app-launcher 需要
EXE_REL=""
if [ -n "$EXE" ]; then
    EXE_ABS="$(readlink -f "$EXE" 2>/dev/null || printf '%s' "$EXE")"
    if [ ! -f "$EXE_ABS" ] && [ -f "$PREFIX_ABS/drive_c/$EXE" ]; then
        EXE_ABS="$(readlink -f "$PREFIX_ABS/drive_c/$EXE")"
    fi
    [ -f "$EXE_ABS" ] || { wpa_err "找不到 exe: $EXE"; exit 2; }
    case "$EXE_ABS" in
        "$PREFIX_ABS"/drive_c/*) EXE_REL="${EXE_ABS#"$PREFIX_ABS"/drive_c/}" ;;
        *) wpa_err "exe 不在 $PREFIX_ABS/drive_c 下，无法生成启动器: $EXE_ABS"; exit 2 ;;
    esac
fi

if [ "$SKIP" -eq 0 ] && [ -z "$LAUNCHER" ]; then
    [ -n "$EXE_REL" ] || { wpa_err "缺少 --exe（或给 --launcher 指定已有启动脚本）"; exit 2; }
fi
if [ -n "$LAUNCHER" ]; then
    LAUNCH_PATH="$LAUNCHER"
    [ -x "$LAUNCH_PATH" ] || { wpa_err "--launcher 不可执行: $LAUNCHER"; exit 2; }
fi

write_deliver_json() {
    local status="$1" reason="${2:-}"
    python3 - "$RUN_DIR/deliver.json" "$APP" "$NAME" "$APP_ID" "$status" "$reason" \
        "$LAUNCH_PATH" "$DESKTOP_PATH" "$ICON_PATH" "$BVERDICT" "$(wpa_iso)" <<'PY'
import json, os, sys
(path, app, name, app_id, status, reason, launcher, desktop, icon, verdict, ts) = sys.argv[1:12]
data = {"schema": 1, "app": app, "slug": name, "app_id": app_id,
        "status": status, "reason": reason or None,
        "launcher": launcher, "desktop": desktop, "icon": icon,
        "baseline_verdict": verdict, "created": ts}
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, path)
PY
}

if [ "$SKIP" -eq 1 ]; then
    if [ "$YES" -ne 1 ]; then
        wpa_note "dry-run：将写 deliver.json（status=skipped），不创建任何桌面文件"
        exit 0
    fi
    LAUNCH_PATH=""; DESKTOP_PATH=""; ICON_PATH=""
    write_deliver_json "skipped" "--skip"
    wpa_ok "已记录 skipped → $RUN_DIR/deliver.json"
    wpa_next \
        "scripts/evolve.sh --run-dir \"$RUN_DIR\" --app \"$APP\" --status <working|partial>" \
        "references/evolution.md §固定动作" \
        "-" \
        "把 skipped 交付写成已交付"
    exit 0
fi

# 图标：优先 --icon，其次已有同名图标，否则用 wine 占位
ICON_NAME="$APP_ID"
ICON_SRC=""
if [ -n "$ICON" ]; then
    [ -f "$ICON" ] || { wpa_err "--icon 不存在: $ICON"; exit 2; }
    ICON_SRC="$ICON"
elif [ -f "$ICON_PATH" ]; then
    ICON_SRC="(已存在)"
else
    ICON_NAME="wine"
    wpa_warn "没有图标（--icon），先用 Icon=wine 占位；图标问题见 references/vendor-adobe.md §6.7"
fi

# 预览
printf '\n  将执行:\n'
[ -n "$LAUNCHER" ] || printf '    · 生成启动器: %s\n' "$LAUNCH_PATH"
[ -n "$LAUNCHER" ] && printf '    · 复用启动器: %s\n' "$LAUNCH_PATH"
printf '    · 写 .desktop: %s（Icon=%s, StartupWMClass=%s）\n' "$DESKTOP_PATH" "$ICON_NAME" "$APP_ID"
[ -n "$ICON_SRC" ] && [ "$ICON_SRC" != "(已存在)" ] && printf '    · 安装图标: %s → %s\n' "$ICON_SRC" "$ICON_PATH"
printf '    · 刷新桌面/图标缓存（gtk-update-icon-cache / update-desktop-database）\n'

if [ "$YES" -ne 1 ]; then
    wpa_note "未给 --yes：dry-run，不写任何文件"
    wpa_next \
        "确认后执行：scripts/deliver.sh --run-dir \"$RUN_DIR\" --app \"$APP\" --prefix \"$PREFIX_ABS\" --exe \"<exe>\" --yes" \
        "references/acceptance.md §人工项（交付后仍需人工确认三按钮/图标/语言）" \
        "生成失败 → 看 new-app-launcher.sh 输出；图标问题见 vendor-adobe §6.7" \
        "没看 dry-run 就 --yes / 把 auto-pass 当成人工项已确认"
    exit 0
fi

# 1) 启动器
if [ -z "$LAUNCHER" ]; then
    mkdir -p "$BIN_DIR" || { wpa_err "无法创建 $BIN_DIR"; exit 1; }
    L_ARGS=(--name "$NAME" --prefix "$PREFIX_ABS" --exe "$EXE_REL" --out "$LAUNCH_PATH")
    [ -n "$VDESK" ] && L_ARGS+=(--vdesk "$VDESK")
    if ! "$WPA_ROOT/scripts/new-app-launcher.sh" "${L_ARGS[@]}" >"$RUN_DIR/logs/deliver-launcher.log" 2>&1; then
        wpa_err "启动器生成失败（见 logs/deliver-launcher.log）"
        exit 1
    fi
    wpa_ok "启动器: $LAUNCH_PATH"
fi

# 2) 图标
if [ -n "$ICON_SRC" ] && [ "$ICON_SRC" != "(已存在)" ]; then
    mkdir -p "$ICON_DIR" || { wpa_err "无法创建 $ICON_DIR"; exit 1; }
    cp -f "$ICON_SRC" "$ICON_PATH" || { wpa_err "复制图标失败"; exit 1; }
    if wpa_have gtk-update-icon-cache; then
        gtk-update-icon-cache -f -t "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true
    fi
fi

# 3) .desktop
mkdir -p "$APP_DIR" || { wpa_err "无法创建 $APP_DIR"; exit 1; }
cat > "$DESKTOP_PATH" <<EOF
[Desktop Entry]
Type=Application
Name=$APP
Name[zh_CN]=$APP
Comment=$APP via Wine
Exec="$LAUNCH_PATH" %f
Icon=$ICON_NAME
Terminal=false
Categories=Utility;
StartupWMClass=$APP_ID
StartupNotify=false
EOF
chmod +x "$DESKTOP_PATH" 2>/dev/null || true
if wpa_have update-desktop-database; then
    update-desktop-database "$APP_DIR" >/dev/null 2>&1 || true
fi
if wpa_have gio; then
    gio set "$DESKTOP_PATH" metadata::trusted true >/dev/null 2>&1 || true
fi
wpa_ok ".desktop: $DESKTOP_PATH"

write_deliver_json "delivered" ""
wpa_ok "deliver.json: $RUN_DIR/deliver.json"
[ "$JSON" -eq 1 ] && sed 's/^/    /' "$RUN_DIR/deliver.json"

wpa_next \
    "scripts/evolve.sh --run-dir \"$RUN_DIR\" --app \"$APP\" --status <working|partial>" \
    "references/acceptance.md §人工项、references/evolution.md §固定动作" \
    "图标/任务栏异常 → 查 Icon / StartupWMClass / NEUTRON_WAYLAND_APP_ID 三处是否一致" \
    "只看 .desktop 生成成功就宣布交付 / 忽略人工项"
exit 0
