#!/usr/bin/env bash
# patch.sh —— 补丁层入口：列出 / 建议 / 应用 / 回滚 / 验证补丁。
#
# 用法：
#   patch.sh list    --prefix <prefix> [--all]
#   patch.sh suggest [--prefix <prefix>] [--gate <gate.json>] [--log <日志>] [--symptom <症状id> ...] [--json]
#   patch.sh apply   --id <补丁id> --prefix <prefix> [--gate <gate.json>] [--run-dir <目录>]
#                    [--vdesk <WxH>] [--allow-shim --shim-dll <名字> --shim-exports <a,b,c>]
#                    [--allow-outdated] [--allow-retired]
#                    [--no-snapshot] [--reapply] [--yes]
#   patch.sh undo    --id <补丁id> --prefix <prefix> [--yes]
#   patch.sh verify  --id <补丁id> --prefix <prefix>
#
# 分层（风险从低到高）：
#   L0 只改环境变量/门控/生成提示 —— 可随时 undo
#   L1 改注册表、复制 DLL、建硬链接 —— 先快照再动，账本可 undo
#   L2 生成 shim（实验性）—— 必须 --allow-shim，且**不保证能加载**
#   L3 改 Wine 源码重编译 —— 本 skill 不做
#
# 纪律：
#   · apply 不带 --yes 一律 dry-run（只看清单，不写任何东西）
#   · 写 prefix 前自动打快照（snapshot-prefix.sh），并把备份记进账本
#   · 需要改注册表的补丁：prefix 里有进程在跑就拒绝（退出码 3）——Wine 退出时会覆盖 user.reg
#   · 拒绝 wineboot -u / sudo / 杀进程 / rm -rf / 绕过授权
#
# 退出码：0 成功；1 失败；2 参数错误；3 需要人确认（冲突 / 缺前置 / prefix 忙 / 未给 --yes）
# shellcheck shell=bash

set -uo pipefail
# shellcheck source=lib/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

CMD="${1:-}"
[ -n "$CMD" ] || { wpa_err "缺少子命令：list | suggest | apply | undo | verify"; exit 2; }
shift

ID=""; PREFIX=""; RUN_DIR=""; GATE=""; LOG=""; VDESK=""; JSON=0
YES=0; NO_SNAPSHOT=0; REAPPLY=0; ALLOW_SHIM=0; ALLOW_OUTDATED=0; ALLOW_RETIRED=0; ALL=0
SHIM_DLL=""; SHIM_EXPORTS=""
SYMPTOMS=()

usage() { sed -n '2,34p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while [ "$#" -gt 0 ]; do
    case "$1" in
        --id)           [ "$#" -ge 2 ] || { wpa_err "--id 缺少取值"; exit 2; }; ID="$2"; shift 2 ;;
        --prefix)       [ "$#" -ge 2 ] || { wpa_err "--prefix 缺少取值"; exit 2; }; PREFIX="$2"; shift 2 ;;
        --run-dir)      [ "$#" -ge 2 ] || { wpa_err "--run-dir 缺少取值"; exit 2; }; RUN_DIR="$2"; shift 2 ;;
        --gate)         [ "$#" -ge 2 ] || { wpa_err "--gate 缺少取值"; exit 2; }; GATE="$2"; shift 2 ;;
        --log)          [ "$#" -ge 2 ] || { wpa_err "--log 缺少取值"; exit 2; }; LOG="$2"; shift 2 ;;
        --vdesk)        [ "$#" -ge 2 ] || { wpa_err "--vdesk 缺少取值"; exit 2; }; VDESK="$2"; shift 2 ;;
        --symptom)      [ "$#" -ge 2 ] || { wpa_err "--symptom 缺少取值"; exit 2; }; SYMPTOMS+=("$2"); shift 2 ;;
        --shim-dll)     [ "$#" -ge 2 ] || { wpa_err "--shim-dll 缺少取值"; exit 2; }; SHIM_DLL="$2"; shift 2 ;;
        --shim-exports) [ "$#" -ge 2 ] || { wpa_err "--shim-exports 缺少取值"; exit 2; }; SHIM_EXPORTS="$2"; shift 2 ;;
        --allow-shim)   ALLOW_SHIM=1; shift ;;
        --allow-outdated) ALLOW_OUTDATED=1; shift ;;
        --allow-retired)  ALLOW_RETIRED=1; shift ;;
        --all)            ALL=1; shift ;;
        --no-snapshot)  NO_SNAPSHOT=1; shift ;;
        --reapply)      REAPPLY=1; shift ;;
        --yes)          YES=1; shift ;;
        --json)         JSON=1; shift ;;
        -h|--help)      usage; exit 0 ;;
        *) wpa_err "未知参数: $1"; usage >&2; exit 2 ;;
    esac
