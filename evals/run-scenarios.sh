#!/usr/bin/env bash
# run-scenarios.sh —— 跑场景评测并打分
#
# 用法：
#   ./run-scenarios.sh                          # 自动探测 agent CLI
#   ./run-scenarios.sh --agent claude           # 指定内置适配器
#   ./run-scenarios.sh --agent "codex exec"     # 自定义命令（prompt 从 stdin 传入）
#   ./run-scenarios.sh --transcripts <dir>      # 跳过运行，只给已有回答打分
#   ./run-scenarios.sh --eval-id 2              # 只跑某一个场景
#   ./run-scenarios.sh --out runs/              # 输出目录（默认 evals/runs/）
#
# 它做什么：
#   1. 读 evals/evals.json 的场景列表
#   2. 对每个场景，把 prompt 交给 agent，回答存成 runs/<id>/transcript.txt
#   3. 调 grade.py 按 expectations 打分，输出 runs/<id>/grading.json
#   4. 汇总通过率
#
# 为什么这样设计：
#   评分不依赖任何特定 agent。只要能把回答落成 transcript.txt，grade.py 就能判。
#   所以 --transcripts 模式可以接任何来源：手工粘贴、其它 agent 的输出、CI 归档。
#
# 依赖：bash、python3、以及一个能非交互执行的 agent CLI（--transcripts 模式除外）
#
# 退出码：0 全部达标；1 有场景未达标；2 参数错误

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EVALS_JSON="$ROOT/evals/evals.json"
OUT="$ROOT/evals/runs"
AGENT=""
TRANSCRIPTS=""
ONLY_ID=""
TIMEOUT=180
THRESHOLD=0.8

usage() { sed -n '2,27p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
    case "$1" in
        --agent)       AGENT="${2:-}"; shift 2 ;;
        --transcripts) TRANSCRIPTS="${2:-}"; shift 2 ;;
        --eval-id)     ONLY_ID="${2:-}"; shift 2 ;;
        --out)         OUT="${2:-}"; shift 2 ;;
        --timeout)     TIMEOUT="${2:-180}"; shift 2 ;;
        --threshold)   THRESHOLD="${2:-0.8}"; shift 2 ;;
        -h|--help)     usage; exit 0 ;;
        *) printf '未知参数: %s\n' "$1" >&2; exit 2 ;;
    esac
done

command -v python3 >/dev/null 2>&1 || { printf '需要 python3\n' >&2; exit 1; }
[ -f "$EVALS_JSON" ] || { printf '缺少 %s\n' "$EVALS_JSON" >&2; exit 1; }

printf '════════════════════════════════════════════\n'
printf ' 场景评测\n'
printf '════════════════════════════════════════════\n'

# ---------------------------------------------------------------- 只打分模式
if [ -n "$TRANSCRIPTS" ]; then
    [ -d "$TRANSCRIPTS" ] || { printf '目录不存在: %s\n' "$TRANSCRIPTS" >&2; exit 1; }
    printf '\n模式：只打分（%s）\n' "$TRANSCRIPTS"
    python3 "$ROOT/evals/grade.py" --run-dir "$TRANSCRIPTS" \
        || { printf '打分失败\n' >&2; exit 1; }
    exit 0
fi

# ---------------------------------------------------------------- 选 agent
if [ -z "$AGENT" ]; then
    for c in claude codex gemini aider; do
        command -v "$c" >/dev/null 2>&1 && AGENT="$c" && break
    done
fi

if [ -z "$AGENT" ]; then
    cat >&2 <<'EOF'

未探测到任何 agent CLI。两种选择：

A. 装一个 CLI 后重跑，例如：
     ./run-scenarios.sh --agent claude
     ./run-scenarios.sh --agent "codex exec"

B. 手工评测（任何 agent 都行）：
     1. 把 evals/evals.json 里每个场景的 prompt 发给你的 agent
     2. 把回答保存成：
          <目录>/<场景id>/transcript.txt
        例如：
          mkdir -p /tmp/my-runs/2 && pbpaste > /tmp/my-runs/2/transcript.txt
     3. ./run-scenarios.sh --transcripts /tmp/my-runs

注意：evals/fixtures/ 里已有 14 份模拟回答，可以先跑
     ./evals/run-evals.sh
来确认评分器工作正常。
EOF
    exit 1
fi

