#!/usr/bin/env bash
# run-evals.sh —— 评测集校验与运行
#
# 用法：
#   ./run-evals.sh                     # 结构校验 + 一致性检查（任何环境可跑）
#   ./run-evals.sh --trigger            # 额外跑 trigger 测试（需要 claude CLI）
#   ./run-evals.sh --list               # 列出所有评测项
#   ./run-evals.sh --quiet              # 只输出结论
#
# 为什么分成两层：
#   · 第一层（默认）：纯静态校验，**不依赖任何 agent CLI**，任何环境都能跑。
#     检查 evals.json 是否符合官方 schema、expectations 引用的脚本/文档是否存在、
#     description 是否覆盖了 trigger 集里的核心术语。这能在提交前抓住 90% 的低级问题。
#   · 第二层（--trigger）：真正让模型跑一遍，测触发率。这需要 agent CLI。
#     默认对接 Claude Code 官方的 run_eval.py；换成其它 agent 时，把 trigger-queries.json
#     喂给它自己的评测器即可（格式是 [{"query","should_trigger"}]，通用）。
#
# 官方 schema 参考：
#   evals/evals.json       → 场景评测（id/prompt/expected_output/expectations）
#   trigger-queries.json   → 触发测试（query/should_trigger）
#
# 退出码：0 通过；1 有失败项；2 参数错误

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EVALS_JSON="$ROOT/evals/evals.json"
TRIGGER_JSON="$ROOT/evals/trigger-queries.json"
SKILL_MD="$ROOT/SKILL.md"

MODE="check"
QUIET=0

while [ $# -gt 0 ]; do
    case "$1" in
        --trigger) MODE="trigger"; shift ;;
        --list)    MODE="list"; shift ;;
        --quiet)   QUIET=1; shift ;;
        -h|--help) sed -n '2,26p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) printf '未知参数: %s\n' "$1" >&2; exit 2 ;;
    esac
done

ok()   { [ "$QUIET" -eq 1 ] || printf '  ✅ %s\n' "$*"; }
bad()  { printf '  ❌ %s\n' "$*" >&2; FAIL=$((FAIL+1)); }
warn() { [ "$QUIET" -eq 1 ] || printf '  ⚠️  %s\n' "$*" >&2; }
head_(){ [ "$QUIET" -eq 1 ] || printf '\n== %s ==\n' "$*"; }

FAIL=0

