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

# Python 脚本语法检查（evals + scripts + scripts/lib）
shopt -s nullglob
for f in "$ROOT"/evals/*.py "$ROOT"/scripts/*.py "$ROOT"/scripts/lib/*.py; do
    [[ -f "$f" ]] || continue
    base="${f#"$ROOT"/}"
    if python3 -m py_compile "$f" 2>/dev/null; then
        ok "$base 语法正确"
    else
        bad "$base 语法错误"
        python3 -m py_compile "$f" 2>&1 | head -3 | sed 's/^/      /' >&2
    fi
done
shopt -u nullglob
rm -rf "$ROOT"/evals/__pycache__ "$ROOT"/scripts/__pycache__ "$ROOT"/scripts/lib/__pycache__ 2>/dev/null || true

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

# ---------------------------------------------------------------- 7b. 2.6 数据与引用
head_ "7b. 2.6 数据文件 / case 字段 / 脚本引用"
if command -v python3 >/dev/null 2>&1; then
    if python3 - "$ROOT" <<'PY'
import json, os, re, sys, glob
root = sys.argv[1]
fails = []
oks = []

def load(p):
    with open(p, encoding="utf-8") as fh:
        return json.load(fh)

pr = os.path.join(root, "scripts", "data", "plan-rules.json")
if os.path.isfile(pr):
    d = load(pr)
    ids = set()
    kinds = {"script", "winetricks", "dll_override", "win_version", "vdesk", "manual", "blocker"}
    for r in d.get("rules", []):
        rid = r.get("id", "")
        if not rid:
            fails.append("plan-rules: 有规则缺少 id")
        if rid in ids:
            fails.append(f"plan-rules: id 重复 {rid}")
        ids.add(rid)
        kind = (r.get("action") or {}).get("kind")
        if kind not in kinds:
            fails.append(f"plan-rules: {rid} 的 action.kind 非法: {kind}")
        cmd = (r.get("action") or {}).get("cmd", "")
        m = re.match(r"^(?:bash )?(scripts/[A-Za-z0-9._/-]+)", cmd or "")
        if cmd and m and not os.path.exists(os.path.join(root, m.group(1))):
            fails.append(f"plan-rules: {rid} 引用了不存在的脚本 {m.group(1)}")
    oks.append(f"plan-rules.json（{len(ids)} 条规则）")
else:
    fails.append("缺 scripts/data/plan-rules.json")

pp = os.path.join(root, "scripts", "data", "patches.json")
if os.path.isfile(pp):
    d = load(pp)
    ids = set()
    for p in d.get("patches", []):
        pid = p.get("id", "")
        if not pid:
            fails.append("patches: 有补丁缺少 id")
        if pid in ids:
            fails.append(f"patches: id 重复 {pid}")
        ids.add(pid)
        if p.get("tier") not in ("L0", "L1", "L2"):
            fails.append(f"patches: {pid} 的 tier 非法: {p.get('tier')}")
        if p.get("status") not in (None, "active", "retired"):
            fails.append(f"patches: {pid} 的 status 非法: {p.get('status')}")
        spec = p.get("applies_to")
        if spec is not None:
            if not isinstance(spec, dict):
                fails.append(f"patches: {pid} 的 applies_to 必须是对象")
            else:
                for k in spec:
                    if k not in ("runtime_min", "runtime_max"):
                        fails.append(f"patches: {pid} 的 applies_to 未知键 {k}")
                for k in ("runtime_min", "runtime_max"):
                    if k in spec and not re.match(r"^\d+(\.\d+)*(-\d+)?$", str(spec[k])):
                        fails.append(f"patches: {pid} 的 applies_to.{k} 版本格式非法: {spec[k]}")
        if not isinstance(p.get("actions"), list) or not p.get("actions"):
            fails.append(f"patches: {pid} 缺少 actions")
    oks.append(f"patches.json（{len(ids)} 个补丁）")
else:
    fails.append("缺 scripts/data/patches.json")

es = os.path.join(root, "scripts", "data", "error-signatures.json")
if os.path.isfile(es):
    load(es)
    oks.append("error-signatures.json")
else:
    fails.append("缺 scripts/data/error-signatures.json")

up = os.path.join(root, "scripts", "data", "upstreams.json")
if os.path.isfile(up):
    up_data = load(up)
    if up_data.get("schema") != 1:
        fails.append(f"upstreams.json: schema 必须是 1（实际 {up_data.get('schema')}）")
    srcs = up_data.get("sources") or {}
    for name, s in srcs.items():
        if "/" not in (s.get("repo") or ""):
            fails.append(f"upstreams.json: {name} 的 repo 不是 owner/repo")
        if s.get("observed_kind") not in ("release", "tag"):
            fails.append(f"upstreams.json: {name} 的 observed_kind 非法")
        if not (s.get("observed") or s.get("tested_baseline")):
            fails.append(f"upstreams.json: {name} 缺 observed/tested_baseline")
    for name, items in (up_data.get("impacts") or {}).items():
        if name not in srcs:
            fails.append(f"upstreams.json: impacts 引用了未定义的上游 {name}")
        for item in items or []:
            doc = item.get("doc", "")
            if doc and not os.path.exists(os.path.join(root, doc)):
                fails.append(f"upstreams.json: {name} 引用了不存在的文档 {doc}")
    oks.append(f"upstreams.json（{len(srcs)} 个上游）")
else:
    fails.append("缺 scripts/data/upstreams.json")

ref_re = re.compile(r"scripts/[A-Za-z0-9_-]+\.(?:sh|py)")
files = [os.path.join(root, "SKILL.md")]
files += glob.glob(os.path.join(root, "references", "*.md"))
files += glob.glob(os.path.join(root, "scripts", "*.sh"))
missing = set()
for f in files:
    if not os.path.isfile(f):
        continue
    txt = open(f, encoding="utf-8", errors="replace").read()
    for ref in ref_re.findall(txt):
        if not os.path.exists(os.path.join(root, ref)):
            missing.add(f"{os.path.relpath(f, root)} -> {ref}")
if missing:
    for m in sorted(missing):
        fails.append(f"引用了不存在的脚本: {m}")
else:
    oks.append("文档/脚本里引用的 scripts/* 全部存在")

# --- patches: action/verify/conflict 类型与数据形状
patch_ids = {p.get("id") for p in d.get("patches", [])} if os.path.isfile(pp) else set()
if os.path.isfile(pp):
    d = load(pp)
    act_kinds = {"env_file", "touch_file", "reg", "script", "file_copy", "file_delete",
                 "rewrite_paths", "launcher_hint", "shim", "restore_backups", "manual"}
    ver_kinds = {"env_has", "reg_has", "file_exists", "cmd_exit0", "hint_has", "no_stale_path"}
    conf_kinds = {"file_exists", "custom_wine", "neutron_prefix", "reg_value_exists"}
    for p in d.get("patches", []):
        pid = p.get("id")
        for a in p.get("actions", []) + p.get("undo", []):
            if a.get("kind") not in act_kinds:
                fails.append(f"patches: {pid} 的 action.kind 非法 {a.get('kind')}")
            if a.get("kind") == "reg":
                if "key" not in a:
                    fails.append(f"patches: {pid} 的 reg action 缺 key")
                for k in ("values", "values_dword"):
                    if k in a and not isinstance(a[k], dict):
                        fails.append(f"patches: {pid} 的 {k} 必须是对象")
        for pat in (p.get("trigger") or {}).get("log_regex", []):
            try:
                re.compile(pat)
            except re.error as exc:
                fails.append(f"patches: {pid} 的 trigger.log_regex 非法（{exc}）")
        for v in p.get("verify", []):
            if v.get("kind") not in ver_kinds:
                fails.append(f"patches: {pid} 的 verify.kind 非法 {v.get('kind')}")
        for c in p.get("conflicts", []):
            if c.get("kind") not in conf_kinds:
                fails.append(f"patches: {pid} 的 conflict.kind 非法 {c.get('kind')}")
                break
    oks.append(f"patches 动作/验证/冲突类型（{len(patch_ids)} 个补丁）")

# --- error-signatures: patch 交叉引用与 match 形状
esig = os.path.join(root, "scripts", "data", "error-signatures.json")
if os.path.isfile(esig):
    d = load(esig)
    ids = set()
    for sig in d.get("signatures", []):
        sid = sig.get("id", "")
        if not sid or sid in ids:
            fails.append(f"error-signatures: id 缺失或重复 {sid}")
        ids.add(sid)
        if not isinstance(sig.get("layer"), int):
            fails.append(f"error-signatures: {sid} 缺 layer")
        if not sig.get("match"):
            fails.append(f"error-signatures: {sid} 缺 match")
        if not isinstance(sig.get("ask"), bool):
            fails.append(f"error-signatures: {sid} 的 ask 必须是布尔值")
        for pat in (sig.get("match") or {}).get("log_regex", []):
            try:
                re.compile(pat)
            except re.error as exc:
                fails.append(f"error-signatures: {sid} 的 log_regex 非法（{exc}）")
        for pid in sig.get("patches", []):
            if pid not in patch_ids:
                fails.append(f"error-signatures: {sid} 引用了不存在的补丁 {pid}")
    oks.append(f"error-signatures（{len(ids)} 条，补丁交叉引用有效）")

sys.path.insert(0, os.path.join(root, "scripts", "lib"))
from wpa import parse_frontmatter
statuses = {"working", "partial", "broken", "blocked", "untested"}
for f in glob.glob(os.path.join(root, "references", "cases", "*.md")):
    if os.path.basename(f) in ("README.md", "_template.md"):
        continue
    fm = parse_frontmatter(open(f, encoding="utf-8").read())
    if fm.get("status") not in statuses:
        fails.append(f"{os.path.basename(f)}: status 非法 {fm.get('status')}")
    for k in ("signals", "gotchas"):
        if k in fm and not isinstance(fm[k], list):
            fails.append(f"{os.path.basename(f)}: {k} 必须是列表")
    if not fm.get("signals"):
        fails.append(f"{os.path.basename(f)}: 缺 signals（match-case 依赖）")
    if not fm.get("gotchas"):
        fails.append(f"{os.path.basename(f)}: 缺 gotchas（distill-check 依赖）")
if not fails:
    oks.append("case frontmatter（status/signals/gotchas）合规")

for o in oks:
    print(f"  ✅ {o}")
for x in fails:
    print(f"  ❌ {x}", file=sys.stderr)
sys.exit(1 if fails else 0)
PY
    then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); fi
else
    warn "无 python3，跳过 7b"
fi

# ---------------------------------------------------------------- 7c. 支持矩阵
head_ "7c. 支持矩阵（基线必须有 case 证据）"
if [ -f "$ROOT/scripts/support-matrix.py" ]; then
    if SM_OUT="$(python3 "$ROOT/scripts/support-matrix.py" --check 2>&1)"; then
        SM_LINE="$(printf '%s\n' "$SM_OUT" | grep '基线' | sed 's/^ *//; s/^✅ //' | head -1)"
        ok "${SM_LINE:-support-matrix: 基线有 case 证据}"
    else
        bad "support-matrix: tested_baseline 缺少可用 case 证据（working|partial + 版本匹配 + 未过期）"
        printf '%s\n' "$SM_OUT" | sed 's/^/      /' >&2
    fi
else
    warn "未找到 scripts/support-matrix.py，跳过"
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
if [ "$REPO_MODE" -eq 1 ]; then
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
else
    warn "安装模式（无 install.sh）：跳过 install.sh 目标回归"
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
