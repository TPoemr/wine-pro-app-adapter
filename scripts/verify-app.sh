#!/usr/bin/env bash
# verify-app.sh —— 装完自动冒烟：启动、采样、判定，写 baseline.json。
#
# 用法：
#   verify-app.sh --prefix <prefix> --exe <exe> [--launcher <命令串>] [--run-dir <目录>]
#                 [--wine <wine可执行文件>] [--env-file <env.sh>]
#                 [--samples 12] [--interval 5] [--timeout 120] [--out baseline.json]
#                 [--app-id <id>] [--no-nobus] [--keep] [--json]
#                 [--auto-fix] [--max-rounds 3]
#                 [--manual-evidence <file>] [--accept-auto-fail]
#
# 自动项（判据写死，不靠人记）：
#   A1 import_dll 错误数 = 0                    失败回退层 1
#   A2 模块数（去重 DLL）≥ 80（smoke 校准值；≈40 说明卡在依赖加载）  失败回退层 1
#   A3 RSS 斜率：≥20 MiB/s 且单调上升 = fail   失败回退层 1/3
#   A4 采样窗口内主进程存活                      失败回退层 1/5
#   A5 窗口已映射（仅 X11 + xdotool；其它 skipped）失败回退层 3
#   A6 app_id 与启动器/.desktop 一致（可给 --app-id）失败回退层 4
#   A7 自然退出码 = 0（被本脚本终止的启动记 null）失败回退层 1/5
#
# 三态纪律：
#   · skipped/无法判定 ≠ pass；报告必须区分「自动通过 / 自动失败 / 无法判定 / 待人工」。
#   · 不得声称看过界面。视觉项（语言、三按钮、激活页、核心功能、保存导出）只列清单。
#
# --auto-fix（默认关闭）：
#   · 只允许白名单动作：install-ucrt-fwd.sh / fix-dll-case.sh（第 1 层）。
#   · 最多 3 轮；每轮只改一层；改前备份 user.reg/system.reg；无改善立即回滚。
#   · 定制 Wine / Neutron prefix 上拒绝自动改：它们的 natives 账本归运行时管理。
#
# 退出码：0 自动项全通过；1 有自动项失败；2 参数错误；
#         3 只能部分判定（有 skipped 且无 fail）；4 自动修复轮次用尽/无安全动作
# shellcheck shell=bash

set -uo pipefail
# shellcheck source=lib/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

PREFIX=""; EXE=""; LAUNCHER=""; RUN_DIR=""; OUT=""; APP_ID=""; WINE_OPT=""; ENV_FILE=""
SAMPLES=12; INTERVAL=5; TIMEOUT=120
NOBUS=0; KEEP=0; JSON=0; AUTO_FIX=0; MAX_ROUNDS=3; NO_AUTOFIX_FLAG=0
MANUAL_EVIDENCE=""; ACCEPT_AUTOFAIL=0; MANUAL_ACCEPTED=0

usage() { sed -n '2,33p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while [ "$#" -gt 0 ]; do
    case "$1" in
        --prefix)     [ "$#" -ge 2 ] || { wpa_err "--prefix 缺少取值"; exit 2; }; PREFIX="$2"; shift 2 ;;
        --exe)        [ "$#" -ge 2 ] || { wpa_err "--exe 缺少取值"; exit 2; }; EXE="$2"; shift 2 ;;
        --launcher)   [ "$#" -ge 2 ] || { wpa_err "--launcher 缺少取值"; exit 2; }; LAUNCHER="$2"; shift 2 ;;
        --run-dir)    [ "$#" -ge 2 ] || { wpa_err "--run-dir 缺少取值"; exit 2; }; RUN_DIR="$2"; shift 2 ;;
        --out)        [ "$#" -ge 2 ] || { wpa_err "--out 缺少取值"; exit 2; }; OUT="$2"; shift 2 ;;
        --app-id)     [ "$#" -ge 2 ] || { wpa_err "--app-id 缺少取值"; exit 2; }; APP_ID="$2"; shift 2 ;;
        --wine)       [ "$#" -ge 2 ] || { wpa_err "--wine 缺少取值"; exit 2; }; WINE_OPT="$2"; shift 2 ;;
        --env-file)   [ "$#" -ge 2 ] || { wpa_err "--env-file 缺少取值"; exit 2; }; ENV_FILE="$2"; shift 2 ;;
        --samples)    [ "$#" -ge 2 ] || { wpa_err "--samples 缺少取值"; exit 2; }; SAMPLES="$2"; shift 2 ;;
        --interval)   [ "$#" -ge 2 ] || { wpa_err "--interval 缺少取值"; exit 2; }; INTERVAL="$2"; shift 2 ;;
        --timeout)    [ "$#" -ge 2 ] || { wpa_err "--timeout 缺少取值"; exit 2; }; TIMEOUT="$2"; shift 2 ;;
        --max-rounds) [ "$#" -ge 2 ] || { wpa_err "--max-rounds 缺少取值"; exit 2; }; MAX_ROUNDS="$2"; shift 2 ;;
        --manual-evidence) [ "$#" -ge 2 ] || { wpa_err "--manual-evidence 缺少取值"; exit 2; }; MANUAL_EVIDENCE="$2"; shift 2 ;;
        --accept-auto-fail) ACCEPT_AUTOFAIL=1; shift ;;
        --no-nobus)   NOBUS=1; shift ;;
        --keep)       KEEP=1; shift ;;
        --json)       JSON=1; shift ;;
        --auto-fix)   AUTO_FIX=1; shift ;;
        --no-auto-fix) NO_AUTOFIX_FLAG=1; shift ;;
        -h|--help)    usage; exit 0 ;;
        *) wpa_err "未知参数: $1"; usage >&2; exit 2 ;;
    esac
