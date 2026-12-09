#!/usr/bin/env bash
# evolve.sh —— 一条命令把 run-dir 沉淀为 case + 索引 + eval + 版本建议。
#
# 用法：
#   evolve.sh --run-dir <目录> --app "<名称>" --slug <slug> --status <working|partial|broken|blocked>
#             [--bump patch|minor] [--dry-run] [--skip-gates] [--repo <仓库根>]
#
# 为什么需要它：
#   2.5 的自进化是 7 步人工清单，最容易漏的是「失败/止损也要留档」。
#   本脚本把「case + 索引 + eval stub + 门禁 + git 摘要」做成一条命令，
#   但**不替人判断**：不自动 commit / push / 改 git config。
#
# 行为：
#   1. 生成/更新 references/cases/<slug>.md（只覆盖 <!-- auto:* --> 段，保留人工段落）
#   2. 更新 cases 索引
#   3. 追加 eval stub 与 trigger 样本（按 slug 幂等，不重复追加）
#   4. 跑 ./validate.sh 与 ./evals/run-evals.sh；失败则保留现场并退出 1
#   5. --bump 才改 SKILL.md 版本并写 CHANGELOG 条目；否则只在 [Unreleased] 下记草稿
#   6. 打印 git status / diff --stat，提示「待人工 review」
#
# 自检（写入前拒绝）：密钥/token、UNPP、sudo、rm -rf、wineboot -u；个人家目录替换为 ~。
#
# 退出码：0 完成；1 门禁未通过；2 参数错误；3 自检拒绝
# shellcheck shell=bash

set -uo pipefail
# shellcheck source=lib/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

RUN_DIR=""; APP=""; SLUG=""; STATUS=""; BUMP=""; REPO="$WPA_ROOT"
DRY=0; SKIP_GATES=0

usage() { sed -n '2,30p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while [ "$#" -gt 0 ]; do
    case "$1" in
        --run-dir) [ "$#" -ge 2 ] || { wpa_err "--run-dir 缺少取值"; exit 2; }; RUN_DIR="$2"; shift 2 ;;
        --app)     [ "$#" -ge 2 ] || { wpa_err "--app 缺少取值"; exit 2; }; APP="$2"; shift 2 ;;
        --slug)    [ "$#" -ge 2 ] || { wpa_err "--slug 缺少取值"; exit 2; }; SLUG="$2"; shift 2 ;;
        --status)  [ "$#" -ge 2 ] || { wpa_err "--status 缺少取值"; exit 2; }; STATUS="$2"; shift 2 ;;
        --bump)    [ "$#" -ge 2 ] || { wpa_err "--bump 缺少取值"; exit 2; }; BUMP="$2"; shift 2 ;;
        --repo)    [ "$#" -ge 2 ] || { wpa_err "--repo 缺少取值"; exit 2; }; REPO="$2"; shift 2 ;;
        --dry-run) DRY=1; shift ;;
        --skip-gates) SKIP_GATES=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) wpa_err "未知参数: $1"; usage >&2; exit 2 ;;
    esac
done

[ -n "$RUN_DIR" ] || { wpa_err "缺少 --run-dir"; exit 2; }
[ -d "$RUN_DIR" ] || { wpa_err "run-dir 不存在: $RUN_DIR"; exit 2; }
[ -n "$APP" ] || { wpa_err '缺少 --app "<软件名>"'; exit 2; }
[ -n "$SLUG" ] || SLUG="$(wpa_slug "$APP")"
[ -n "$SLUG" ] || { wpa_err "无法生成 slug，请用 --slug"; exit 2; }
case "$STATUS" in
    working|partial|broken|blocked) ;;
    *) wpa_err "--status 只能是 working|partial|broken|blocked"; exit 2 ;;
esac
case "$BUMP" in
    ""|patch|minor) ;;
    *) wpa_err "--bump 只能是 patch 或 minor"; exit 2 ;;
esac
[ -f "$REPO/SKILL.md" ] || { wpa_err "repo 不像 skill 仓库（缺 SKILL.md）: $REPO"; exit 2; }
ENGINE="$REPO/scripts/lib/evolve-engine.py"
[ -f "$ENGINE" ] || { wpa_err "缺 evolve-engine.py: $ENGINE"; exit 2; }

wpa_head "自进化沉淀"
wpa_note "run-dir : $RUN_DIR"
wpa_note "软件    : $APP"
wpa_note "slug    : $SLUG"
wpa_note "状态    : $STATUS"
[ -n "$BUMP" ] && wpa_note "版本    : --bump $BUMP"
wpa_note "仓库    : $REPO"
[ "$DRY" -eq 1 ] && wpa_note "模式    : dry-run（不写任何文件）"

ENG_ARGS=(--run-dir "$RUN_DIR" --app "$APP" --slug "$SLUG" --status "$STATUS" --repo "$REPO")
[ -n "$BUMP" ] && ENG_ARGS+=(--bump "$BUMP")
[ "$DRY" -eq 1 ] && ENG_ARGS+=(--dry-run)

OUT_JSON="$(python3 "$ENGINE" "${ENG_ARGS[@]}" 2>"$RUN_DIR/logs/evolve-engine.err")"
rc=$?
if [ "$rc" -eq 3 ]; then
    wpa_err "自检拒绝：未写入任何文件"
    sed 's/^/      /' "$RUN_DIR/logs/evolve-engine.err" 2>/dev/null
    exit 3
