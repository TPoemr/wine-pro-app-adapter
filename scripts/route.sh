#!/usr/bin/env bash
# route.sh —— 本 skill 的**唯一入口**：判定当前阶段，然后打印 == NEXT ==。
#
# 用法：
#   route.sh --app "<软件名>" [--installer <安装包>] [--prefix <路径>] [--goal usable|start-only]
#   route.sh --resume <run-dir>          # 接着上一次继续
#   route.sh --resume <run-dir> --decide "选择 A，理由…"   # 记录人工决策
#   route.sh --app "..." --json          # 额外打印 route.json
#
# 为什么需要它：
#   agent 最容易犯的错不是不会修，而是**跳步**——没做闸门就开装、没预检就试错、
#   界面出来就宣布成功。本脚本把流程钉成一条线：gate → plan → apply → verify → evolve，
#   并用 run-dir 里"产物是否存在"作为唯一判据，不靠记忆。
#
# 它做什么：
#   1. 建（或复用）run-dir：~/.local/state/wine-pro-app-adapter/runs/<slug>-<时间戳>/
#   2. 读 run-dir 里的产物判定阶段（gate.json / plan.json / apply.json / baseline.json / evolve.json）
#   3. 打印产物表、三态约定、自主性分级，以及本阶段的 == NEXT ==
#
# 它不做什么：**不装软件、不写 prefix、不碰任何 Wine 进程**。只读 + 建目录 + 写 route.json。
#
# 退出码：0 正常（含 done）；2 参数错误；3 需要人确认或被闸门判 no-go（应当停下报告）
# shellcheck shell=bash

set -uo pipefail
# shellcheck source=lib/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

APP=""; SLUG=""; INSTALLER=""; PREFIX=""; GOAL="usable"; RESUME=""; JSON=0; DECIDE=""

usage() { sed -n '2,30p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

# 取值型参数统一写法：先确认有值，再 shift 2（避免 flag 被重复传入函数）
while [ "$#" -gt 0 ]; do
    case "$1" in
        --app)       [ "$#" -ge 2 ] || { wpa_err "--app 缺少取值"; exit 2; }; APP="$2"; shift 2 ;;
        --slug)      [ "$#" -ge 2 ] || { wpa_err "--slug 缺少取值"; exit 2; }; SLUG="$2"; shift 2 ;;
        --installer) [ "$#" -ge 2 ] || { wpa_err "--installer 缺少取值"; exit 2; }; INSTALLER="$2"; shift 2 ;;
        --prefix)    [ "$#" -ge 2 ] || { wpa_err "--prefix 缺少取值"; exit 2; }; PREFIX="$2"; shift 2 ;;
        --goal)      [ "$#" -ge 2 ] || { wpa_err "--goal 缺少取值"; exit 2; }; GOAL="$2"; shift 2 ;;
        --resume)    [ "$#" -ge 2 ] || { wpa_err "--resume 缺少取值"; exit 2; }; RESUME="$2"; shift 2 ;;
        --decide)    [ "$#" -ge 2 ] || { wpa_err "--decide 缺少取值"; exit 2; }; DECIDE="$2"; shift 2 ;;
        --json)      JSON=1; shift ;;
        -h|--help)   usage; exit 0 ;;
        *) wpa_err "未知参数: $1"; usage >&2; exit 2 ;;
    esac
done

if [ -z "$RESUME" ] && [ -z "$APP" ]; then
    wpa_err '需要 --app "<软件名>" 或 --resume <run-dir>'
    usage >&2
    exit 2
fi
case "$GOAL" in
    usable|start-only) ;;
    *) wpa_err "--goal 只能是 usable 或 start-only（收到: $GOAL）"; exit 2 ;;
esac

# ---------------------------------------------------------------- run-dir
if [ -n "$RESUME" ]; then
    RUN_DIR="${RESUME%/}"
    [ -d "$RUN_DIR" ] || { wpa_err "run-dir 不存在: $RUN_DIR"; exit 2; }
    # 续跑时从 route.json 补回上下文
    if [ -f "$RUN_DIR/route.json" ]; then
        [ -n "$APP" ]       || APP="$(wpa_json_get "$RUN_DIR/route.json" app 2>/dev/null || true)"
        [ -n "$INSTALLER" ] || INSTALLER="$(wpa_json_get "$RUN_DIR/route.json" installer 2>/dev/null || true)"
        [ -n "$PREFIX" ]    || PREFIX="$(wpa_json_get "$RUN_DIR/route.json" prefix 2>/dev/null || true)"
        [ -n "$SLUG" ]      || SLUG="$(wpa_json_get "$RUN_DIR/route.json" slug 2>/dev/null || true)"
    fi
else
    [ -n "$SLUG" ] || SLUG="$(wpa_slug "$APP")"
    RUN_DIR="$(wpa_run_dir_new "$SLUG")" || {
        wpa_err "无法创建 run-dir（检查 $WPA_RUNS_DIR 是否可写）"; exit 1
    }
