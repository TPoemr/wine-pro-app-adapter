#!/usr/bin/env bash
# validate.sh —— 校验本仓库是否符合 Agent Skills 规范与本项目质量门
#
# 用法：
#   ./validate.sh            # 全部检查
#   ./validate.sh --quick    # 跳过官方 skills-ref（未安装时自动跳过）
#
# 检查项：
#   1. 目录结构与必需文件
#   2. frontmatter 字段合规（name/description 长度、目录名一致、规范外字段）
#   3. SKILL.md 规模（< 500 行、body < 4500 tokens）
#   4. 引用完整性（SKILL.md 引用的文件都存在、引用深度只有一层）
#   5. 脚本语法（bash -n）与可执行位
#   6. 官方 skills-ref 校验器（若已安装）
#   7. 评测集结构（evals）
#   8. 启动器命令注入回归
#   9. shellcheck
#   10. install.sh 的 Qoder / agentsmd 目标回归
#   11. cases 索引一致性
#
# 退出码：0 全部通过；1 有失败项

set -uo pipefail

SKILL_NAME="wine-pro-app-adapter"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
QUICK=0
[[ "${1:-}" == "--quick" ]] && QUICK=1

PASS=0
FAIL=0
ok()   { printf '  ✅ %s\n' "$*"; PASS=$((PASS+1)); }
bad()  { printf '  ❌ %s\n' "$*" >&2; FAIL=$((FAIL+1)); }
warn() { printf '  ⚠️  %s\n' "$*" >&2; }
head_() { printf '\n== %s ==\n' "$*"; }

# ---------------------------------------------------------------- 1. 结构
head_ "1. 目录结构"
# 两种模式：
#   仓库模式（有 install.sh）——要求 README/AGENTS/LICENSE 等仓库级文件
#   安装模式（只有 skill 内容）——这些不是 Agent Skills 规范要求，降级为提示
REPO_MODE=0
[ -f "$ROOT/install.sh" ] && REPO_MODE=1

for f in SKILL.md validate.sh; do
    [[ -f "$ROOT/$f" ]] && ok "$f 存在" || bad "$f 缺失"
done
if [ "$REPO_MODE" -eq 1 ]; then
    for f in README.md AGENTS.md LICENSE install.sh; do
        [[ -f "$ROOT/$f" ]] && ok "$f 存在" || bad "$f 缺失"
    done
else
    warn "安装模式（无 install.sh）：跳过 README/AGENTS/LICENSE 检查（非 skill 必需）"
fi
for d in references scripts evals; do
    [[ -d "$ROOT/$d" ]] && ok "$d/ 存在" || bad "$d/ 缺失"
done

# ---------------------------------------------------------------- 2-4. Python 检查
head_ "2-4. frontmatter / 规模 / 引用完整性"
if command -v python3 >/dev/null 2>&1; then
    python3 - "$ROOT" "$SKILL_NAME" "$REPO_MODE" <<'PY'
import re, sys, os, glob

root, skill_name, repo_mode = sys.argv[1], sys.argv[2], sys.argv[3]
p = os.path.join(root, 'SKILL.md')
t = open(p, encoding='utf-8').read()

fails, warns, oks = [], [], []

# --- frontmatter
m = re.match(r'^---\n(.*?)\n---\n(.*)$', t, re.S)
if not m:
    print('  ❌ SKILL.md 缺少 YAML frontmatter')
    sys.exit(1)
fm, body = m.group(1), m.group(2)

ALLOWED = {'name', 'description', 'license', 'compatibility', 'metadata', 'allowed-tools'}
fields = set(re.findall(r'^([a-z][a-z0-9_-]*):', fm, re.M))
extra = fields - ALLOWED
if extra:
    # agent_created 是 WorkBuddy 的必需字段，由 install.sh 注入。
    # 仓库版必须纯净；安装版带它是预期状态 —— 按模式区分。
    wb_only = extra == {'agent_created'} and repo_mode != '1'
    if wb_only:
        warns.append('frontmatter 含 WorkBuddy 注入的 agent_created（安装模式属预期，官方校验器会拒绝）')
    else:
        fails.append(f'frontmatter 含规范外字段: {sorted(extra)}（官方 skills-ref 会拒绝）')
