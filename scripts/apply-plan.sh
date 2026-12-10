#!/usr/bin/env bash
# apply-plan.sh —— 执行 plan.json 里的可执行步骤（默认 dry-run）。
#
# 用法：
#   apply-plan.sh --plan <plan.json> [--prefix <prefix>] [--run-dir <目录>]
#                 [--dry-run] [--apply --yes] [--only <id,...>] [--skip <id,...>]
#                 [--force] [--json]
#
# 为什么需要它：
#   plan.sh 产出的是**给人看的执行清单**。真动手时必须有第三个东西负责：
#   先备份、逐条执行、记录结果、可重跑（幂等）。这就是 apply-plan.sh。
#
# 安全约定（硬性）：
#   · 默认 dry-run：只打印将执行的命令与理由，不写 prefix。
#   · --apply 必须同时给 --yes；执行前备份 user.reg / system.reg。
#   · 只执行 kind=script 且命令位于本仓库 scripts/ 下的动作；其它命令一律拒绝。
#   · kind=blocker → 拒绝继续（退出码 3），prefix 不动。
#   · kind=manual → 只打印，不执行。
#   · 同一 plan 重跑：fingerprint 相同的已成功步骤打印「已满足」并跳过。
#   · 禁止 wineboot -u / sudo / 杀进程 / rm -rf / 激活绕过（见 common.sh 护栏）。
#
# 退出码：0 全部成功或已满足；1 有动作失败；2 参数错误；3 存在 blocker / 未确认 / prefix 忙
# shellcheck shell=bash

set -uo pipefail
# shellcheck source=lib/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

PLAN=""; PREFIX=""; RUN_DIR=""; JSON=0
APPLY=0; YES=0; FORCE=0; ONLY=""; SKIP=""

usage() { sed -n '2,28p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while [ "$#" -gt 0 ]; do
    case "$1" in
        --plan)    [ "$#" -ge 2 ] || { wpa_err "--plan 缺少取值"; exit 2; }; PLAN="$2"; shift 2 ;;
        --prefix)  [ "$#" -ge 2 ] || { wpa_err "--prefix 缺少取值"; exit 2; }; PREFIX="$2"; shift 2 ;;
        --run-dir) [ "$#" -ge 2 ] || { wpa_err "--run-dir 缺少取值"; exit 2; }; RUN_DIR="$2"; shift 2 ;;
        --only)    [ "$#" -ge 2 ] || { wpa_err "--only 缺少取值"; exit 2; }; ONLY="$2"; shift 2 ;;
        --skip)    [ "$#" -ge 2 ] || { wpa_err "--skip 缺少取值"; exit 2; }; SKIP="$2"; shift 2 ;;
        --dry-run) APPLY=0; shift ;;
        --apply)   APPLY=1; shift ;;
        --yes)     YES=1; shift ;;
        --force)   FORCE=1; shift ;;
        --json)    JSON=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) wpa_err "未知参数: $1"; usage >&2; exit 2 ;;
    esac
done

[ -n "$PLAN" ] || { wpa_err "缺少 --plan <plan.json>"; usage >&2; exit 2; }
[ -f "$PLAN" ] || { wpa_err "plan 不存在: $PLAN"; exit 2; }
[ -n "$RUN_DIR" ] || RUN_DIR="$(dirname "$(readlink -f "$PLAN")")"
mkdir -p "$RUN_DIR/logs" 2>/dev/null || true

dump_json() {
    [ "$JSON" -eq 1 ] && [ -f "$RUN_DIR/apply.json" ] || return 0
    printf '\n  apply.json:\n'
    sed 's/^/    /' "$RUN_DIR/apply.json"
}


# plan 的 prefix 作为默认值
[ -n "$PREFIX" ] || PREFIX="$(wpa_json_get "$PLAN" prefix 2>/dev/null || true)"
[ -n "$PREFIX" ] || { wpa_err "plan 里没有 prefix，且未给 --prefix"; exit 2; }
PREFIX_ABS="$(readlink -f "$PREFIX" 2>/dev/null || printf '%s' "$PREFIX")"

APP="$(wpa_json_get "$PLAN" app 2>/dev/null || true)"
BLOCKERS="$(wpa_json_get "$PLAN" blockers 2>/dev/null || echo '[]')"

wpa_head "执行计划"
wpa_note "plan    : $PLAN"
wpa_note "prefix  : $PREFIX_ABS"
wpa_note "软件    : ${APP:-（未指定）}"
if [ "$APPLY" -eq 1 ] && [ "$YES" -eq 1 ]; then
    wpa_note "模式    : apply（会写 prefix，已给 --yes）"
else
    wpa_note "模式    : dry-run（不写任何东西；确认后加 --apply --yes）"
fi