elif [ "$rc" -ne 0 ]; then
    wpa_err "evolve-engine 失败（退出码 $rc）"
    sed 's/^/      /' "$RUN_DIR/logs/evolve-engine.err" 2>/dev/null
    exit "$rc"
fi
printf '%s\n' "$OUT_JSON" | python3 -m json.tool 2>/dev/null | sed 's/^/    /' || printf '%s\n' "$OUT_JSON"

if [ "$DRY" -eq 1 ]; then
    if [ -s "$RUN_DIR/logs/evolve-engine.err" ]; then
        printf '\n  diff（dry-run）:\n'
        sed 's/^/    /' "$RUN_DIR/logs/evolve-engine.err"
    fi
    wpa_next \
        "确认 diff 后重跑（去掉 --dry-run）：scripts/evolve.sh --run-dir \"$RUN_DIR\" --app \"$APP\" --slug \"$SLUG\" --status \"$STATUS\"" \
        "references/evolution.md §每次真实安装后的固定动作" \
        "-" \
        "dry-run 里看到密钥/绝对路径还继续"
    exit 0
fi

# ---------------------------------------------------------------- 索引
INDEX_RC=0
if [ -x "$REPO/scripts/case-index.py" ] || [ -f "$REPO/scripts/case-index.py" ]; then
    python3 "$REPO/scripts/case-index.py" --write >"$RUN_DIR/logs/evolve-index.log" 2>&1
    INDEX_RC=$?
    if [ "$INDEX_RC" -eq 0 ]; then
        wpa_ok "cases 索引已更新"
    else
        wpa_warn "cases 索引更新失败（见 logs/evolve-index.log）"
    fi
fi

# ---------------------------------------------------------------- 门禁
VAL_RC="skipped"; EVA_RC="skipped"
if [ "$SKIP_GATES" -eq 1 ]; then
    wpa_warn "已按 --skip-gates 跳过门禁（不推荐：2.6 要求每次沉淀都过门）"
else
    wpa_note "跑门禁: validate.sh"
    ( cd "$REPO" && ./validate.sh ) >"$RUN_DIR/logs/evolve-validate.log" 2>&1
    VAL_RC=$?
    [ "$VAL_RC" -eq 0 ] && wpa_ok "validate.sh 通过" || wpa_err "validate.sh 失败（见 logs/evolve-validate.log）"

    wpa_note "跑门禁: evals/run-evals.sh"
    ( cd "$REPO" && ./evals/run-evals.sh --quiet ) >"$RUN_DIR/logs/evolve-evals.log" 2>&1
    EVA_RC=$?
    [ "$EVA_RC" -eq 0 ] && wpa_ok "run-evals.sh 通过" || wpa_err "run-evals.sh 失败（见 logs/evolve-evals.log）"
fi

# ---------------------------------------------------------------- evolve.json
python3 - "$RUN_DIR/evolve.json" "$APP" "$SLUG" "$STATUS" "$VAL_RC" "$EVA_RC" \
        "$INDEX_RC" "$(wpa_iso)" "$OUT_JSON" <<'PY' 2>/dev/null || true
import json, os, sys
(path, app, slug, status, val, eva, idx, ts, summary_json) = sys.argv[1:10]
try:
    summary = json.loads(summary_json)
except Exception:
    summary = {}
def rc(v):
    try:
        return int(v)
    except Exception:
        return None
data = {
    "schema": 1,
    "app": app, "slug": slug, "status": status,
    "at": ts,
    "case": summary.get("case"),
    "eval_added": bool(summary.get("eval_added")),
    "trigger_added": bool(summary.get("trigger_added")),
    "version": summary.get("version"),
    "gates": {
        "validate": rc(val),
        "evals": rc(eva),
        "index": rc(idx),
    },
}
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, path)
PY

# ---------------------------------------------------------------- review 摘要
printf '\n  git status --short:\n'
git -C "$REPO" status --short 2>/dev/null | sed 's/^/    /' || true
printf '\n  git diff --stat:\n'
git -C "$REPO" diff --stat 2>/dev/null | sed 's/^/    /' || true
wpa_note "evolve.json: $RUN_DIR/evolve.json"

if [ "$SKIP_GATES" -eq 0 ] && { [ "$VAL_RC" -ne 0 ] || [ "$EVA_RC" -ne 0 ]; }; then
    wpa_err "门禁未通过：现场已保留，先修红灯再合并"
    wpa_next \
        "看 $RUN_DIR/logs/evolve-validate.log 与 evolve-evals.log" \
        "references/evolution.md §门禁与安全" \
        "修完后重跑 scripts/evolve.sh（幂等，不会重复追加 eval）" \
        "带着红灯提交 / 自动 git commit"
    exit 1
fi

wpa_ok "沉淀完成（待人工 review）"
wpa_next \
    "人工复核 case 的「症状/根因/边界」段落，再决定是否 git commit" \
    "references/evolution.md §每次真实安装后的固定动作" \
    "-" \
    "自动 git commit / push（需用户明确授权）"
exit 0