done

PATCHES="$WPA_DATA_DIR/patches.json"
ENGINE="$WPA_ROOT/scripts/lib/patch-engine.py"
[ -f "$PATCHES" ] || { wpa_err "缺补丁库: $PATCHES"; exit 1; }
[ -f "$ENGINE" ] || { wpa_err "缺补丁引擎: $ENGINE"; exit 1; }

# 通用引擎参数
E_ARGS=(--patches "$PATCHES" --signatures "$WPA_DATA_DIR/error-signatures.json" --repo "$WPA_ROOT")
[ -n "$PREFIX" ] && E_ARGS+=(--prefix "$PREFIX")
[ -n "$RUN_DIR" ] && E_ARGS+=(--run-dir "$RUN_DIR")
[ -n "$GATE" ] && E_ARGS+=(--gate "$GATE")
[ -n "$LOG" ] && E_ARGS+=(--log "$LOG")
[ -n "$VDESK" ] && E_ARGS+=(--vdesk "$VDESK")
[ -n "$SHIM_DLL" ] && E_ARGS+=(--shim-dll "$SHIM_DLL")
[ -n "$SHIM_EXPORTS" ] && E_ARGS+=(--shim-exports "$SHIM_EXPORTS")
[ "$ALLOW_SHIM" -eq 1 ] && E_ARGS+=(--allow-shim)
[ "$ALLOW_OUTDATED" -eq 1 ] && E_ARGS+=(--allow-outdated)
[ "$ALLOW_RETIRED" -eq 1 ] && E_ARGS+=(--allow-retired)
[ "$ALL" -eq 1 ] && E_ARGS+=(--all)
[ "$REAPPLY" -eq 1 ] && E_ARGS+=(--reapply)
for s in ${SYMPTOMS[@]+"${SYMPTOMS[@]}"}; do E_ARGS+=(--symptom "$s"); done

# 定制 Wine / Neutron prefix 会改变冲突判定（它们的 natives 账本不能被手工覆盖）
if [ -n "$PREFIX" ] && wpa_is_neutron_prefix "$PREFIX"; then
    E_ARGS+=(--custom-wine)
elif [ -n "$GATE" ] && [ -f "$GATE" ] && [ "$(wpa_json_get "$GATE" wine.custom 2>/dev/null || echo false)" = "true" ]; then
    E_ARGS+=(--custom-wine)
fi

# prefix 是否有进程在跑（读 /proc/<pid>/environ 里的 WINEPREFIX，比匹配 cmdline 可靠）
prefix_busy() {
    local p="$1" pid env
    for pid in $(pgrep -x wineserver 2>/dev/null || true) $(pgrep -x wine 2>/dev/null || true); do
        [ -r "/proc/$pid/environ" ] || continue
        env="$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null || true)"
        case "$env" in
            *"WINEPREFIX=$p"*) printf '%s ' "$pid" ;;
        esac
    done
}

patch_needs_snapshot() {
    python3 - "$PATCHES" "$ID" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1], encoding="utf-8"))
patch = next((p for p in doc.get("patches", []) if p["id"] == sys.argv[2]), None)
if not patch:
    print("missing")
    sys.exit(0)
kinds = {a.get("kind") for a in patch.get("actions", [])}
risky = kinds & {"reg", "script", "file_copy", "file_delete", "rewrite_paths", "shim"}
needs_reg = "reg" in kinds or any(a.get("kind") == "reg" for a in patch.get("undo", []))
print(f"{patch.get('tier', '?')}|{'yes' if risky else 'no'}|{'yes' if needs_reg else 'no'}")
PY
}

# ---------------------------------------------------------------- list
if [ "$CMD" = "list" ]; then
    wpa_head "补丁库与账本"
    python3 "$ENGINE" list "${E_ARGS[@]}"
    wpa_next \
        "scripts/patch.sh suggest --prefix \"${PREFIX:-<prefix>}\" --gate <gate.json> [--log <日志>]" \
        "references/patching.md §1 两个执行器 / §2 补丁分层 / §5 回滚矩阵" \
        "-" \
        "看到 L2 就直接 apply（必须先 --allow-shim 且理解它不保证能加载）"
    exit $?