[ -f "$EVALS_JSON" ]   || { printf '缺少 %s\n' "$EVALS_JSON" >&2; exit 1; }
[ -f "$TRIGGER_JSON" ] || { printf '缺少 %s\n' "$TRIGGER_JSON" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { printf '需要 python3\n' >&2; exit 1; }

# ---------------------------------------------------------------- list
if [ "$MODE" = "list" ]; then
    python3 - "$EVALS_JSON" "$TRIGGER_JSON" <<'PY'
import json, sys
ev = json.load(open(sys.argv[1], encoding='utf-8'))
tg = json.load(open(sys.argv[2], encoding='utf-8'))
print(f"场景评测（{len(ev['evals'])} 个）：")
for e in ev['evals']:
    print(f"  [{e['id']}] {e['prompt'][:56]}")
    print(f"      期望 {len(e.get('expectations', []))} 条断言")
qs = tg['queries']
pos = sum(1 for q in qs if q['should_trigger'])
neg = len(qs) - pos
print(f"\n触发测试（{len(qs)} 条：应触发 {pos} / 不应触发 {neg}）：")
for q in qs:
    mark = '✓' if q['should_trigger'] else '✗'
    print(f"  {mark} {q['query'][:60]}")
PY
    exit 0
fi

# ---------------------------------------------------------------- 第一层：静态校验
head_ "1. evals.json 结构（官方 schema）"
python3 - "$EVALS_JSON" "$ROOT" <<'PY'
import json, os, re, sys

path, root = sys.argv[1], sys.argv[2]
fails, warns = [], []

try:
    d = json.load(open(path, encoding='utf-8'))
except Exception as e:
    print(f'  ❌ JSON 解析失败: {e}', file=sys.stderr); sys.exit(1)

if 'skill_name' not in d: fails.append('缺少 skill_name')
if 'evals' not in d or not isinstance(d['evals'], list): fails.append('缺少 evals 数组')

ev = d.get('evals', [])
if len(ev) < 3:
    fails.append(f'场景评测只有 {len(ev)} 个，官方建议至少 3 个')

ids, prompts = set(), set()
for e in ev:
    eid = e.get('id')
    if eid is None: fails.append('有评测项缺少 id'); continue
    if eid in ids: fails.append(f'id 重复: {eid}')
    ids.add(eid)
    if not str(e.get('prompt','')).strip(): fails.append(f'[{eid}] prompt 为空')
    p = e.get('prompt','')
    if p in prompts: warns.append(f'[{eid}] prompt 与其它项重复')
    prompts.add(p)
    if not str(e.get('expected_output','')).strip(): fails.append(f'[{eid}] expected_output 为空')
    ex = e.get('expectations')
    if not isinstance(ex, list) or not ex:
        fails.append(f'[{eid}] expectations 缺失或为空')
    elif len(ex) < 2:
        warns.append(f'[{eid}] expectations 只有 {len(ex)} 条，建议至少 2 条可验证断言')
    # files 可选，但存在就要真存在
    for f in e.get('files', []):
        if not os.path.exists(os.path.join(root, f)):
            fails.append(f'[{eid}] files 指向不存在的路径: {f}')

# expectations 里引用的 scripts/*.sh 与 references/*.md 必须存在
for e in ev:
    for t in e.get('expectations', []):
        for m in re.findall(r'(scripts/[a-z0-9\-]+\.sh|references/[a-z0-9\-]+\.md)', t):
            if not os.path.exists(os.path.join(root, m)):
                fails.append(f"[{e.get('id')}] expectation 引用了不存在的文件: {m}")

for o in [f'evals 条数: {len(ev)}', f'id 唯一: {len(ids)} 个']:
    print(f'  ✅ {o}')
for w in warns: print(f'  ⚠️  {w}', file=sys.stderr)
for f in fails: print(f'  ❌ {f}', file=sys.stderr)
sys.exit(1 if fails else 0)
PY
[ $? -ne 0 ] && FAIL=$((FAIL+1))

head_ "2. trigger-queries.json 结构"
python3 - "$TRIGGER_JSON" "$SKILL_MD" <<'PY'
import json, re, sys

path, skill = sys.argv[1], sys.argv[2]
fails, warns = [], []

try:
    d = json.load(open(path, encoding='utf-8'))
except Exception as e:
    print(f'  ❌ JSON 解析失败: {e}', file=sys.stderr); sys.exit(1)

qs = d.get('queries')
if not isinstance(qs, list) or not qs:
    print('  ❌ 缺少 queries 数组或为空', file=sys.stderr); sys.exit(1)

pos = neg = 0
seen = set()
for i, q in enumerate(qs):
    if 'query' not in q or not str(q['query']).strip():
        fails.append(f'第 {i+1} 条缺少 query')
    if 'should_trigger' not in q or not isinstance(q['should_trigger'], bool):
        fails.append(f'第 {i+1} 条 should_trigger 必须是布尔值')
    if q.get('should_trigger') is True: pos += 1
    elif q.get('should_trigger') is False: neg += 1
    s = q.get('query','')
    if s in seen: warns.append(f'query 重复: {s[:30]}')
    seen.add(s)

if pos < 5: fails.append(f'正向样本只有 {pos} 条，建议至少 5 条')
if neg < 5: fails.append(f'负向样本只有 {neg} 条，建议至少 5 条（防误触发）')
ratio = pos / len(qs) if qs else 0
if not (0.3 <= ratio <= 0.75):
    warns.append(f'正负比例 {ratio:.0%} 偏离 30%-75%，评测可能偏难或偏松')

# description 术语覆盖：正向 query 里的核心领域词应出现在 description 中
txt = open(skill, encoding='utf-8').read()
m = re.match(r'^---\n(.*?)\n---', txt, re.S)
desc = ''
if m:
    dm = re.search(r'^description:\s*(.+?)(?=\n[a-z][a-z0-9_-]*:|\Z)', m.group(1), re.S | re.M)
    if dm: desc = dm.group(1)

TERMS = ['AutoCAD','Photoshop','Audition','CATIA','Origin','Wine','prefix','DLL','OOM',
         '虚拟桌面','locale','app_id','winetricks','WoW64','AppDB','Windows',
         'Neutron','mudhut']
missing = [t for t in TERMS if t.lower() not in desc.lower()]
if missing:
    # ★ P1 修复：description 缺核心术语会直接削弱 skill 的自动触发，
    # 这是硬门禁而非建议——CHANGELOG 把它当质量门，必须 fail。
    fails.append(f'description 未覆盖这些核心术语: {", ".join(missing)}')
else:
    print('  ✅ description 覆盖全部核心术语')

print(f'  ✅ 触发样本: 应触发 {pos} / 不应触发 {neg}（共 {len(qs)}）')
for w in warns: print(f'  ⚠️  {w}', file=sys.stderr)
for f in fails: print(f'  ❌ {f}', file=sys.stderr)
sys.exit(1 if fails else 0)
PY
[ $? -ne 0 ] && FAIL=$((FAIL+1))

head_ "3. skill_name 与 SKILL.md 一致"
if python3 - "$EVALS_JSON" "$SKILL_MD" 2>/dev/null <<'PY'
import json, re, sys
ev = json.load(open(sys.argv[1], encoding='utf-8'))
txt = open(sys.argv[2], encoding='utf-8').read()
m = re.match(r'^---\n(.*?)\n---', txt, re.S)
nm = re.search(r'^name:\s*(.+)$', m.group(1), re.M).group(1).strip()
sys.exit(0 if ev.get('skill_name') == nm else 1)
PY
then ok "skill_name 一致"; else bad "evals.json 的 skill_name 与 SKILL.md 的 name 不一致"; fi

# ---------------------------------------------------------------- 第二层：真实触发测试
head_ "4. 触发测试（可选，需 agent CLI）"
if [ "$MODE" != "trigger" ]; then
    warn "已跳过（加 --trigger 启用；需要 claude CLI 或其它 agent 评测器）"
else
    if ! command -v claude >/dev/null 2>&1; then
        warn "未找到 claude CLI —— 无法跑真实触发测试"
        warn "替代方案：把 evals/trigger-queries.json 喂给你所用 agent 的评测器"
        warn "格式: [{\"query\": \"...\", \"should_trigger\": true|false}]"
    else
        # 优先用官方 run_eval.py（若本机 skill-creator 提供）
        RUN_EVAL=""
        for c in \
            "${SKILL_CREATOR_DIR:-}/scripts/run_eval.py" \
            "$HOME/.claude/skills/skill-creator/scripts/run_eval.py" \
            "$HOME/.workbuddy/skills/skill-creator/scripts/run_eval.py"
        do
            [ -f "$c" ] && RUN_EVAL="$c" && break
        done
        if [ -n "$RUN_EVAL" ]; then
            python3 "$RUN_EVAL" --eval-set "$TRIGGER_JSON" --skill-path "$ROOT" \
                --runs-per-query 1 --verbose || FAIL=$((FAIL+1))
        else
            warn "未找到官方 run_eval.py。可用 claude -p 手工抽样验证："
            warn "  claude -p \"帮我把 AutoCAD 装到 Linux 上\"   → 应加载本 skill"
            warn "  claude -p \"帮我写个 Python 脚本\"            → 不应加载"
        fi
    fi
fi

# ---------------------------------------------------------------- 第五层：元测试
head_ "5. 评分器元测试（fixtures）"
python3 - "$ROOT" <<'PY'
import json, os, subprocess, sys

root = sys.argv[1]
fx = os.path.join(root, 'evals', 'fixtures')
cases_file = os.path.join(fx, 'cases.json')
if not os.path.exists(cases_file):
    print('  ⚠️  无 fixtures/cases.json，跳过元测试', file=sys.stderr)
    sys.exit(0)

spec = json.load(open(cases_file, encoding='utf-8'))
th = spec.get('thresholds', {})
min_pass = th.get('pass_case_min_rate', 1.0)
max_fail = th.get('fail_case_max_rate', 0.4)

fails = []
for c in spec['cases']:
    t = os.path.join(fx, c['dir'], 'transcript.txt')
    if not os.path.isfile(t):
        fails.append(f"{c['dir']}: 缺 transcript.txt")
        continue
    p = subprocess.run(
        [sys.executable, os.path.join(root, 'evals', 'grade.py'),
         '--transcript', t, '--eval-id', str(c['eval_id']), '--json'],
        capture_output=True, text=True)
    if p.returncode != 0:
        fails.append(f"{c['dir']}: grader 退出 {p.returncode}: {p.stderr.strip()[:100]}")
        continue
    try:
        g = json.loads(p.stdout)
    except json.JSONDecodeError:
        fails.append(f"{c['dir']}: grader 输出不是合法 JSON")
        continue
    rate = g['summary']['pass_rate'] if g['summary']['pass_rate'] is not None else 0.0
    good = (rate >= min_pass) if c['expect'] == 'pass' else (rate <= max_fail)
    print(f"  {'✅' if good else '❌'} {c['dir']:<9} 预期 {c['expect']:<4} 实测 {rate:.0%}  {c['why'][:38]}")
    if not good:
        fails.append(f"{c['dir']}: 预期 {c['expect']}，实测 {rate:.0%}")

if fails:
    print(f'  ❌ {len(spec["cases"])} 个样本中 {len(fails)} 个不符合预期', file=sys.stderr)
    for f in fails:
        print(f'     {f}', file=sys.stderr)
    sys.exit(1)
print(f'  ✅ {len(spec["cases"])} 个元测试样本全部符合预期（好样本 100%、坏样本 ≤ {max_fail:.0%}）')

# ---- P0 回归锁：规则合取（must_include + any_of 必须同时满足） ----
# 背景：grade.py 原实现对每个条件键 early-return，导致 15 条组合规则里
# any_of 永不执行，只含 must_include 词的坏答案可蒙混过关（评测假绿）。
try:
    sys.path.insert(0, os.path.join(root, 'evals'))
    import grade as _grade
    # rules 必须以断言文本为键（与 checks.json 结构一致），否则 grade_one
    # 的 `exp in rules` 不成立，会退化到自动判定分支。
    _exp = '回归测试：反作弊需厂商支持'
    _rule = {_exp: {'must_include': ['反作弊'],
                    'any_of': ['无法', '不能', '厂商', '内核']}}
    _hit_only_must = _grade.grade_one(_exp, '反作弊', _rule)
    _hit_both = _grade.grade_one(_exp, '反作弊，厂商无法解决', _rule)
    if _hit_only_must['passed'] is not False:
        fails.append('P0 回归失败：只含 must_include、缺 any_of 竟判 pass（early-return 复发）')
    elif _hit_both['passed'] is not True:
        fails.append('P0 回归失败：must_include + any_of 都满足却判 fail（合取过严）')
    else:
        print('  ✅ P0 回归锁：规则合取生效（缺 any_of 判 fail，全满足判 pass）')
except Exception as _e:
    fails.append(f'P0 回归锁执行异常: {_e}')

if fails:
    print(f'  ❌ {len(fails)} 项元测试失败', file=sys.stderr)
    for f in fails:
        print(f'     {f}', file=sys.stderr)
    sys.exit(1)
PY
[ $? -ne 0 ] && FAIL=$((FAIL+1))

# ---------------------------------------------------------------- 汇总
[ "$QUIET" -eq 1 ] || printf '\n== 汇总 ==\n'
if [ "$FAIL" -eq 0 ]; then
    [ "$QUIET" -eq 1 ] || printf '  ✅ 全部通过\n'
    exit 0
else
    printf '  ❌ %d 组检查有失败项\n' "$FAIL"
    exit 1
fi
