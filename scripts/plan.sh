#!/usr/bin/env bash
# plan.sh —— 计划层总控：预检 → 案例匹配 → 资料检索 → 合成 plan.json。
#
# 用法：
#   plan.sh --run-dir <目录> --app "<软件名>" --installer <安装包> --prefix <prefix路径>
#   plan.sh --run-dir <目录> --app "..." --prefix <P> --skip-analysis   # 已装好，只规划补丁
#   plan.sh ... --offline            # 不抓 URL（research 只扫本地）
#   plan.sh ... --skip-research      # 完全跳过资料检索
#
# 它做什么：
#   1. 要求 run-dir 里已有 gate.json（没闸门就没有计划——这是硬约束）
#   2. analyze-installer.sh 出 evidence.md + facts.json
#   3. match-case.py 按信号给案例打分 → cases.json
#   4. research-app.sh 扫本地 vendor/case 文档（+ 可选 URL）→ research.json
#   5. plan-engine.py 合成 plan.json：可执行步骤 / 人工项 / 已跳过 / 阻断 / 建议补丁
#
# 它不做什么：不写 prefix、不装任何东西、不启动应用。plan.json 是**待执行清单**，
# 真正动手的是 apply-plan.sh（默认 dry-run）。
#
# 退出码：0 计划可用；1 步骤失败；2 参数错误；3 缺 gate.json 或计划含 blocker（需人决策）
# shellcheck shell=bash

set -uo pipefail
# shellcheck source=lib/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

APP=""; SLUG=""; INSTALLER=""; PREFIX=""; RUN_DIR=""
OFFLINE=0; SKIP_RESEARCH=0; SKIP_ANALYSIS=0

usage() { sed -n '2,26p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while [ "$#" -gt 0 ]; do
    case "$1" in
        --app)           [ "$#" -ge 2 ] || { wpa_err "--app 缺少取值"; exit 2; }; APP="$2"; shift 2 ;;
        --slug)          [ "$#" -ge 2 ] || { wpa_err "--slug 缺少取值"; exit 2; }; SLUG="$2"; shift 2 ;;
        --installer)     [ "$#" -ge 2 ] || { wpa_err "--installer 缺少取值"; exit 2; }; INSTALLER="$2"; shift 2 ;;
        --prefix)        [ "$#" -ge 2 ] || { wpa_err "--prefix 缺少取值"; exit 2; }; PREFIX="$2"; shift 2 ;;
        --run-dir)       [ "$#" -ge 2 ] || { wpa_err "--run-dir 缺少取值"; exit 2; }; RUN_DIR="$2"; shift 2 ;;
        --offline)       OFFLINE=1; shift ;;
        --skip-research) SKIP_RESEARCH=1; shift ;;
        --skip-analysis) SKIP_ANALYSIS=1; shift ;;
        -h|--help)       usage; exit 0 ;;
        *) wpa_err "未知参数: $1"; usage >&2; exit 2 ;;
    esac
done

[ -n "$APP" ] || { wpa_err '缺少 --app "<软件名>"'; usage >&2; exit 2; }
[ -n "$PREFIX" ] || { wpa_err "缺少 --prefix <prefix路径>"; usage >&2; exit 2; }
if [ "$SKIP_ANALYSIS" -eq 0 ] && [ -z "$INSTALLER" ]; then
    wpa_err "缺少 --installer <安装包>（已装好、只想规划补丁时加 --skip-analysis）"
    exit 2
fi

RUN_DIR="$(wpa_run_dir_use "$RUN_DIR" "$(wpa_slug "$APP")")" || { wpa_err "无法创建 run-dir"; exit 1; }
[ -n "$SLUG" ] || SLUG="$(wpa_slug "$APP")"
mkdir -p "$RUN_DIR/logs" 2>/dev/null || true

wpa_head "计划层"
wpa_note "run-dir : $RUN_DIR"
wpa_note "软件    : $APP"
wpa_note "prefix  : $PREFIX"
[ -n "$INSTALLER" ] && wpa_note "安装包  : $INSTALLER"
wpa_upstream_notice

# ---------------------------------------------------------------- 0. 闸门必须先过
GATE="$RUN_DIR/gate.json"
if [ ! -f "$GATE" ]; then
    wpa_err "run-dir 里没有 gate.json：先跑闸门，再谈计划"
    wpa_next \
        "scripts/gate.sh --prefix \"$PREFIX\" --app \"$APP\"${INSTALLER:+ --installer \"$INSTALLER\"} --run-dir \"$RUN_DIR\"" \
        "references/agent-protocol.md §3 run-dir 契约 / §4 阶段与产物" \
        "闸门退出码 1=no-go → scripts/evolve.sh --status blocked；3=需要人确认" \
        "跳过闸门直接规划（闸门是判定，计划是执行清单，顺序不能反）"
    exit 3
