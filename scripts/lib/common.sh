#!/usr/bin/env bash
# common.sh —— wpa-* 脚本共享的契约层。**只 source，不要直接执行。**
#
# 三条契约（agent 靠它们不迷路）：
#   1. 三态判定：pass | fail | undetermined（undetermined ≠ 失败，也 ≠ 通过）
#   2. 每个脚本结尾必须打印 == NEXT == 块（下一步 / 该读 / 若失败 / 禁止）
#   3. 需要人决策时打印 == ASK == 块（现状 / 选项 / 建议 / 不做）
#
# 退出码约定：0 成功；1 失败；2 参数错误；3 无法判定或需要人确认；4 放弃（有界循环用尽）
#
# 纪律：禁止 set -e（本仓库踩过静默退出的坑）；不需要 root；
#       禁止 wineboot -u（定制 prefix 上会 revert patched builtin）、杀进程、rm -rf、改应用二进制、绕过授权。
# shellcheck shell=bash
# shellcheck disable=SC2034  # 这些常量供 source 它的脚本使用

WPA_SCHEMA=1
WPA_STATE_DIR="${WPA_STATE_DIR:-$HOME/.local/state/wine-pro-app-adapter}"
WPA_RUNS_DIR="${WPA_RUNS_DIR:-$WPA_STATE_DIR/runs}"
WPA_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WPA_DATA_DIR="$WPA_ROOT/scripts/data"

# ---------------------------------------------------------------- 基础工具
wpa_iso()  { date '+%Y-%m-%dT%H:%M:%S%z'; }
wpa_ts()   { date '+%Y%m%d-%H%M%S'; }
wpa_have() { command -v "$1" >/dev/null 2>&1; }

wpa_slug() {
    printf '%s' "${1:-}" | tr 'A-Z' 'a-z' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//'
}

wpa_head() { printf '\n== %s ==\n' "$*"; }
wpa_ok()   { printf '  ✅ %s\n' "$*"; }
wpa_warn() { printf '  ⚠️  %s\n' "$*" >&2; }
wpa_err()  { printf '  ❌ %s\n' "$*" >&2; }
wpa_note() { printf '  · %s\n' "$*"; }

wpa_skill_version() {
    local f="$WPA_ROOT/SKILL.md"
    [ -f "$f" ] || { printf 'unknown'; return 0; }
    sed -n 's/^[[:space:]]*version:[[:space:]]*"\{0,1\}\([^"[:space:]]*\)"\{0,1\}[[:space:]]*$/\1/p' "$f" | head -1
}

# ---------------------------------------------------------------- run-dir
# 布局：route.json gate.json evidence.md plan.json apply.json patches.json
#       baseline.json evolve.json decisions.md logs/
wpa_run_dir_new() {
    local slug d
    slug="$(wpa_slug "${1:-run}")"
    [ -n "$slug" ] || slug="run"
    d="$WPA_RUNS_DIR/${slug}-$(wpa_ts)"
    mkdir -p "$d/logs" 2>/dev/null || return 1
    printf '%s' "$d"
}

wpa_run_dir_use() {
    local given="${1:-}" slug="${2:-run}"
    if [ -n "$given" ]; then
        mkdir -p "$given/logs" 2>/dev/null || true
        printf '%s' "$given"
    else
        wpa_run_dir_new "$slug"
    fi
}

wpa_run_file() { printf '%s/%s' "$1" "$2"; }

# ---------------------------------------------------------------- JSON
wpa_json_get() {
    local f="$1" k="$2"
    [ -f "$f" ] || return 1
    python3 - "$f" "$k" <<'PY' 2>/dev/null || return 1
import json, sys
try:
    data = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    sys.exit(1)
cur = data
for part in sys.argv[2].split("."):
    if isinstance(cur, dict) and part in cur:
        cur = cur[part]
    else:
        sys.exit(1)
print(json.dumps(cur, ensure_ascii=False) if isinstance(cur, (dict, list)) else cur)
PY
}