fi

# ---------------------------------------------------------------- suggest
if [ "$CMD" = "suggest" ]; then
    [ "$JSON" -eq 1 ] && E_ARGS+=(--json)
    if [ "$JSON" -eq 1 ]; then
        # JSON 模式必须输出纯 JSON（供 route/agent 解析），不要混 NEXT 文本
        python3 "$ENGINE" suggest "${E_ARGS[@]}"
        exit $?
    fi
    wpa_head "补丁建议"
    python3 "$ENGINE" suggest "${E_ARGS[@]}"
    rc=$?
    wpa_next \
        "有自动补丁 → scripts/patch.sh apply --id <id> --prefix \"${PREFIX:-<prefix>}\"（先 dry-run）；只有签名 → 按上面的 remedy 手动处置" \
        "references/patching.md §3 安全流程 / §2 补丁分层、references/community-issues.md" \
        "建议与实测冲突时以实测为准：先 undo 再换方案" \
        "把建议当命令直接批量 --yes / 把没有补丁的签名硬套成补丁"
    exit "$rc"
fi

# ---------------------------------------------------------------- apply / undo / verify
[ -n "$ID" ] || { wpa_err "$CMD 需要 --id <补丁id>"; exit 2; }
[ -n "$PREFIX" ] || { wpa_err "$CMD 需要 --prefix <prefix>"; exit 2; }
[ -d "$PREFIX" ] || { wpa_err "prefix 不存在: $PREFIX"; exit 2; }
PREFIX_ABS="$(cd "$PREFIX" && pwd)"

INFO="$(patch_needs_snapshot)"
if [ "$INFO" = "missing" ]; then
    wpa_err "补丁库里没有 id=$ID（用 patch.sh list 看全量）"
    exit 2
fi
TIER="$(printf '%s' "$INFO" | cut -d'|' -f1)"
NEEDS_SNAP="$(printf '%s' "$INFO" | cut -d'|' -f2)"
NEEDS_REG="$(printf '%s' "$INFO" | cut -d'|' -f3)"

if [ "$CMD" = "verify" ]; then
    wpa_head "验证补丁 $ID"
    python3 "$ENGINE" verify --id "$ID" "${E_ARGS[@]}"
    rc=$?
    wpa_next \
        "验证 fail → scripts/patch.sh undo --id \"$ID\" --prefix \"$PREFIX_ABS\" --yes" \
        "references/patching.md §3 安全流程" \
        "undetermined 不是通过：缺前置时先补前置再验" \
        "把 undetermined 当成 pass"
    exit "$rc"
fi

if [ "$CMD" = "undo" ]; then
    wpa_head "回滚补丁 $ID"
    if [ "$YES" -ne 1 ]; then
        wpa_note "未给 --yes：只显示将回滚什么，不动文件"
        python3 "$ENGINE" plan --id "$ID" "${E_ARGS[@]}"
        wpa_next \
            "确认后执行：scripts/patch.sh undo --id \"$ID\" --prefix \"$PREFIX_ABS\" --yes" \
            "references/patching.md §3 安全流程" \
            "-" \
            "不看清单直接 --yes"
        exit 3
    fi
    python3 "$ENGINE" undo --id "$ID" "${E_ARGS[@]}"
    rc=$?
    wpa_next \
        "回滚后重跑验证：scripts/verify-app.sh --prefix \"$PREFIX_ABS\" --exe <主程序>" \
        "references/patching.md §3 安全流程" \
        "回滚后仍异常 → 用 scripts/snapshot-prefix.sh --restore <快照> --yes 整体回退" \
        "回滚后立刻重装同一补丁（先查根因）"
    exit "$rc"
fi

# ---- apply ----
wpa_head "应用补丁 $ID（$TIER）"