# ---------------------------------------------------------------- blocker
if [ "$BLOCKERS" != "[]" ]; then
    wpa_err "计划含阻断项：$BLOCKERS"
    wpa_ask \
        "静态分析发现结构性障碍（通常是加密狗/许可驱动），Wine 无法加载内核驱动" \
        "(1) 查厂商网络许可/软许可；(2) 改用 Windows 虚拟机；(3) 放弃并留档" \
        "先查网络许可：部分软许可在 Wine 下可用" \
        "用破解/绕过授权的手段继续"
    STATUS="blocked"
    python3 - "$RUN_DIR/apply.json" "$PLAN" "$APP" "$PREFIX_ABS" "$STATUS" "$(wpa_iso)" <<'PY' 2>/dev/null || true
import json, os, sys
path, plan, app, prefix, status, ts = sys.argv[1:7]
data = {"schema": 1, "app": app, "prefix": prefix, "plan": plan,
        "status": status, "started": ts, "finished": ts, "results": []}
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, path)
PY
    dump_json
    exit 3
fi

# ---------------------------------------------------------------- 待执行清单
# TSV: id  kind  status  layer  command_or_note  fingerprint
STEPS="$RUN_DIR/logs/apply-steps.tsv"
python3 - "$PLAN" "$ONLY" "$SKIP" > "$STEPS" <<'PY' || { wpa_err "解析 plan 失败"; exit 2; }
import hashlib, json, sys
plan_path, only, skip = sys.argv[1:4]
plan = json.load(open(plan_path, encoding="utf-8"))
only = {x.strip() for x in only.split(",") if x.strip()}
skip = {x.strip() for x in skip.split(",") if x.strip()}
for s in plan.get("steps", []):
    sid = s.get("id", "")
    if not sid or (only and sid not in only) or sid in skip:
        continue
    kind = s.get("action", "manual")
    status = s.get("status", "pending")
    cmd = s.get("cmd", "") or s.get("verb", "") or s.get("note", "")
    fp = hashlib.sha256(f"{sid}|{kind}|{cmd}".encode("utf-8")).hexdigest()[:16]
    print("\t".join([sid, kind, status, str(s.get("layer", 0)), cmd.replace("\t", " "), fp]))
PY

NRUN=$(awk -F'\t' '$2!="manual" && $3=="pending"{n++} END{print n+0}' "$STEPS")
NMAN=$(awk -F'\t' '$2=="manual" || $3!="pending"{n++} END{print n+0}' "$STEPS")
NMANUAL=$(awk -F'\t' '$3=="manual"{n++} END{print n+0}' "$STEPS")
wpa_note "可执行  : $NRUN 条"
wpa_note "仅提示  : $NMAN 条（人工项 / 已跳过）"

# ---------------------------------------------------------------- 已满足判定
PREV_OK="$RUN_DIR/logs/apply-prev-ok.tsv"
: > "$PREV_OK"
if [ -f "$RUN_DIR/apply.json" ] && [ "$FORCE" -ne 1 ]; then
    python3 - "$RUN_DIR/apply.json" > "$PREV_OK" <<'PY' 2>/dev/null || true
import json, sys
try:
    data = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    sys.exit(0)
for r in data.get("results", []):
    if r.get("status") == "ok" and r.get("fingerprint"):
        print(f"{r['id']}\t{r['fingerprint']}")
PY
fi

already() {
    local id="$1" fp="$2"
    awk -F'\t' -v i="$id" -v f="$fp" '$1==i && $2==f {found=1} END{exit found?0:1}' "$PREV_OK"
}

# ---------------------------------------------------------------- 干跑 / 确认
if [ "$APPLY" -ne 1 ]; then
    printf '\n  将执行:\n'
    while IFS=$'\t' read -r id kind status layer cmd fp; do
        [ -n "$id" ] || continue
        case "$status" in
            pending) ;;
            blocked) printf '    ⛔ %-18s [L%s] 阻断：%s\n' "$id" "$layer" "$cmd"; continue ;;
            skipped) printf '    ↷  %-18s 已跳过：%s\n' "$id" "${cmd:0:100}"; continue ;;
            *)       printf '    ·  %-18s 人工：%s\n' "$id" "${cmd:0:100}"; continue ;;
        esac
        case "$kind" in
            script)     printf '    ▶ %-18s [L%s] bash -c %s\n' "$id" "$layer" "$cmd" ;;
            winetricks) printf '    ▶ %-18s [L%s] winetricks -q %s\n' "$id" "$layer" "$cmd" ;;
            *)          printf '    · %-18s [L%s] %s（不自动执行）\n' "$id" "$layer" "${cmd:0:120}" ;;
        esac
        already "$id" "$fp" && printf '       ↳ 已满足（上次已成功，重跑会跳过；--force 可重做）\n'
    done < "$STEPS"

    STATUS="dry-run"
    python3 - "$RUN_DIR/apply.json" "$PLAN" "$APP" "$PREFIX_ABS" "$STATUS" "$(wpa_iso)" \
            "$STEPS" "$PREV_OK" <<'PY' 2>/dev/null || true