fi
[ -n "$SLUG" ] || SLUG="$(wpa_slug "$APP")"
[ -n "$SLUG" ] || SLUG="run"

if [ -n "$DECIDE" ]; then
    wpa_decision "$RUN_DIR" "人工决策" "$DECIDE"
    wpa_ok "已记录决策到 $RUN_DIR/decisions.md"
fi

# ---------------------------------------------------------------- 已安装副本漂移
DRIFT=""
_rv="$(wpa_skill_version)"
for _d in "$HOME/.qoder-cn" "$HOME/.claude" "$HOME/.workbuddy"; do
    _f="$_d/skills/wine-pro-app-adapter/SKILL.md"
    [ -f "$_f" ] || continue
    _iv="$(sed -n 's/^[[:space:]]*version:[[:space:]]*"\{0,1\}\([^"[:space:]]*\)"\{0,1\}[[:space:]]*$/\1/p' \
           "$_f" | head -1)"
    if [ -n "$_iv" ] && [ -n "$_rv" ] && [ "$_iv" != "$_rv" ]; then
        DRIFT="${DRIFT}${DRIFT:+；}${_d##*/}=$_iv≠仓库$_rv"
    fi
done
if [ -n "$DRIFT" ]; then
    DRIFT="已安装副本版本漂移（$DRIFT）：先跑 ./dev-sync.sh --fast，否则 agent 用的是旧流程"
fi

# ---------------------------------------------------------------- 阶段判定
has() { [ -f "$RUN_DIR/$1" ]; }

GATE_VERDICT=""
has gate.json && GATE_VERDICT="$(wpa_json_get "$RUN_DIR/gate.json" verdict 2>/dev/null || true)"
APPLY_STATUS=""
has apply.json && APPLY_STATUS="$(wpa_json_get "$RUN_DIR/apply.json" status 2>/dev/null || true)"

if ! has gate.json; then
    STAGE="gate"
elif [ "$GATE_VERDICT" = "no-go" ]; then
    STAGE="blocked"
elif [ "$GATE_VERDICT" = "undetermined" ]; then
    STAGE="confirm"
elif ! has plan.json; then
    STAGE="plan"
elif [ -z "$APPLY_STATUS" ] || [ "$APPLY_STATUS" = "dry-run" ]; then
    STAGE="apply"
elif [ "$APPLY_STATUS" = "blocked" ]; then
    STAGE="blocked"
elif ! has baseline.json; then
    STAGE="verify"
elif ! has deliver.json; then
    STAGE="deliver"
elif ! has evolve.json; then
    STAGE="evolve"
else
    STAGE="done"
fi

# ---------------------------------------------------------------- route.json
python3 - "$RUN_DIR/route.json" "$APP" "$SLUG" "$INSTALLER" "$PREFIX" "$GOAL" "$STAGE" \
        "$(wpa_skill_version)" "$(wpa_iso)" <<'PY' || { wpa_err "route.json 写入失败"; exit 1; }
import json, os, sys
path, app, slug, installer, prefix, goal, stage, ver, ts = sys.argv[1:10]
prev = {}
if os.path.exists(path):
    try:
        prev = json.load(open(path, encoding="utf-8"))
    except Exception:
        prev = {}
data = {
    "schema": 1,
    "skill_version": ver,
    "app": app or prev.get("app", ""),
    "slug": slug or prev.get("slug", ""),
    "installer": installer or prev.get("installer", ""),
    "prefix": prefix or prev.get("prefix", ""),
    "goal": goal,
    "stage": stage,
    "created": prev.get("created", ts),
    "updated": ts,
    "history": (prev.get("history", []) + [stage])[-20:],
}
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, path)
PY

# ---------------------------------------------------------------- 输出
wpa_head "wine-pro-app-adapter $(wpa_skill_version) · 路由"
wpa_note "run-dir : $RUN_DIR"
wpa_note "软件    : ${APP:-（未指定）}"
wpa_note "安装包  : ${INSTALLER:-（未指定）}"
wpa_note "prefix  : ${PREFIX:-（未指定）}"
wpa_note "目标    : $GOAL（usable=装完能用；start-only=能启动即可）"
wpa_note "阶段    : $STAGE"
[ -n "$DRIFT" ] && wpa_warn "$DRIFT"
wpa_upstream_notice

printf '\n  产物:\n'
for f in gate.json plan.json apply.json baseline.json deliver.json evolve.json; do
    if [ -f "$RUN_DIR/$f" ]; then
        printf '    ✅ %-14s\n' "$f"
    else
        printf '    ·  %-14s 未生成\n' "$f"
    fi
done
[ -n "$GATE_VERDICT" ] && printf '    闸门判决 : %s\n' "$GATE_VERDICT"
[ -n "$APPLY_STATUS" ] && printf '    应用状态 : %s\n' "$APPLY_STATUS"

printf '\n  三态    : pass / fail / undetermined（undetermined 既不是通过也不是失败）\n'
printf '  自主性  : auto=只读·dry-run·快照 | ask=写 prefix·装 verb·换 GPU·重启 wineserver\n'
printf '            never=%s\n' "$(wpa_forbidden_note)"

INST_ARG=""
[ -n "$INSTALLER" ] && INST_ARG=" --installer \"$INSTALLER\""

case "$STAGE" in
gate)
    wpa_next \
        "scripts/gate.sh --prefix \"${PREFIX:-<prefix>}\" --app \"${APP:-<软件名>}\"${INST_ARG} --run-dir \"$RUN_DIR\"" \
        "references/agent-protocol.md §1 三态 / §2 自主性、references/methodology.md §1.3（32 位判定）" \
        "退出码 1=这台机装不上 → 直接 scripts/evolve.sh --run-dir \"$RUN_DIR\" --status blocked 留档；退出码 3=需要人确认 → 按 ASK 问人" \
        "反复试错代替判定 / 补 syswow64 硬试 / wineboot -u" ;;