if [ "$YES" -ne 1 ]; then
    wpa_note "未给 --yes：dry-run，不写任何东西"
    python3 "$ENGINE" plan --id "$ID" "${E_ARGS[@]}"
    plan_rc=$?
    python3 "$ENGINE" apply --id "$ID" --dry-run "${E_ARGS[@]}"
    rc=$?
    [ "$plan_rc" -ne 0 ] && rc="$plan_rc"
    wpa_next \
        "确认清单无误后执行：scripts/patch.sh apply --id \"$ID\" --prefix \"$PREFIX_ABS\" --yes" \
        "references/patching.md §2 补丁分层 / §5 回滚矩阵" \
        "清单里有你不理解的项 → 先问人，不要盲签" \
        "跳过 dry-run 直接 --yes"
    exit "$rc"
fi

# 写操作前的三道护栏
if [ "$NEEDS_REG" = "yes" ]; then
    BUSY="$(prefix_busy "$PREFIX_ABS" || true)"
    if [ -n "$BUSY" ]; then
        wpa_err "prefix 里有 Wine 进程在跑（pid: $BUSY）：现在改 user.reg 会在进程退出时被覆盖"
        wpa_ask \
            "该补丁要写 HKCU 注册表，但 prefix 正在使用" \
            "(1) 请用户关闭该 prefix 下的程序后重跑；(2) 改用不改注册表的等效方案；(3) 放弃该补丁" \
            "选 (1)：让用户自己关程序，本 skill 不杀进程" \
            "用 wineserver -k / pkill 强行清场"
        exit 3
    fi
fi

if [ "$NEEDS_SNAP" = "yes" ] && [ "$NO_SNAPSHOT" -ne 1 ]; then
    SNAP_NAME="pre-${ID}-$(wpa_ts)"
    SNAP_LOG="/dev/null"
    if [ -n "$RUN_DIR" ]; then
        mkdir -p "$RUN_DIR/logs" 2>/dev/null || true
        [ -d "$RUN_DIR/logs" ] && SNAP_LOG="$RUN_DIR/logs/snapshot.log"
    fi
    wpa_note "打快照: $SNAP_NAME"
    if "$WPA_ROOT/scripts/snapshot-prefix.sh" --prefix "$PREFIX_ABS" --name "$SNAP_NAME" >"$SNAP_LOG" 2>&1; then
        wpa_ok "快照完成（回滚: scripts/snapshot-prefix.sh --prefix \"$PREFIX_ABS\" --restore $SNAP_NAME --yes）"
    else
        if [ "$TIER" = "L0" ]; then
            wpa_warn "快照失败（见 $SNAP_LOG）；L0 补丁只改环境文件，靠账本备份回滚，继续"
        else
            wpa_err "快照失败：$TIER 补丁必须先有快照（装 rsync，或确认后加 --no-snapshot）。日志: $SNAP_LOG"
            exit 3
        fi
    fi
elif [ "$NEEDS_SNAP" = "yes" ]; then
    wpa_warn "已按 --no-snapshot 跳过快照：出问题只能靠账本备份回滚"
fi

python3 "$ENGINE" apply --id "$ID" "${E_ARGS[@]}"
rc=$?

if [ "$rc" -eq 0 ] && [ -n "$RUN_DIR" ]; then
    python3 - "$RUN_DIR/patches.json" "$ID" "$TIER" "$(wpa_iso)" <<'PY' 2>/dev/null || true
import json, os, sys
path, pid, tier, ts = sys.argv[1:5]
data = {"schema": 1, "applied": []}
if os.path.isfile(path):
    try:
        data = json.load(open(path, encoding="utf-8"))
    except Exception:
        pass
data.setdefault("applied", [])
if not any(a.get("id") == pid for a in data["applied"]):
    data["applied"].append({"id": pid, "tier": tier, "at": ts})
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, path)
PY
fi

if [ "$rc" -ne 0 ]; then
    wpa_next \
        "scripts/patch.sh undo --id \"$ID\" --prefix \"$PREFIX_ABS\" --yes（或用快照整体回退）" \
        "references/patching.md §3 安全流程" \
        "undo 后仍异常 → 查 $PREFIX_ABS/.wine-patches/ledger.json 里记录的实际动作" \
        "失败后继续叠加下一个补丁"
    exit "$rc"
fi

wpa_next \
    "一次只改一层：重跑 scripts/verify-app.sh --prefix \"$PREFIX_ABS\" --exe <主程序> 确认没引入新问题" \
    "references/patching.md §3 安全流程、references/acceptance.md §自动项" \
    "验证退步 → 立刻 undo，不要叠加第二个补丁" \
    "同一轮里连打多个补丁 / 不验证就继续"
exit 0
