#!/usr/bin/env bash
# new-case.sh —— 从模板新建一个实测案例
#
# 用法:
#   scripts/new-case.sh --app "Adobe Audition" --slug audition-2025
#   scripts/new-case.sh --app "Some App" --slug some-app --force
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CASES="$ROOT/references/cases"
APP=""
SLUG=""
FORCE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --app)   APP="${2:-}"; shift 2 ;;
        --slug)  SLUG="${2:-}"; shift 2 ;;
        --force) FORCE=1; shift ;;
        -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "未知参数: $1" >&2; exit 2 ;;
    esac
done

[ -n "$APP" ] || { echo "缺少 --app" >&2; exit 2; }
if [ -z "$SLUG" ]; then
    SLUG=$(printf '%s' "$APP" | tr 'A-Z' 'a-z' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//')
fi
[ -n "$SLUG" ] || { echo "无法生成 slug，请用 --slug 指定" >&2; exit 2; }

DEST="$CASES/$SLUG.md"
if [ -e "$DEST" ] && [ "$FORCE" -ne 1 ]; then
    echo "已存在: $DEST（加 --force 覆盖）" >&2
    exit 1
fi
mkdir -p "$CASES"
python3 - "$CASES/_template.md" "$DEST" "$APP" "$SLUG" <<'PY'
import sys
src, dst, app, slug = sys.argv[1:5]
t = open(src, encoding='utf-8').read()
t = t.replace('{{APP}}', app).replace('{{SLUG}}', slug)
open(dst, 'w', encoding='utf-8').write(t)
PY
echo "✅ 已创建 $DEST"
echo "下一步："
echo "  1. 填 frontmatter（environment / installer / prefix / last_verified）"
echo "  2. 记录 症状 → 根因 → 修复 → 验证"
echo "  3. python3 scripts/case-index.py --write"
echo "  4. ./validate.sh && ./evals/run-evals.sh"

echo
echo "== NEXT =="
echo "下一步 : python3 scripts/case-index.py --write && ./validate.sh && ./evals/run-evals.sh"
echo "该读   : references/evolution.md §每次真实安装后的固定动作"
echo "若失败 : 先补 frontmatter 的 environment/installer/prefix/signals/gotchas"
echo "禁止   : 伪造 last_verified / 把 skipped 写成 pass / 自动 commit"