plan)
    wpa_next \
        "scripts/plan.sh --run-dir \"$RUN_DIR\" --app \"${APP:-<软件名>}\" --prefix \"${PREFIX:-<prefix>}\"${INST_ARG}" \
        "references/preflight.md §3 报告逐节解读 + match-case 点名的 references/cases/*.md" \
        "退出码 3=资料不足或离线降级 → 记进 decisions.md 后继续；退出码 1=报告写不出 → 先确认安装包可读" \
        "跳过预检直接开装 / 凭印象猜该装什么运行库" ;;
apply)
    wpa_next \
        "scripts/apply-plan.sh --plan \"$RUN_DIR/plan.json\" --prefix \"${PREFIX:-<prefix>}\" --dry-run，确认清单后再加 --apply --yes" \
        "references/patching.md §3 安全流程 / §5 回滚矩阵" \
        "退出码 3=计划含 blocker → 停手；退出码 1=某步失败 → scripts/patch.sh undo 或 scripts/snapshot-prefix.sh restore" \
        "没看 dry-run 就 --apply / 不备份就写 prefix" ;;
verify)
    wpa_next \
        "scripts/verify-app.sh --prefix \"${PREFIX:-<prefix>}\" --exe \"<主程序相对 prefix 的路径>\" --run-dir \"$RUN_DIR\"" \
        "references/acceptance.md §自动项 / §人工项" \
        "自动项 fail → 加 --auto-fix（最多 3 轮、单层、无改善即回滚）；退出码 4=轮次用尽 → 停手报告" \
        "只看界面出来就判成功 / 一次改多层" ;;
deliver)
    wpa_next \
        "scripts/deliver.sh --run-dir \"$RUN_DIR\" --app \"${APP:-<软件名>}\" --prefix \"${PREFIX:-<prefix>}\" --exe \"<主程序相对路径>\" [--app-id <id>] --yes" \
        "references/agent-protocol.md §4 阶段与产物、references/acceptance.md §人工项" \
        "没有图标/不想做桌面集成 → 加 --skip（会写 status=skipped 的 deliver.json，不假装交付）" \
        "未验证就交付 / 声称看过界面" ;;
evolve)
    wpa_next \
        "scripts/evolve.sh --run-dir \"$RUN_DIR\" --app \"${APP:-<软件名>}\" --slug \"$SLUG\" --status <working|partial|broken|blocked>" \
        "references/evolution.md §固定动作、references/cases/_template.md" \
        "门禁未过（./validate.sh 或 ./evals/run-evals.sh 红）→ 保留现场，把红灯项列进报告" \
        "自动 git commit / push（需人授权）" ;;
blocked)
    wpa_next \
        "scripts/evolve.sh --run-dir \"$RUN_DIR\" --app \"${APP:-<软件名>}\" --slug \"$SLUG\" --status blocked（失败的案例是本 skill 最值钱的资产）" \
        "references/cases/_template.md §边界与止损判据、$RUN_DIR/gate.json 的 blockers" \
        "-" \
        "换个软件名重试同一个包 / 用绕过授权或 DRM 的手段继续 / 把 no-go 写成 partial" ;;
confirm)
    wpa_next \
        "按 gate 的 == ASK == 问人，拿到答复后 scripts/route.sh --resume \"$RUN_DIR\"" \
        "$RUN_DIR/gate.json 的 undetermined 项" \
        "人不答复 → 保留 run-dir 并如实报告\"无法判定\"，不要写成失败或成功" \
        "把 undetermined 当成 pass 或 fail / 自己替人拍板" ;;
done)
    wpa_next \
        "交付：prefix 路径、启动器、验收数字（import_dll / 模块数 / RSS）、已知边界；是否提交由人决定" \
        "$RUN_DIR/baseline.json、references/acceptance.md §人工项" \
        "-" \
        "未经授权 git commit / push；把未验证项写成已验证" ;;
esac

if [ "$JSON" -eq 1 ] && [ -f "$RUN_DIR/route.json" ]; then
    printf '\n  route.json:\n'
    sed 's/^/    /' "$RUN_DIR/route.json"
fi

case "$STAGE" in
    blocked|confirm) exit 3 ;;
esac
exit 0