else:
    oks.append('frontmatter 字段全部合规')

for req in ('name', 'description'):
    if req not in fields:
        fails.append(f'缺少必需字段 {req}')

def field(key):
    mm = re.search(rf'^{key}:\s*(.+?)(?=\n[a-z][a-z0-9_-]*:|\Z)', fm, re.S | re.M)
    return mm.group(1).strip() if mm else ''

name = field('name')
desc = field('description')
compat = field('compatibility')

if name == skill_name == os.path.basename(root):
    oks.append(f'name 与目录名一致 ({name})')
else:
    fails.append(f"name '{name}' 与目录名 '{os.path.basename(root)}' 不一致")

if not re.fullmatch(r'[a-z0-9]+(-[a-z0-9]+)*', name or 'x'):
    fails.append(f"name '{name}' 不符合命名约束（小写字母数字连字符，不以连字符开头/结尾，无连续连字符）")
elif len(name) > 64:
    fails.append(f'name 超长 ({len(name)} > 64)')
else:
    oks.append('name 命名合规')

if 1 <= len(desc) <= 1024:
    oks.append(f'description 长度合规 ({len(desc)}/1024)')
else:
    fails.append(f'description 长度 {len(desc)} 超出 1-1024')

if compat and len(compat) > 500:
    fails.append(f'compatibility 长度 {len(compat)} 超出 500')
elif compat:
    oks.append(f'compatibility 长度合规 ({len(compat)}/500)')

# --- 规模
lines = len(t.splitlines())
if lines < 500:
    oks.append(f'SKILL.md {lines} 行 (< 500)')
else:
    # ★ P2 修复：规模是硬约束，超限应 fail 而非 warn
    fails.append(f'SKILL.md {lines} 行 >= 500，把细节移入 references/')

cjk = len(re.findall(r'[\u4e00-\u9fff]', body))
ascii_alnum = len(re.findall(r'[a-zA-Z0-9]', body))
ws = len(re.findall(r'\s', body))
punct = len(body) - cjk - ascii_alnum - ws
est = int(cjk * 1.2 + ascii_alnum * 0.28 + punct * 0.5)
if est < 4500:
    oks.append(f'body 约 {est} tokens (< 4500，保留余量)')
    if est >= 4000:
        warns.append(f'body 约 {est} tokens，已接近 4500 上限；新增内容优先下沉到 references/')
else:
    # 内部阈值比官方 5000 更严，强制保留余量
    fails.append(f'body 约 {est} tokens >= 4500，把细节移入 references/')

# --- 引用完整性
refs = set(re.findall(r'`((?:references|scripts|assets)/[^`]+)`', body))
missing = [r for r in refs if not os.path.exists(os.path.join(root, r)) and '*' not in r]
if missing:
    fails.append(f'SKILL.md 引用了不存在的文件: {missing}')
else:
    oks.append(f'SKILL.md 引用的 {len(refs)} 个路径全部存在')

# 引用深度：references/ 之间不应互相引用（规范建议保持一层）
deep = []
for f in sorted(glob.glob(os.path.join(root, 'references', '*.md'))):
    inner = set(re.findall(r'`(references/[^`]+)`', open(f, encoding='utf-8').read()))
    inner = {x for x in inner if '*' not in x}
    if inner:
        deep.append(f'{os.path.basename(f)} -> {sorted(inner)}')
if deep:
    warns.append('references 之间存在互相引用（规范建议保持一层深度）: ' + '; '.join(deep))
else:
    oks.append('references 之间无深层引用链')

for o in oks:   print(f'  ✅ {o}')
for w in warns: print(f'  ⚠️  {w}', file=sys.stderr)
for f in fails: print(f'  ❌ {f}', file=sys.stderr)