# 统一成"读 stdin、吐 stdout"的调用方式
case "$AGENT" in
    claude)  AGENT_CMD="claude -p" ;;
    codex)   AGENT_CMD="codex exec -" ;;
    gemini)  AGENT_CMD="gemini -p" ;;
    aider)   AGENT_CMD="aider --message" ;;
    *)       AGENT_CMD="$AGENT" ;;   # 自定义命令，prompt 走 stdin
esac

command -v "${AGENT_CMD%% *}" >/dev/null 2>&1 || {
    printf '找不到命令: %s\n' "${AGENT_CMD%% *}" >&2; exit 1
}

printf '\n模式：真实运行（agent = %s）\n' "$AGENT"
printf '输出目录：%s\n' "$OUT"
mkdir -p "$OUT" || exit 1

# ---------------------------------------------------------------- 逐场景运行
SCENARIOS=$(python3 -c "
import json,sys
d=json.load(open('$EVALS_JSON',encoding='utf-8'))
for e in d['evals']:
    if '$ONLY_ID' and str(e['id'])!='$ONLY_ID': continue
    print(f\"{e['id']}\t{e['prompt']}\")
")

if [ -z "$SCENARIOS" ]; then
    printf '没有匹配的场景（--eval-id %s）\n' "$ONLY_ID" >&2; exit 2
fi

FAILED_LIST=""
while IFS=$'\t' read -r sid prompt; do
    [ -z "$sid" ] && continue
    d="$OUT/$sid"
    mkdir -p "$d"
    printf '\n── 场景 %s ──\n' "$sid"
    printf '  prompt: %s\n' "$(printf '%s' "$prompt" | cut -c1-60)…"

    # ★ P2 修复：默认重跑。旧 transcript 会让改完 skill 后的评测拿旧回答得假绿。
    #   要复用旧回答时显式设 KEEP_TRANSCRIPTS=1。
    if [ -s "$d/transcript.txt" ] && [ "${KEEP_TRANSCRIPTS:-0}" = "1" ]; then
        printf '  复用已有 transcript（KEEP_TRANSCRIPTS=1；注意可能是旧回答）\n'
    else
        printf '  运行中（超时 %ss）…\n' "$TIMEOUT"
        if printf '%s' "$prompt" | timeout "$TIMEOUT" $AGENT_CMD > "$d/transcript.txt" 2>"$d/stderr.log"; then
            printf '  完成（%s 行）\n' "$(wc -l < "$d/transcript.txt")"
        else
            rc=$?
            printf '  ⚠️  执行异常（退出码 %s），保留输出与 stderr 供检查\n' "$rc"
        fi
    fi

    if [ ! -s "$d/transcript.txt" ]; then
        printf '  ❌ 没有拿到回答，无法评分\n'
        FAILED_LIST="$FAILED_LIST $sid"
        continue
    fi

    if python3 "$ROOT/evals/grade.py" --transcript "$d/transcript.txt" \
            --eval-id "$sid" --threshold "$THRESHOLD" > "$d/grade.txt" 2>&1; then
        rate=$(grep '通过率' "$d/grade.txt" | sed 's/.*率 //;s/%.*//' || true)
        # ★ P2 修复：拿不到通过率（pass_rate=None，全判不了）必须判失败，不能跳过
        if [ -z "${rate:-}" ]; then
            printf '  ❌ 无通过率（所有断言待人工复核，等同未通过）\n'
            FAILED_LIST="$FAILED_LIST $sid"
        else
            printf '  通过率 %s%%\n' "$rate"
            ok=$(python3 -c "print(1 if $rate/100 >= $THRESHOLD else 0)")
            [ "$ok" = "1" ] || { printf '  ❌ 低于阈值 %s%%\n' "$(python3 -c "print(int($THRESHOLD*100))")"; FAILED_LIST="$FAILED_LIST $sid"; }
        fi
    else
        printf '  ❌ 打分失败\n'
        FAILED_LIST="$FAILED_LIST $sid"
    fi
done <<< "$SCENARIOS"

# ---------------------------------------------------------------- 汇总
printf '\n════════════════════════════════════════════\n'
if [ -z "$FAILED_LIST" ]; then
    printf ' ✅ 全部场景达标（阈值 %s%%）\n' "$(python3 -c "print(int($THRESHOLD*100))")"
    printf '   报告：%s/<id>/grading.json\n' "$OUT"
    exit 0
else
    printf ' ❌ 未达标场景:%s\n' "$FAILED_LIST"
    printf '   详情：%s/<id>/grade.txt\n' "$OUT"
    exit 1
fi