# 从 stdin 读 JSON，校验后原子写入 $1
wpa_json_write() {
    local f="$1" tmp
    tmp="$(mktemp "${f}.XXXXXX" 2>/dev/null)" || return 1
    cat > "$tmp"
    if ! python3 -c 'import json,sys; json.load(open(sys.argv[1], encoding="utf-8"))' "$tmp" 2>/dev/null; then
        rm -f "$tmp"
        wpa_err "JSON 校验失败，未写入 $f"
        return 1
    fi
    mv -f "$tmp" "$f"
}

# ---------------------------------------------------------------- NEXT / ASK
wpa_next() {
    printf '\n== NEXT ==\n'
    printf '下一步 : %s\n' "${1:--}"
    printf '该读   : %s\n' "${2:--}"
    printf '若失败 : %s\n' "${3:--}"
    printf '禁止   : %s\n' "${4:-$(wpa_forbidden_note)}"
}

wpa_ask() {
    printf '\n== ASK ==\n'
    printf '现状  : %s\n' "${1:--}"
    printf '选项  : %s\n' "${2:--}"
    printf '建议  : %s\n' "${3:--}"
    printf '不做  : %s\n' "${4:--}"
    # 2.6.1：ASK 必须落盘，换会话也能看到「上次问到哪、人怎么答」
    if [ -n "${RUN_DIR:-}" ] && [ -d "${RUN_DIR:-}" ]; then
        wpa_decision "$RUN_DIR" "${1:-ASK}" "待人工；选项：${2:-—}"
    fi
}

wpa_forbidden_note() {
    printf 'wineboot -u / sudo / 杀进程 / rm -rf / 改应用二进制 / 绕过授权与 DRM / git commit'
}

# ---------------------------------------------------------------- 环境判据
# 定制 Wine（Neutron / TkG / Proton 等）自带 patched builtin，prefix 语义与标准 Wine 不同
wpa_is_custom_wine() {
    printf '%s' "${1:-}" | grep -qiE 'neutron|tkg|proton|crossover'
}

# prefix 所在文件系统类型（prefix 不存在时向上找父目录）
wpa_prefix_fs() {
    local p="${1:-}"
    while [ -n "$p" ] && [ ! -e "$p" ]; do
        p="$(dirname "$p")"
        [ "$p" = "/" ] && break
    done
    [ -n "$p" ] || return 1
    df -T "$p" 2>/dev/null | awk 'NR==2 {print $2}'
}

# prefix 是否由 Neutron 管理（有 neutron-natives-staged.json 即表示 native/override 归它管）
wpa_is_neutron_prefix() {
    local p="${1:-}"
    [ -n "$p" ] || return 1
    [ -f "$p/neutron-natives-staged.json" ] || [ -f "$p/neutron-appenv.conf" ] || [ -f "$p/neutron-env.conf" ]
}

# 命令护栏：返回 1 表示拒绝执行
wpa_guard_cmd() {
    local cmd="$*"
    case "$cmd" in
        *"wineboot -u"*|*"wineboot --update"*)
            wpa_err "拒绝执行：定制 prefix 上 wineboot -u 会 revert patched builtin"; return 1 ;;
        *"sudo "*|*" sudo"*)
            wpa_err "拒绝执行：本 skill 不需要 root"; return 1 ;;
        *"pkill"*|*"killall"*|*"wineserver -k"*)
            wpa_err "拒绝执行：会打断用户正在运行的程序，需要人确认"; return 1 ;;
        *"rm -rf"*)
            wpa_err "拒绝执行：rm -rf 不在允许动作内（用快照回滚）"; return 1 ;;
        *UNPP*|*unpp*)
            wpa_err "拒绝执行：授权绕过工具不在允许范围"; return 1 ;;
    esac
    return 0
}

# 追加一条人工决策记录（供 metrics 与下次同软件复用）
wpa_decision() {
    local run_dir="${1:-}" q="${2:-}" a="${3:-}"
    [ -n "$run_dir" ] || return 0
    {
        printf '\n## %s %s\n' "$(wpa_iso)" "$q"
        [ -n "$a" ] && printf '决定：%s\n' "$a"
    } >> "$run_dir/decisions.md" 2>/dev/null || true
}