fi
GATE_VERDICT="$(wpa_json_get "$GATE" verdict 2>/dev/null || echo unknown)"
if [ "$GATE_VERDICT" = "no-go" ]; then
    wpa_err "闸门判决 no-go：不生成计划"
    wpa_next \
        "scripts/evolve.sh --run-dir \"$RUN_DIR\" --app \"$APP\" --slug \"$SLUG\" --status blocked" \
        "$GATE 的 blockers" \
        "-" \
        "绕过闸门继续 / 换软件名重试同一个包"
    exit 3
fi

CUSTOM=0
if wpa_json_bool "$GATE" wine.custom || wpa_json_bool "$GATE" neutron.runtime_wine; then
    CUSTOM=1
fi
NEUTRON=0
if wpa_json_bool "$GATE" neutron.prefix || wpa_is_neutron_prefix "$PREFIX"; then
    NEUTRON=1
fi
PREFIX_FS="$(wpa_json_get "$GATE" prefix_state.fs 2>/dev/null || true)"
SESSION="$(wpa_json_get "$GATE" session 2>/dev/null || true)"
WINE_VER="$(wpa_json_get "$GATE" wine.version 2>/dev/null || true)"
wpa_note "闸门    : $GATE_VERDICT（custom_wine=$CUSTOM neutron_prefix=$NEUTRON fs=${PREFIX_FS:-?} session=${SESSION:-?}）"

# ---------------------------------------------------------------- 1. 预检
FACTS="$RUN_DIR/facts.json"
EVIDENCE="$RUN_DIR/evidence.md"
if [ "$SKIP_ANALYSIS" -eq 1 ]; then
    wpa_note "预检    : 已按 --skip-analysis 跳过"
    if [ ! -f "$FACTS" ]; then
        printf '{"schema":1,"app":"%s","installer":{"path":"","type":"","type_desc":""},"arch":"unknown","imports":[],"classified":{},"notes":["--skip-analysis：未做静态预检"]}\n' \
            "$APP" > "$FACTS"
    fi
else
    printf '\n  → 预检安装包\n'
    if ! "$WPA_ROOT/scripts/analyze-installer.sh" --file "$INSTALLER" --out "$EVIDENCE" --facts "$FACTS" \
            --app "$APP" >"$RUN_DIR/logs/analyze.log" 2>&1; then
        wpa_err "预检失败（见 $RUN_DIR/logs/analyze.log）"
        exit 1
    fi
    wpa_ok "evidence: $EVIDENCE"
    wpa_ok "facts   : $FACTS"
fi

# ---------------------------------------------------------------- 2. 案例匹配
CASES="$RUN_DIR/cases.json"
printf '\n  → 匹配实测案例\n'
MATCH_ARGS=(--facts "$FACTS" --app "$APP" --custom-wine "$CUSTOM" --out "$CASES")
[ -n "$PREFIX_FS" ] && MATCH_ARGS+=(--prefix-fs "$PREFIX_FS")
[ -n "$SESSION" ] && MATCH_ARGS+=(--session "$SESSION")
[ -n "$WINE_VER" ] && MATCH_ARGS+=(--wine-version "$WINE_VER")
python3 "$WPA_ROOT/scripts/match-case.py" "${MATCH_ARGS[@]}" || wpa_warn "案例匹配异常（不阻断）"

# ---------------------------------------------------------------- 3. 资料检索
RESEARCH="$RUN_DIR/research.json"
if [ "$SKIP_RESEARCH" -eq 1 ]; then
    wpa_note "资料    : 已按 --skip-research 跳过"
else
    printf '\n  → 检索资料\n'
    R_ARGS=(--app "$APP" --run-dir "$RUN_DIR")
    [ "$OFFLINE" -eq 1 ] && R_ARGS+=(--offline)
    "$WPA_ROOT/scripts/research-app.sh" "${R_ARGS[@]}" >"$RUN_DIR/logs/research.log" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ]; then
        wpa_ok "research: $RESEARCH"
    elif [ "$rc" -eq 3 ]; then
        wpa_warn "本地没有相关资料（退出码 3）：需要 agent 自行联网查 AppDB/Bugzilla，再用 --record 写回"
    else
        wpa_warn "资料检索异常（退出码 $rc，见 $RUN_DIR/logs/research.log）"
    fi
fi

# ---------------------------------------------------------------- 4. 合成 plan.json
PLAN="$RUN_DIR/plan.json"
printf '\n  → 合成计划\n'
ENGINE_ARGS=(--facts "$FACTS" --out "$PLAN" --app "$APP" --slug "$SLUG" --prefix "$PREFIX"
             --custom-wine "$CUSTOM" --neutron-prefix "$NEUTRON" --gate "$GATE" --cases "$CASES")