sys.exit(1 if fails else 0)
PY
    if [ $? -eq 0 ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); fi
else
    warn "无 python3，跳过 frontmatter / 规模 / 引用检查"
fi

# ---------------------------------------------------------------- 5. 脚本
head_ "5. 脚本语法与权限"
shopt -s nullglob
for f in "$ROOT"/scripts/*.sh "$ROOT"/*.sh "$ROOT"/evals/*.sh; do
    [[ -f "$f" ]] || continue
    base="$(basename "$f")"
    if bash -n "$f" 2>/dev/null; then
        ok "$base 语法正确"
    else
        bad "$base 语法错误"
        bash -n "$f" 2>&1 | head -3 | sed 's/^/      /' >&2
    fi
    # ★ P2 修复：脚本缺可执行位会导致安装后无法直接运行，是硬约束
    [[ -x "$f" ]] || bad "$base 没有可执行位"
    # 硬性规则：不允许 set -e（本项目踩过静默退出的坑）
    # ★ P2 修复：同时拦截 set -o errexit / set --errexit 等等效写法 ★
    if grep -qE '^[[:space:]]*set -[a-z]*e([[:space:]]|$)' "$f" \
       || grep -qE '^[[:space:]]*set -o[[:space:]]+errexit' "$f" \
       || grep -qE '^[[:space:]]*set --errexit' "$f"; then
        bad "$base 使用了 set -e/errexit（本项目要求 set -uo pipefail，见 SKILL.md 原则）"
    fi
done
shopt -u nullglob

# Python 脚本语法检查
for f in "$ROOT"/evals/*.py; do
    [[ -f "$f" ]] || continue
    base="$(basename "$f")"
    if python3 -m py_compile "$f" 2>/dev/null; then
        ok "$base 语法正确"
    else
        bad "$base 语法错误"
        python3 -m py_compile "$f" 2>&1 | head -3 | sed 's/^/      /' >&2
    fi
done
rm -rf "$ROOT"/evals/__pycache__ 2>/dev/null || true

# ---------------------------------------------------------------- 6. 官方校验器
head_ "6. 官方 skills-ref 校验器"
if [ "$QUICK" -eq 1 ]; then
    warn "已跳过（--quick）"
elif python3 -c "import skills_ref" 2>/dev/null; then
    out=$(python3 -c "
from skills_ref.cli import main
import sys
sys.argv=['skills-ref','validate','$ROOT']
try: main()
except SystemExit as e: sys.exit(e.code or 0)
" 2>&1)
    rc=$?
    if [ $rc -eq 0 ]; then
        ok "skills-ref validate 通过"
    elif [ "$REPO_MODE" -eq 0 ]; then
        # 安装模式带 agent_created，官方校验器必然拒绝 —— 属预期
        warn "skills-ref 校验未通过（安装模式含 agent_created，属预期）"
    else
        bad "skills-ref validate 失败:"
        printf '%s\n' "$out" | sed 's/^/      /' >&2
    fi
else
    warn "未安装 skills-ref（pip install skills-ref），跳过官方校验"
fi

# ---------------------------------------------------------------- 7. 评测集
head_ "7. 评测集（evals/）"
if [ -x "$ROOT/evals/run-evals.sh" ]; then
    if "$ROOT/evals/run-evals.sh" --quiet >/dev/null 2>&1; then
        ok "evals 结构与一致性校验通过"
    else
        bad "evals 校验失败（跑 ./evals/run-evals.sh 看详情）"
    fi
else
    warn "未找到 evals/run-evals.sh"
fi

# ---------------------------------------------------------------- 8. 脚本安全回归
head_ "8. 脚本安全回归（P0 命令注入）"
LAUNCHER="$ROOT/scripts/new-app-launcher.sh"
if [ -f "$LAUNCHER" ]; then
    TMPD=$(mktemp -d 2>/dev/null) || TMPD=""
    if [ -n "$TMPD" ]; then
        # 用注入 payload 生成一个启动器，再执行其 --check 观察 payload 是否被触发
        payload="pwned-$$"
        marker="/tmp/wb-validate-inject-$payload"
        rm -f "$marker" 2>/dev/null || true
        bash "$LAUNCHER" \
            --name validateinject \
            --prefix "\$(touch $marker)" \
            --exe 'app.exe' --vdesk 1792x1120 \
            --out "$TMPD/inject-test" >/dev/null 2>&1
        if [ -f "$TMPD/inject-test" ] && bash -n "$TMPD/inject-test" 2>/dev/null; then
            bash "$TMPD/inject-test" --check >/dev/null 2>&1 || true
            if [ -e "$marker" ]; then
                bad "new-app-launcher.sh 命令注入回归：payload 被执行（%q 转义失效）"
            else
                ok "启动器注入防护生效（payload 未执行）"
            fi
        else
            warn "注入回归无法执行（生成物缺失或语法错误），跳过"
        fi
        rm -f "$marker" 2>/dev/null || true
        rm -rf "$TMPD" 2>/dev/null || true
    else
        warn "无法创建临时目录，跳过注入回归"
    fi
else
    warn "未找到 new-app-launcher.sh，跳过注入回归"
fi

# ---------------------------------------------------------------- 9. shellcheck
head_ "9. shellcheck"
if command -v shellcheck >/dev/null 2>&1; then
    SC_OUT=$(mktemp 2>/dev/null) || SC_OUT=""
    if [ -n "$SC_OUT" ]; then
        if shellcheck -S warning "$ROOT"/scripts/*.sh "$ROOT"/*.sh "$ROOT"/evals/*.sh >"$SC_OUT" 2>&1; then
            ok "shellcheck 无 warning"
        else
            bad "shellcheck 有 warning/error（详见下方）"
            sed 's/^/      /' "$SC_OUT" >&2
        fi
        rm -f "$SC_OUT" 2>/dev/null || true
    else
        warn "无法创建临时文件，跳过 shellcheck"
    fi
else
    warn "未安装 shellcheck，跳过（CI 会安装）"
fi

# ---------------------------------------------------------------- 10. install targets
head_ "10. install.sh 目标回归"
if "$ROOT/install.sh" --list 2>/dev/null | grep -q 'qoder'; then
    ok "install.sh --list 包含 qoder"
else
    bad "install.sh --list 缺少 qoder"
fi
AG_TMP=$(mktemp -d 2>/dev/null) || AG_TMP=""
if [ -n "$AG_TMP" ]; then
    if "$ROOT/install.sh" --agent agentsmd "$AG_TMP" >/dev/null 2>&1 && [ -f "$AG_TMP/AGENTS.md" ]; then
        ok "install.sh --agent agentsmd <dir> 写到目标目录"
    else
        bad "install.sh --agent agentsmd <dir> 未写到目标目录"
    fi
    rm -rf "$AG_TMP" 2>/dev/null || true
else
    warn "无法创建临时目录，跳过 agentsmd 目标回归"
fi

# ---------------------------------------------------------------- 11. cases index
head_ "11. cases 索引"
if [ -x "$ROOT/scripts/case-index.py" ] || [ -f "$ROOT/scripts/case-index.py" ]; then
    if python3 "$ROOT/scripts/case-index.py" --check >/dev/null 2>&1; then
        ok "cases 索引与 case 文件一致"
    else
        bad "cases 索引不一致；运行 python3 scripts/case-index.py --write"
    fi
else
    warn "未找到 scripts/case-index.py，跳过案例索引检查"
fi

# ---------------------------------------------------------------- 汇总
printf '\n== 汇总 ==\n'
printf '  通过 %d 项，失败 %d 项\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && { printf '  ✅ 全部通过\n'; exit 0; } || { printf '  ❌ 存在失败项\n'; exit 1; }