import json, os, sys
(path, plan, app, prefix, status, ts, steps, prev) = sys.argv[1:9]
ok = set()
for line in open(prev, encoding="utf-8"):
    parts = line.rstrip("\n").split("\t")
    if len(parts) == 2:
        ok.add((parts[0], parts[1]))
results = []
for line in open(steps, encoding="utf-8"):
    parts = line.rstrip("\n").split("\t")
    if len(parts) < 6:
        continue
    sid, kind, st, layer, cmd, fp = parts[:6]
    results.append({"id": sid, "kind": kind, "layer": int(layer), "command": cmd,
                    "fingerprint": fp, "status": "already-satisfied" if (sid, fp) in ok else st})
data = {"schema": 1, "app": app, "prefix": prefix, "plan": plan,
        "status": status, "started": ts, "finished": ts, "results": results}
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, path)
PY
    if [ "$NRUN" -eq 0 ] && [ "$NMANUAL" -gt 0 ]; then
        wpa_next \
            "0 条可执行：按上面 manual 项逐条手工执行（ODIS/CER/DDA 不会被 apply-plan 执行）；完成后跑 verify-app.sh" \
            "$PLAN 的 manual 项、命中 case（如 references/cases/autocad-2026.md）" \
            "手工项失败 → 按 case/厂商文档止损并记录，不要改成 pending 硬自动跑" \
            "对空计划 --apply --yes / 把 manual 当自动步骤"
    elif [ "$NRUN" -eq 0 ]; then
        wpa_next \
            "0 条可执行（全部已跳过）：直接跑 verify-app.sh，不要重复安装" \
            "references/acceptance.md §自动项 / §人工项" \
            "verify 失败 → 按 failed_layers 人工排查" \
            "对空计划 --apply --yes / 重复安装"
    else
        wpa_next \
            "确认清单无误后执行：scripts/apply-plan.sh --plan \"$PLAN\" --prefix \"$PREFIX_ABS\" --apply --yes" \
            "references/patching.md §3 安全流程 / §5 回滚矩阵" \
            "退出码 3=blocker 或需要确认；1=某步失败 → 用 apply.json 定位，必要时快照回滚" \
            "不看 dry-run 直接 --apply / 未备份就写 prefix"
    fi
    dump_json
    exit 0
fi

if [ "$YES" -ne 1 ]; then
    wpa_err "--apply 必须同时给 --yes（写 prefix 是有副作用的动作）"
    wpa_ask \
        "即将按 plan 写入 prefix" \
        "(1) 先跑 dry-run 看清单；(2) 确认后加 --yes；(3) 放弃" \
        "选 (1)：默认就是 dry-run，不需要额外参数" \
        "在没看清单的情况下 --apply --yes"
    exit 3
fi

# ---------------------------------------------------------------- prefix 忙检查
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
if [ "$NRUN" -gt 0 ]; then
    BUSY="$(prefix_busy "$PREFIX_ABS" || true)"
    if [ -n "$BUSY" ]; then
        wpa_err "prefix 里有 Wine 进程在跑（pid: $BUSY）：现在写注册表会在进程退出时被覆盖"
        wpa_ask \
            "需要写 prefix，但它正在被使用" \
            "(1) 请用户关闭该 prefix 下的程序后重跑；(2) 只执行不改注册表的动作；(3) 放弃" \
            "选 (1)：本 skill 不杀进程" \
            "用 wineserver -k / pkill 强行清场"
        exit 3
    fi
fi

# ---------------------------------------------------------------- 备份
BACKUP_DIR=""
if [ "$NRUN" -gt 0 ]; then
    ts="$(wpa_ts)"
    BACKUP_DIR="$RUN_DIR/backup-$ts"
    mkdir -p "$BACKUP_DIR" 2>/dev/null || true
    for f in user.reg system.reg; do
        [ -f "$PREFIX_ABS/$f" ] && cp -a "$PREFIX_ABS/$f" "$BACKUP_DIR/$f" 2>/dev/null || true
    done
    if [ -f "$BACKUP_DIR/user.reg" ]; then
        wpa_ok "已备份 user.reg / system.reg → $BACKUP_DIR"
    else
        wpa_warn "没有备份到 user.reg（prefix 可能未初始化）：继续，但失败时无法按注册表回滚"
    fi
fi