[ -n "$INSTALLER" ] && ENGINE_ARGS+=(--installer "$INSTALLER")
[ -f "$RESEARCH" ] && ENGINE_ARGS+=(--research "$RESEARCH")
if ! python3 "$WPA_ROOT/scripts/lib/plan-engine.py" "${ENGINE_ARGS[@]}"; then
    wpa_err "plan.json 生成失败"
    exit 1
fi

# ---------------------------------------------------------------- 5. 计划摘要
printf '\n  计划摘要:\n'
python3 - "$PLAN" <<'PY'
import json, sys
plan = json.load(open(sys.argv[1], encoding="utf-8"))
steps = plan.get("steps", [])

def show(title, items, fmt):
    if not items:
        return
    print(f"    {title}（{len(items)}）")
    for s in items:
        print(fmt(s))

show("可执行步骤", [s for s in steps if s["status"] == "pending"],
     lambda s: f"      · [L{s['layer']}/{s['confidence']}] {s['id']} → {s.get('cmd') or s.get('verb') or s.get('note', '')[:60]}\n"
               f"        依据: {', '.join(s['evidence'][:4])}")
show("需人工判断", [s for s in steps if s["status"] == "manual"],
     lambda s: f"      · [L{s['layer']}] {s['id']}: {s.get('note', '')[:110]}")
show("已跳过", [s for s in steps if s["status"] == "skipped"],
     lambda s: f"      · {s['id']}: {s.get('skip_reason', '')[:100]}")
show("阻断项", [s for s in steps if s["status"] == "blocked"],
     lambda s: f"      · {s['id']}: {s.get('note', '')[:110]}")

patches = plan.get("patch_suggestions", [])
if patches:
    print(f"    建议补丁（{len(patches)}，只建议不自动应用）")
    for p in patches:
        flag = "需确认" if p.get("requires_confirm") else "可直接应用"
        print(f"      · {p['id']}（{p.get('tier')}，{flag}）{p.get('title', '')}")

cases = plan.get("cases", [])
if cases:
    print(f"    命中案例（{len(cases)}）")
    for c in cases[:3]:
        print(f"      · {c.get('slug')}（{c.get('status')}，{c.get('score')} 分）→ {c.get('file')}")

research = plan.get("research") or {}
if research:
    print(f"    资料: 本地命中 {len(research.get('local_hits', []))} 条 / URL {len(research.get('urls', []))} 个 / 人工记录 {len(research.get('notes', []))} 条")
PY

BLOCKERS="$(wpa_json_get "$PLAN" blockers 2>/dev/null || echo '[]')"
if [ "$BLOCKERS" != "[]" ]; then
    wpa_err "计划含阻断项：$BLOCKERS"
    wpa_ask \
        "静态分析发现结构性障碍（通常是加密狗/许可驱动），Wine 无内核驱动加载能力" \
        "(1) 查厂商是否提供网络许可/软许可；(2) 改用 Windows 虚拟机；(3) 放弃并留档" \
        "先查网络许可：很多厂商的软许可在 Wine 下反而能用" \
        "用破解/绕过授权的手段继续"
    exit 3
fi

read -r PLAN_RUNNABLE PLAN_MANUAL < <(python3 - "$PLAN" <<'PY' 2>/dev/null || echo "0 0"
import json, sys
steps = json.load(open(sys.argv[1], encoding="utf-8")).get("steps") or []
status = [s.get("status") for s in steps]
print(status.count("pending"), status.count("manual"))
PY
)

if [ "${PLAN_RUNNABLE:-0}" -eq 0 ] && [ "${PLAN_MANUAL:-0}" -gt 0 ]; then
    wpa_next \
        "按 plan.json 的 manual 步骤逐条执行（ODIS/CER/DDA 这类安装器动作不会被 apply-plan 自动做）；完成后跑 verify-app.sh" \
        "$EVIDENCE、$PLAN 的 manual 项，以及命中 case（如 references/cases/autocad-2026.md）" \
        "手工项失败 → 按 case/厂商文档止损并记录，不要把它改成 pending 硬自动跑" \
        "把 manual 当 pending 自动执行 / 跳过厂商安装器流程"
    exit 0
fi

if [ "${PLAN_RUNNABLE:-0}" -eq 0 ] && [ "${PLAN_MANUAL:-0}" -eq 0 ]; then
    wpa_warn "计划没有可执行/人工步骤（可能已装好，或只有已跳过项）；先跑 verify-app.sh，不要重复安装"
fi

wpa_next \
    "scripts/apply-plan.sh --plan \"$PLAN\" --prefix \"$PREFIX\" --dry-run（先看清单，确认后再 --apply --yes）" \
    "references/patching.md §3 安全流程 / §5 回滚矩阵、$EVIDENCE" \
    "apply 退出码 3=需要人确认；1=某步失败 → 用 scripts/patch.sh undo 或快照回滚" \
    "不看 dry-run 就 --apply / 不备份就写 prefix / 一次改多层"
exit 0