done

[ -n "$PREFIX" ] || { wpa_err "缺少 --prefix"; usage >&2; exit 2; }
[ -n "$EXE" ] || { wpa_err "缺少 --exe（绝对路径，或相对 drive_c 的路径）"; usage >&2; exit 2; }
case "$SAMPLES" in ''|*[!0-9]*) wpa_err "--samples 必须是正整数"; exit 2 ;; esac
case "$INTERVAL" in ''|*[!0-9]*) wpa_err "--interval 必须是正整数"; exit 2 ;; esac
case "$TIMEOUT" in ''|*[!0-9]*) wpa_err "--timeout 必须是正整数"; exit 2 ;; esac
case "$MAX_ROUNDS" in ''|*[!0-9]*) wpa_err "--max-rounds 必须是正整数"; exit 2 ;; esac
[ "$SAMPLES" -ge 2 ] || { wpa_err "--samples 至少 2（斜率需要两个点）"; exit 2; }
[ "$INTERVAL" -ge 1 ] || { wpa_err "--interval 至少 1 秒"; exit 2; }
if [ -n "$MANUAL_EVIDENCE" ]; then
    [ -s "$MANUAL_EVIDENCE" ] || { wpa_err "人工证据文件不存在或为空: $MANUAL_EVIDENCE"; exit 2; }
fi
if [ "$ACCEPT_AUTOFAIL" -eq 1 ] && [ -z "$MANUAL_EVIDENCE" ]; then
    wpa_err "--accept-auto-fail 需要同时给 --manual-evidence <文件>（写清自动项为什么不可信）"
    exit 2
fi
# --timeout 是总采样上限：采样窗口不能超过它
MAX_SAMPLES=$((TIMEOUT / INTERVAL))
[ "$MAX_SAMPLES" -lt 2 ] && MAX_SAMPLES=2
[ "$SAMPLES" -gt "$MAX_SAMPLES" ] && SAMPLES="$MAX_SAMPLES"

PREFIX_ABS="$(readlink -f "$PREFIX" 2>/dev/null || printf '%s' "$PREFIX")"
[ -d "$PREFIX_ABS" ] || { wpa_err "prefix 不存在: $PREFIX"; exit 2; }

# exe：绝对路径 / 相对 prefix 的 drive_c / 相对当前目录
if [ -f "$EXE" ]; then
    EXE_ABS="$(readlink -f "$EXE")"
elif [ -f "$PREFIX_ABS/drive_c/$EXE" ]; then
    EXE_ABS="$(readlink -f "$PREFIX_ABS/drive_c/$EXE")"
else
    wpa_err "找不到 exe: $EXE（也不是 $PREFIX_ABS/drive_c/$EXE）"
    exit 2
fi
EXE_DIR="$(dirname "$EXE_ABS")"
EXE_NAME="$(basename "$EXE_ABS")"

RUN_DIR="${RUN_DIR:-$(dirname "$PREFIX_ABS")}"
mkdir -p "$RUN_DIR/logs" 2>/dev/null || true
OUT="${OUT:-$RUN_DIR/baseline.json}"