# ---------------------------------------------------------------- 执行
RESULTS="$RUN_DIR/logs/apply-results.tsv"
: > "$RESULTS"
FAILED=0
while IFS=$'\t' read -r id kind status layer cmd fp; do
    [ -n "$id" ] || continue
    if [ "$status" != "pending" ]; then
        printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$kind" "$status" "$layer" "$cmd" "$fp" >> "$RESULTS"
        continue
    fi
    if [ "$kind" = "manual" ]; then
        printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$kind" "manual" "$layer" "$cmd" "$fp" >> "$RESULTS"
        continue
    fi
    if already "$id" "$fp"; then
        wpa_ok "$id 已满足（跳过）"
        printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$kind" "already-satisfied" "$layer" "$cmd" "$fp" >> "$RESULTS"
        continue
    fi

    LOG="$RUN_DIR/logs/apply-$id.log"
    rc=0
    case "$kind" in
        script)
            # 只允许执行仓库内 scripts/ 下的命令（plan-rules 的产物）
            if ! printf '%s' "$cmd" | grep -qE '^(bash )?scripts/[A-Za-z0-9._/-]+'; then
                wpa_err "$id 拒绝执行：命令不在本仓库 scripts/ 下：$cmd"
                printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$kind" "refused" "$layer" "$cmd" "$fp" >> "$RESULTS"
                FAILED=1
                continue
            fi
            if ! wpa_guard_cmd "$cmd"; then
                printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$kind" "refused" "$layer" "$cmd" "$fp" >> "$RESULTS"
                FAILED=1
                continue
            fi
            wpa_note "执行 $id: $cmd"
            ( cd "$WPA_ROOT" && bash -c "$cmd" ) >"$LOG" 2>&1
            rc=$?
            ;;
        winetricks)
            if ! wpa_have winetricks; then
                wpa_err "$id 需要 winetricks，但未安装"
                rc=127
            else
                wpa_note "执行 $id: winetricks -q $cmd"
                ( WINEPREFIX="$PREFIX_ABS" winetricks -q "$cmd" ) >"$LOG" 2>&1
                rc=$?
            fi
            ;;
        *)
            wpa_warn "$id 的 kind=$kind 不自动执行（按人工项处理）"
            printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$kind" "manual" "$layer" "$cmd" "$fp" >> "$RESULTS"
            continue
            ;;
    esac

    if [ "$rc" -eq 0 ]; then
        wpa_ok "$id 完成"
        printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$kind" "ok" "$layer" "$cmd" "$fp" >> "$RESULTS"
    else
        wpa_err "$id 失败（退出码 $rc，日志 $LOG）"
        tail -10 "$LOG" 2>/dev/null | sed 's/^/      /'
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$kind" "failed" "$layer" "$cmd" "$fp" "$rc" >> "$RESULTS"
        FAILED=1
    fi
done < "$STEPS"

# ---------------------------------------------------------------- apply.json
STATUS="applied"
[ "$FAILED" -ne 0 ] && STATUS="failed"
python3 - "$RUN_DIR/apply.json" "$PLAN" "$APP" "$PREFIX_ABS" "$STATUS" "$(wpa_iso)" \
        "$RESULTS" "$BACKUP_DIR" <<'PY' || { wpa_err "apply.json 写入失败"; exit 1; }
import json, os, sys
(path, plan, app, prefix, status, ts, results_file, backup) = sys.argv[1:9]
results = []
for line in open(results_file, encoding="utf-8"):
    p = line.rstrip("\n").split("\t")
    if len(p) < 6:
        continue
    r = {"id": p[0], "kind": p[1], "status": p[2], "layer": int(p[3]),
         "command": p[4], "fingerprint": p[5]}
    if len(p) >= 7 and p[6]:
        r["exit_code"] = int(p[6])
    results.append(r)
data = {"schema": 1, "app": app, "prefix": prefix, "plan": plan,
        "status": status, "finished": ts, "backup": backup, "results": results}
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, path)
PY

wpa_note "apply.json: $RUN_DIR/apply.json"
if [ "$FAILED" -ne 0 ]; then
    wpa_next \
        "scripts/apply-plan.sh --plan \"$PLAN\" --apply --yes --only <失败id>（先看日志）" \
        "references/patching.md §5 回滚矩阵、$RUN_DIR/logs/apply-*.log" \
        "回滚：恢复 $BACKUP_DIR/user.reg 或用 scripts/snapshot-prefix.sh --restore" \
        "失败后继续叠加下一条动作"
    dump_json
    exit 1
fi

wpa_next \
    "scripts/verify-app.sh --prefix \"$PREFIX_ABS\" --exe <主程序> --run-dir \"$RUN_DIR\"" \
    "references/acceptance.md §自动项 / §人工项" \
    "自动项 fail → 加 --auto-fix（最多 3 轮、单层、无改善即回滚）" \
    "只看界面出来就判成功 / 一次改多层"
dump_json
exit 0