# 定制运行时（Neutron 等）先 source 它自己的 env.sh，再解析 wine
if [ -n "$ENV_FILE" ]; then
    [ -f "$ENV_FILE" ] || { wpa_err "env 文件不存在: $ENV_FILE"; exit 2; }
    # shellcheck disable=SC1090
    . "$ENV_FILE" >/dev/null 2>&1 || { wpa_err "source 失败: $ENV_FILE"; exit 2; }
fi
WINE_BIN="${WINE_OPT:-$(command -v wine 2>/dev/null || true)}"
[ -n "$WINE_BIN" ] || [ -n "$LAUNCHER" ] || { wpa_err "找不到 wine（或用 --launcher 指定启动命令）"; exit 2; }

SESSION="${XDG_SESSION_TYPE:-unknown}"
[ -n "${WAYLAND_DISPLAY:-}" ] && SESSION="wayland"

wpa_head "自动冒烟"
wpa_note "prefix ：$PREFIX_ABS"
wpa_note "exe    ：$EXE_ABS"
[ -n "$LAUNCHER" ] && wpa_note "启动   ：$LAUNCHER"
wpa_note "采样   ：$SAMPLES 次 / 每 ${INTERVAL}s（约 $((SAMPLES * INTERVAL))s）"
wpa_note "会话   ：$SESSION"
wpa_note "输出   ：$OUT"

# ---------------------------------------------------------------- 单轮运行
# 结果变量
A1_IMPORTS=""; A2_MODULES=""; A3_SLOPE=""; A3_PASS=""
A4_ALIVE=""; A5_WINDOW=""; A6_APPID=""; A7_EXIT=""
SAMPLES_FILE=""

run_pass() {
    local tag="${1:-run}"
    local log ts
    ts="$(wpa_ts)"
    log="$RUN_DIR/logs/verify-$tag-$ts.log"
    SAMPLES_FILE="$RUN_DIR/logs/verify-$tag-samples.tsv"
    : > "$SAMPLES_FILE"
    : > "$log"

    export WINEPREFIX="$PREFIX_ABS"
    export WINEDEBUG="+loaddll${WINEDEBUG:+,$WINEDEBUG}"
    # ★ 不覆盖调用方的 WINEDLLOVERRIDES；不强制 DISPLAY（Wayland 下会坏事）★

    local pid pgid
    if [ -n "$LAUNCHER" ]; then
        ( cd "$HOME" && exec setsid bash -c "$LAUNCHER" ) >"$log" 2>&1 &
        pid=$!
    else
        local runner=("$WINE_BIN")
        if [ "$NOBUS" -eq 0 ] && [ -x "$WPA_ROOT/scripts/wine-nobus.sh" ]; then
            runner=("$WPA_ROOT/scripts/wine-nobus.sh" "$WINE_BIN")
        fi
        ( cd "$EXE_DIR" && exec setsid "${runner[@]}" "$EXE_NAME" ) >"$log" 2>&1 &
        pid=$!
    fi
    pgid="$pid"

    # 等日志出现或进程退出（最多 10s）
    local w=0
    while [ "$w" -lt 10 ]; do
        [ -s "$log" ] && break
        kill -0 "$pid" 2>/dev/null || break
        sleep 1
        w=$((w + 1))
    done

    local i alive rss
    local total=0
    for i in $(seq 1 "$SAMPLES"); do
        alive=0
        kill -0 "$pid" 2>/dev/null && alive=1
        rss="$(python3 - "$pgid" <<'PY' 2>/dev/null || echo 0
import os, sys
pgid = int(sys.argv[1])
total = 0
for name in os.listdir('/proc'):
    if not name.isdigit():
        continue
    try:
        with open(f'/proc/{name}/stat', encoding='utf-8', errors='replace') as fh:
            stat = fh.read()
        # comm 可能含空格/括号：以最后一个 ') ' 之后为字段起点
        rest = stat.rsplit(')', 1)[1].split()
        # rest[0]=state, rest[1]=ppid, rest[2]=pgrp
        if int(rest[2]) != pgid:
            continue
        with open(f'/proc/{name}/status', encoding='utf-8', errors='replace') as fh:
            for line in fh:
                if line.startswith('VmRSS:'):
                    total += int(line.split()[1])  # KiB
                    break
    except Exception:
        continue
print(f"{total/1024:.1f}")
PY
)"
        printf '%s\t%s\t%s\n' "$i" "$rss" "$alive" >> "$SAMPLES_FILE"
        total=$((total + 1))
        [ "$i" -lt "$SAMPLES" ] && sleep "$INTERVAL"
    done

    # 结束本次启动（只针对本脚本创建的进程组；--keep 则保留）
    local terminated=0 exit_code="" alive_end=0
    kill -0 "$pid" 2>/dev/null && alive_end=1
    if [ "$alive_end" -eq 1 ]; then
        if [ "$KEEP" -eq 1 ]; then
            wpa_note "已按 --keep 保留进程（pid $pid）"
        else
            kill -TERM -- "-$pgid" 2>/dev/null || true
            sleep 2
            kill -KILL -- "-$pgid" 2>/dev/null || true
            terminated=1
        fi
    else
        wait "$pid" 2>/dev/null
        exit_code=$?
        [ "$exit_code" -ge 128 ] && exit_code=$((exit_code - 128))
    fi

    # ---- A1/A2：解析 WINEDEBUG 日志 ----
    A1_IMPORTS=""
    A2_MODULES=""
    if [ -s "$log" ]; then
        A1_IMPORTS="$(grep -a -c 'import_dll' "$log" 2>/dev/null || true)"
        [ -n "$A1_IMPORTS" ] || A1_IMPORTS=0
        A2_MODULES="$(grep -a -o -E 'Loaded L"[^"]+\.dll" at [0-9a-f]+' "$log" 2>/dev/null \
            | awk '{print $2}' | sort -u | grep -c . || true)"
        [ -n "$A2_MODULES" ] || A2_MODULES=0
    fi

    # ---- A4：主进程存活（以采样结束时为准；提前退出 = fail）----
    A4_ALIVE="$alive_end"

    # ---- A3：RSS 斜率 ----
    local stats
    stats="$(python3 - "$SAMPLES_FILE" "$INTERVAL" <<'PY' 2>/dev/null || true
import sys
rows = []
for line in open(sys.argv[1], encoding='utf-8'):
    p = line.rstrip('\n').split('\t')
    if len(p) == 3:
        try:
            rows.append((int(p[0]), float(p[1])))
        except ValueError:
            pass
if len(rows) < 2:
    print("skipped")
    raise SystemExit(0)
n = len(rows)
xs = [r[0] for r in rows]
ys = [r[1] for r in rows]
mx = sum(xs) / n
my = sum(ys) / n
den = sum((x - mx) ** 2 for x in xs)
slope_s = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / den if den else 0.0
# xs 是采样序号，不是秒：slope_s 的单位是 MiB/采样点，换算成 MiB/s 要除以采样间隔。
# （旧版误乘 INTERVAL，启动期把 70 MiB/s 报成 1800 MiB/s。）
slope = slope_s / float(sys.argv[2])
diffs = [b - a for a, b in zip(ys, ys[1:])]
ups = sum(1 for d in diffs if d >= 0)
strict_up = all(d > 1.0 for d in diffs)
print(f"{slope:.2f}\t{n}\t{ups}\t{1 if strict_up else 0}")
PY
)"
    if [ -z "$stats" ] || [ "$stats" = "skipped" ]; then
        A3_SLOPE=""; A3_PASS=""
    else
        A3_SLOPE="$(printf '%s' "$stats" | cut -f1)"
        local strict
        strict="$(printf '%s' "$stats" | cut -f4)"
        # ★ 只有「高斜率 + 每个采样点都在涨」才算泄漏；启动爬坡后进入平台
        #   （如 Audition 483→1169→1169→1534→1534）判 partial，不判 fail。
        if awk -v s="$A3_SLOPE" 'BEGIN{exit !(s >= 20)}' && [ "${strict:-0}" -eq 1 ]; then
            A3_PASS=0
        elif awk -v s="$A3_SLOPE" 'BEGIN{exit !(s < 2)}'; then
            A3_PASS=1
        else
            A3_PASS=""   # 中间区间 / 启动爬坡：partial
        fi
    fi

    # ---- A5：窗口（仅 X11 + xdotool）----
    A5_WINDOW=""
    if [ "$SESSION" = "x11" ] && wpa_have xdotool; then
        if xdotool search --pid "$pid" >/dev/null 2>&1 \
           || xdotool search --name "$EXE_NAME" >/dev/null 2>&1; then
            A5_WINDOW=1
        else
            A5_WINDOW=0
        fi
    fi

    # ---- A6：app_id ----
    A6_APPID=""
    if [ -n "$APP_ID" ]; then
        local found="${NEUTRON_WAYLAND_APP_ID:-}" d f
        if [ -z "$found" ] && [ -n "$LAUNCHER" ]; then
            found="$(printf '%s' "$LAUNCHER" | sed -n 's/.*NEUTRON_WAYLAND_APP_ID=\([A-Za-z0-9._-]*\).*/\1/p' | head -1)"
        fi
        # 从会话日志里取实际生效的 app_id（Neutron 会打印 launcher-supplied ...）
        if [ -z "$found" ] && [ -n "$log" ] && [ -f "$log" ]; then
            found="$(grep -o 'launcher-supplied Wayland app_id "[^"]*"' "$log" 2>/dev/null \
                     | tail -1 | sed 's/.*"\([^"]*\)"$/\1/')"
        fi
        # 再退一步：家目录或 Neutron deploy 的 .desktop 里 StartupWMClass/Icon 都等于 APP_ID
        if [ -z "$found" ]; then
            for d in "$HOME/.local/share/applications" "${NEUTRON_ROOT:-}/xdg/data/applications"; do
                [ -d "$d" ] || continue
                for f in "$d"/*.desktop; do
                    [ -f "$f" ] || continue
                    if grep -qx "StartupWMClass=$APP_ID" "$f" 2>/dev/null \
                       && grep -qx "Icon=$APP_ID" "$f" 2>/dev/null; then
                        found="$APP_ID"; break 2
                    fi
                done
            done
        fi
        if [ -n "$found" ]; then
            if [ "$found" = "$APP_ID" ]; then A6_APPID=1; else A6_APPID=0; fi
        fi
    fi

    # ---- A7：退出码 ----
    A7_EXIT=""
    if [ "$terminated" -eq 0 ] && [ "$KEEP" -eq 0 ] && [ -n "$exit_code" ]; then
        A7_EXIT="$exit_code"
    fi

    PASS_LOG="$log"
}

# ---------------------------------------------------------------- 判定
judge() {
    local fails=0 skips=0 layers=""
    if [ -n "$A1_IMPORTS" ]; then
        [ "$A1_IMPORTS" -eq 0 ] || { fails=$((fails + 1)); layers="$layers 1"; }
    else
        skips=$((skips + 1))
    fi
    if [ -n "$A2_MODULES" ]; then
        [ "$A2_MODULES" -ge 80 ] || { fails=$((fails + 1)); layers="$layers 1"; }
    else
        skips=$((skips + 1))
    fi
    if [ -n "$A3_PASS" ]; then
        [ "$A3_PASS" -eq 1 ] || { fails=$((fails + 1)); layers="$layers 3"; }
    else
        skips=$((skips + 1))
    fi
    if [ "$A4_ALIVE" -eq 1 ]; then :; else fails=$((fails + 1)); layers="$layers 5"; fi
    if [ -n "$A5_WINDOW" ]; then
        [ "$A5_WINDOW" -eq 1 ] || { fails=$((fails + 1)); layers="$layers 3"; }
    else
        skips=$((skips + 1))
    fi
    if [ -n "$A6_APPID" ]; then
        [ "$A6_APPID" -eq 1 ] || { fails=$((fails + 1)); layers="$layers 4"; }
    else
        skips=$((skips + 1))
    fi
    if [ -n "$A7_EXIT" ]; then
        [ "$A7_EXIT" -eq 0 ] || { fails=$((fails + 1)); layers="$layers 5"; }
    else
        skips=$((skips + 1))
    fi

    if [ "$fails" -gt 0 ]; then
        VERDICT="auto-fail"
    elif [ "$skips" -gt 0 ]; then
        VERDICT="partial"
    else
        VERDICT="auto-pass"
    fi
    # 人工证据只能把 auto-fail 降为 partial，保留 failed_layers，绝不改写成 pass
    if [ "$VERDICT" = "auto-fail" ] && [ "$ACCEPT_AUTOFAIL" -eq 1 ] && [ -s "$MANUAL_EVIDENCE" ]; then
        VERDICT="partial"
        MANUAL_ACCEPTED=1
    fi
    FAILED_LAYERS="$(printf '%s\n' $layers | sort -n | uniq | tr '\n' ' ' | sed 's/ $//')"
}

write_baseline() {
    python3 - "$OUT" "$PREFIX_ABS" "$EXE_ABS" "$LAUNCHER" "$VERDICT" "$FAILED_LAYERS" \
        "$A1_IMPORTS" "$A2_MODULES" "$A3_SLOPE" "$A3_PASS" "$A4_ALIVE" "$A5_WINDOW" \
        "$A6_APPID" "$A7_EXIT" "$SAMPLES_FILE" "$SESSION" "${WINE_BIN}" \
        "$(wpa_iso)" "$(wpa_skill_version)" "$PASS_LOG" "$APP_ID" \
        "$MANUAL_EVIDENCE" "$ACCEPT_AUTOFAIL" "$MANUAL_ACCEPTED" <<'PY'
import json, os, platform, subprocess, sys
(out, prefix, exe, launcher, verdict, layers, a1, a2, a3s, a3p, a4, a5, a6, a7,
 samples_file, session, wine_bin, ts, ver, log, app_id,
 manual_evidence, accept_auto_fail, manual_accepted) = sys.argv[1:25]

def num(v):
    try:
        return float(v)
    except Exception:
        return None

samples = []
try:
    for line in open(samples_file, encoding='utf-8'):
        p = line.rstrip('\n').split('\t')
        if len(p) == 3:
            samples.append({"t": int(p[0]), "rss_mib": num(p[1]), "alive": p[2] == "1"})
except Exception:
    pass

def wine_version():
    if not wine_bin:
        return ""
    try:
        return subprocess.run([wine_bin, "--version"], capture_output=True, text=True,
                              timeout=10).stdout.strip()
    except Exception:
        return ""

data = {
    "schema": 1,
    "skill_version": ver,
    "checked_at": ts,
    "app": {"name": os.path.basename(exe), "exe": exe, "prefix": prefix,
            "launcher": launcher, "app_id": app_id or None},
    "env": {"wine": wine_version(), "kernel": platform.release(),
            "session": session, "date": ts[:10]},
    "auto": {
        "import_dll_errors": {"value": int(a1) if a1 != "" else None, "threshold": "==0",
                              "pass": (int(a1) == 0) if a1 != "" else None},
        "modules": {"value": int(a2) if a2 != "" else None, "threshold": ">=80 (smoke)",
                    "pass": (int(a2) >= 80) if a2 != "" else None},
        "rss_mib": {"samples": [s["rss_mib"] for s in samples],
                    "slope_mib_per_s": num(a3s), "pass": (a3p == "1") if a3p != "" else None},
        "process_alive": {"value": a4 == "1", "pass": a4 == "1"},
        "window_mapped": {"value": (a5 == "1") if a5 != "" else None,
                          "pass": (a5 == "1") if a5 != "" else None,
                          "skipped_reason": None if a5 != "" else f"{session}/无 xdotool"},
        "app_id": {"value": app_id or None,
                   "pass": (a6 == "1") if a6 != "" else None,
                   "skipped_reason": None if a6 != "" else "未给 --app-id 或启动器未声明"},
        "exit_code": {"value": int(a7) if a7 != "" else None,
                      "pass": (int(a7) == 0) if a7 != "" else None},
    },
    "manual_required": ["ui_language", "titlebar_buttons", "activation_page",
                        "core_function", "save_export"],
    "manual_evidence": {
        "path": manual_evidence or None,
        "accept_auto_fail": accept_auto_fail == "1",
        "accepted": manual_accepted == "1",
    },
    "verdict": verdict,
    "failed_layers": [int(x) for x in layers.split() if x.isdigit()],
    "log": log,
}
tmp = out + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, out)
PY
}

# ---------------------------------------------------------------- 主流程
run_pass "run1"
judge
write_baseline

print_report() {
    wpa_head "自动项结果"
    printf '    A1 import_dll 错误数 : %s（判据 = 0）\n' "${A1_IMPORTS:-无法判定}"
    printf '    A2 模块数            : %s（smoke 判据 ≥ 80；完整验收 ≥ 100）\n' "${A2_MODULES:-无法判定}"
    if [ -n "$A3_SLOPE" ]; then
        printf '    A3 RSS 斜率          : %s MiB/s（<2 pass / ≥20 且单调上升 fail）\n' "$A3_SLOPE"
    else
        printf '    A3 RSS 斜率          : 无法判定（样本不足或中间区间）\n'
    fi
    printf '    A4 进程存活          : %s\n' "$([ "$A4_ALIVE" -eq 1 ] && echo 是 || echo 否)"
    printf '    A5 窗口已映射        : %s\n' "${A5_WINDOW:-skipped（$SESSION/无 xdotool）}"
    printf '    A6 app_id            : %s\n' "${A6_APPID:-skipped（未提供 --app-id）}"
    printf '    A7 退出码            : %s\n' "${A7_EXIT:-null（被本脚本终止或仍运行）}"
    printf '\n    判决: %s\n' "$VERDICT"
    [ -n "$FAILED_LAYERS" ] && printf '    失败层: %s\n' "$FAILED_LAYERS"
    printf '    baseline.json: %s\n' "$OUT"
    if [ -n "$MANUAL_EVIDENCE" ]; then
        if [ "$MANUAL_ACCEPTED" -eq 1 ]; then
            printf '    人工证据      : %s（auto-fail → partial；failed_layers 保留）\n' "$MANUAL_EVIDENCE"
        else
            printf '    人工证据      : %s（未覆盖自动判决）\n' "$MANUAL_EVIDENCE"
        fi
    fi
    printf '\n  待人工确认（脚本不代判）:\n'
    printf '    · 界面语言 / 三按钮 / 激活登录页 / 一次核心功能 / 保存-关闭-重开 / 导出\n'
}

print_report

if [ "$VERDICT" = "auto-fail" ] && [ "$AUTO_FIX" -eq 1 ] && [ "$NO_AUTOFIX_FLAG" -eq 0 ]; then
    printf '\n  → 进入有界自动修复（最多 %s 轮，单层）\n' "$MAX_ROUNDS"
    if wpa_is_neutron_prefix "$PREFIX_ABS" || wpa_is_custom_wine "$WINE_BIN"; then
        wpa_err "该 prefix 由 Neutron/定制 Wine 管理：第 1 层由运行时 provision 负责，自动修复会与它的 natives 账本冲突"
        wpa_ask \
            "自动项失败，但 prefix 不允许自动改第 1 层" \
            "(1) 按失败层人工排查（references/agent-protocol.md）；(2) 用 patch.sh 选择可逆补丁；(3) 放弃自动修复" \
            "选 (1)：先看 A1/A2 与 baseline 里的层信息" \
            "在定制 prefix 上手跑 install-ucrt-fwd.sh / fix-dll-case.sh / wineboot -u"
        exit 4
    fi

    FIX_OK=0
    round=1
    while [ "$round" -le "$MAX_ROUNDS" ]; do
        case " $FAILED_LAYERS " in
            *" 1 "*) FIX_LAYER=1 ;;
            *)       FIX_LAYER=0 ;;
        esac
        if [ "$FIX_LAYER" -ne 1 ]; then
            wpa_warn "失败层为 [$FAILED_LAYERS]，没有可安全自动修复的动作"
            break
        fi

        BK="$RUN_DIR/backup-autofix-$round"
        mkdir -p "$BK" 2>/dev/null || true
        for f in user.reg system.reg; do
            [ -f "$PREFIX_ABS/$f" ] && cp -a "$PREFIX_ABS/$f" "$BK/$f" 2>/dev/null || true
        done
        BEFORE_A1="$A1_IMPORTS"; BEFORE_A2="$A2_MODULES"

        wpa_note "第 $round 轮：第 1 层（UCRT 转发器 + DLL 大小写）"
        if ! "$WPA_ROOT/scripts/install-ucrt-fwd.sh" --prefix "$PREFIX_ABS" >"$RUN_DIR/logs/fix-$round-ucrt.log" 2>&1; then
            wpa_warn "install-ucrt-fwd.sh 失败（见 logs/fix-$round-ucrt.log）"
        fi
        if ! "$WPA_ROOT/scripts/fix-dll-case.sh" --prefix "$PREFIX_ABS" --apply >"$RUN_DIR/logs/fix-$round-case.log" 2>&1; then
            wpa_warn "fix-dll-case.sh 失败（见 logs/fix-$round-case.log）"
        fi

        # 重跑一轮（不带 auto-fix），用新的 baseline 判定
        R_ARGS=(--prefix "$PREFIX_ABS" --exe "$EXE_ABS" --run-dir "$RUN_DIR"
                --wine "$WINE_BIN"
                --samples "$SAMPLES" --interval "$INTERVAL" --timeout "$TIMEOUT"
                --out "$RUN_DIR/baseline-round-$round.json" --no-auto-fix --json)
        [ -n "$LAUNCHER" ] && R_ARGS+=(--launcher "$LAUNCHER")
        [ -n "$APP_ID" ] && R_ARGS+=(--app-id "$APP_ID")
        "$0" "${R_ARGS[@]}" >"$RUN_DIR/logs/verify-round-$round.out" 2>&1
        ROUND_VERDICT="$(wpa_json_get "$RUN_DIR/baseline-round-$round.json" verdict 2>/dev/null || echo unknown)"
        NEW_A1="$(wpa_json_get "$RUN_DIR/baseline-round-$round.json" auto.import_dll_errors.value 2>/dev/null || echo null)"
        NEW_A2="$(wpa_json_get "$RUN_DIR/baseline-round-$round.json" auto.modules.value 2>/dev/null || echo null)"

        IMPROVED=0
        python3 - "$BEFORE_A1" "$NEW_A1" "$BEFORE_A2" "$NEW_A2" <<'PY' && IMPROVED=1 || IMPROVED=0
import sys
def n(v):
    try: return int(v)
    except Exception: return None
b1, n1, b2, n2 = map(n, sys.argv[1:5])
ok = False
if b1 is not None and n1 is not None and n1 < b1: ok = True
if b2 is not None and n2 is not None and n2 > b2: ok = True
sys.exit(0 if ok else 1)
PY

        python3 - "$RUN_DIR/fix-$round.json" "$round" "$FIX_LAYER" "$BEFORE_A1" "$NEW_A1" \
            "$BEFORE_A2" "$NEW_A2" "$ROUND_VERDICT" "$IMPROVED" "$(wpa_iso)" <<'PY' 2>/dev/null || true
import json, os, sys
(path, rnd, layer, b1, n1, b2, n2, verdict, improved, ts) = sys.argv[1:11]
data = {"schema": 1, "round": int(rnd), "layer": int(layer),
        "before": {"import_dll_errors": b1, "modules": b2},
        "after": {"import_dll_errors": n1, "modules": n2},
        "verdict": verdict, "improved": improved == "1", "at": ts,
        "actions": ["install-ucrt-fwd.sh", "fix-dll-case.sh --apply"]}
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, path)
PY

        if [ "$IMPROVED" -eq 1 ]; then
            wpa_ok "第 $round 轮有改善（verdict=$ROUND_VERDICT）"
            cp -f "$RUN_DIR/baseline-round-$round.json" "$OUT" 2>/dev/null || true
            VERDICT="$ROUND_VERDICT"
            if [ "$ROUND_VERDICT" != "auto-fail" ]; then
                FIX_OK=1
                break
            fi
            FAILED_LAYERS="$(wpa_json_get "$OUT" failed_layers 2>/dev/null || true)"
        else
            wpa_warn "第 $round 轮无改善：回滚本轮改动"
            for f in user.reg system.reg; do
                [ -f "$BK/$f" ] && cp -a "$BK/$f" "$PREFIX_ABS/$f" 2>/dev/null || true
            done
            break
        fi
        round=$((round + 1))
    done

    print_report
    if [ "$FIX_OK" -eq 1 ]; then
        wpa_next \
            "自动修复后仍有 skipped 项 → 按 references/acceptance.md 做人工项" \
            "references/acceptance.md §人工项" \
            "-" \
            "把 skipped 当成 pass"
        exit 0
    fi
    wpa_err "自动修复未通过（或用尽/无安全动作）"
    wpa_next \
        "按失败层人工排查：scripts/route.sh --resume \"$RUN_DIR\" 后读 references/agent-protocol.md" \
        "$RUN_DIR/baseline.json、$RUN_DIR/fix-*.json" \
        "需要改多层 → 每次只改一层并重跑本脚本" \
        "继续叠加自动改动 / 声称已修好"
    exit 4
fi

[ "$JSON" -eq 1 ] && { printf '\n  baseline.json:\n'; sed 's/^/    /' "$OUT"; }

case "$VERDICT" in
    auto-pass)
        wpa_next \
            "scripts/deliver.sh --run-dir \"$RUN_DIR\" --app \"<软件名>\" --prefix \"$PREFIX_ABS\" --exe \"<exe>\" --yes，然后 scripts/evolve.sh --status working" \
            "references/acceptance.md §人工项、references/evolution.md §每次真实安装后的固定动作" \
            "-" \
            "把未经人工确认的视觉项写成已验证"
        exit 0 ;;
    partial)
        wpa_next \
            "完成 references/acceptance.md 的人工项后，跑 scripts/deliver.sh ... --yes，再跑 scripts/evolve.sh --run-dir \"$RUN_DIR\" --status <working|partial>" \
            "references/acceptance.md §自动项 / §人工项" \
            "人工项未确认 → status 用 partial，不要写 working" \
            "把 skipped 当成 pass"
        exit 3 ;;
    *)
        wpa_next \
            "加 --auto-fix（仅第 1 层，最多 3 轮）；或按 failed_layers 人工排查" \
            "references/agent-protocol.md §6 停止与升级给人、$RUN_DIR/baseline.json" \
            "修一层后重跑本脚本，不要一次改多层" \
            "只看界面出来就判成功"
        exit 1 ;;
esac
