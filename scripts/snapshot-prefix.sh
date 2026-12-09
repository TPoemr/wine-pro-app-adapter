#!/usr/bin/env bash
# snapshot-prefix.sh —— 给 wine prefix 做 rsync 硬链接快照（秒级、几乎零额外空间）
#
# 用途:
#   打补丁（patch.sh apply）之前先留一个可回滚的 prefix 快照。
#   wine prefix 通常 3–8 GB：`cp -a` 又慢又占满磁盘；rsync 的 --link-dest 只给
#   「变化过的文件」写新副本，未变化的文件与上一个快照共享同一个 inode，
#   所以第二个及以后的快照几乎不占额外空间。
#
# 用法:
#   snapshot-prefix.sh --prefix <path> [--name <名字>] [--keep <N>]
#   snapshot-prefix.sh --prefix <path> --list
#   snapshot-prefix.sh --prefix <path> --restore <快照名> --yes
#   snapshot-prefix.sh --snap-root <path> --list
#
# 参数:
#   --prefix <path>     目标 wine prefix（除「--list 且给了 --snap-root」外都必需）
#   --name <名字>       快照名；缺省用 YYYYmmdd-HHMMSS
#   --snap-root <path>  快照根目录；缺省 <prefix>/../.wpa-snapshots/<prefix名>
#   --list              只读：列出已有快照（名字 / 创建时间 / 大小）
#   --restore <名字>    危险操作：把 prefix 恢复成该快照，必须同时给 --yes
#   --keep <N>          只保留最近 N 个快照（≥1），删除更旧的
#   --yes               确认执行 --restore
#   -h|--help           显示本用法
#
# 退出码:
#   0 成功
#   1 环境缺失（rsync 不存在 / prefix 不存在 / rsync 或磁盘出错）
#   2 参数错误
#   3 需要确认（--restore 未给 --yes）
#
# 纪律:
#   * 恢复只用 `rsync -a --delete`，绝不用 rm -rf 删 prefix。
#   * 本脚本不需要 root。
#   * 故意不用 `set -e`（见 AGENTS.md 硬性约束 5）：所有可能返回非零的命令都
#     显式判返回码，否则会出现「什么都没发生也没有任何日志」的静默退出。

set -uo pipefail

PROG="${0##*/}"
SNAP_META=".wpa-snapshot.json"

# 建快照/恢复时必须排除的路径（不进快照，也避免噪音与权限问题）
BASE_EXCLUDES=(
    '*.lock'
    '/tmp'
    'drive_c/windows/temp'
    '.wpa-snapshots'
)

# ---------------------------------------------------------------- 输出工具

say()  { printf '%s\n' "$*"; }
warn() { printf '⚠️  %s\n' "$*" >&2; }
err()  { printf '❌ %s\n' "$*" >&2; }

die_arg() { err "$*"; err "用 $PROG --help 看完整用法"; exit 2; }
die_env() { err "$*"; exit 1; }

usage() {
    cat <<'USAGE'
snapshot-prefix.sh —— wine prefix 的 rsync 硬链接快照（秒级、几乎零额外空间）

用法:
  snapshot-prefix.sh --prefix <path> [--name <名字>] [--keep <N>]
  snapshot-prefix.sh --prefix <path> --list
  snapshot-prefix.sh --prefix <path> --restore <快照名> --yes
  snapshot-prefix.sh --snap-root <path> --list

参数:
  --prefix <path>     目标 wine prefix（除「--list 且给了 --snap-root」外都必需）
  --name <名字>       快照名；缺省用 YYYYmmdd-HHMMSS
  --snap-root <path>  快照根目录；缺省 <prefix>/../.wpa-snapshots/<prefix名>
  --list              只读：列出已有快照（名字 / 创建时间 / 大小）
  --restore <名字>    危险操作：把 prefix 恢复成该快照，必须同时给 --yes
  --keep <N>          只保留最近 N 个快照（≥1），删除更旧的
  --yes               确认执行 --restore
  -h|--help           显示本用法

退出码:
  0 成功
  1 环境缺失（rsync 不存在 / prefix 不存在 / rsync 或磁盘出错）
  2 参数错误
  3 需要确认（--restore 未给 --yes）
USAGE
}

# NEXT 块：字段顺序与措辞固定，只有「下一步」随动作变化。
emit_next() {
    printf '== NEXT ==\n'
    printf '下一步 : %s\n' "$1"
    printf '该读   : references/patching.md §快照与回滚\n'
    printf '若失败 : 退出码 1 = rsync 缺失或 prefix 不存在 → 停止，不要改用 cp -a 硬扛\n'
    printf '禁止   : 不要 rm -rf prefix；不要 wineboot -u；不要 sudo\n'
}

# ---------------------------------------------------------------- 路径工具

# 解析已存在目录的绝对路径（失败返回非零）
abs_dir() {
    ( cd -- "$1" >/dev/null 2>&1 || exit 1; pwd -P )
}

# 规范化一个可能尚不存在的路径
norm_path() {
    local p="$1"
    local dir base absdir
    dir="$(dirname -- "$p")"
    base="$(basename -- "$p")"
    if [ -d "$dir" ]; then
        absdir="$(abs_dir "$dir")" || return 1
        printf '%s\n' "${absdir%/}/$base"
        return 0
    fi
    case "$p" in
        /*) printf '%s\n' "$p" ;;
        *)  printf '%s\n' "$PWD/$p" ;;
    esac
    return 0
}

# 快照名不得含路径分隔符 / 制表符 / 换行，不得以 - 开头，不得是 . 或 ..
valid_snapshot_name() {
    local n="$1"
    case "$n" in
        ''|.|..) return 1 ;;
        -*)      return 1 ;;
        */*)     return 1 ;;
    esac
    case "$n" in
        *$'\t'*) return 1 ;;
        *$'\n'*) return 1 ;;
    esac
    return 0
}

json_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\t'/ }"
    s="${s//$'\n'/ }"
    printf '%s' "$s"
}

human_size() {
    local b="$1"
    if command -v numfmt >/dev/null 2>&1; then
        numfmt --to=iec --suffix=B "$b" 2>/dev/null || printf '%s B' "$b"
    else
        printf '%s B' "$b"
    fi
}

now_stamp() { date +%Y%m%d-%H%M%S; }
now_iso()   { date +%Y-%m-%dT%H:%M:%S%z; }

# 从 <快照>/.wpa-snapshot.json 里取值；kind = str | num
meta_get() {
    local dir="$1" key="$2" kind="$3" f pat
    f="$dir/$SNAP_META"
    [ -f "$f" ] || return 0
    if [ "$kind" = "num" ]; then
        pat="s/.*\"${key}\"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p"
    else
        pat="s/.*\"${key}\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p"
    fi
    sed -n "$pat" "$f" 2>/dev/null | head -n 1
}

# 输出 "<created>\t<name>\t<path>"，按创建时间升序；无快照时无输出
list_snapshots() {
    local root="$1"
    local d name created
    [ -d "$root" ] || return 0
    for d in "$root"/*; do
        [ -d "$d" ] || continue
        name="${d##*/}"
        case "$name" in
            .*) continue ;;
        esac
        created="$(meta_get "$d" created str)"
        if [ -z "$created" ]; then
            created="$(date -r "$d" +%Y-%m-%dT%H:%M:%S%z 2>/dev/null || printf 'unknown')"
        fi
        printf '%s\t%s\t%s\n' "$created" "$name" "$d"
    done | LC_ALL=C sort
}

# ---------------------------------------------------------------- 环境检查

require_rsync() {
    if command -v rsync >/dev/null 2>&1; then
        return 0
    fi
    err "未找到 rsync：无法做硬链接快照。"
    err "安装建议（系统包，需要管理员权限；本脚本自身不需要 root）:"
    err "  Debian/Ubuntu : apt install rsync"
    err "  Fedora/RHEL   : dnf install rsync"
    err "  Arch          : pacman -S rsync"
    err "  openSUSE      : zypper install rsync"
    err "不要改用 cp -a 硬扛：3–8 GB 的 prefix 会很慢，而且会把磁盘占满。"
    exit 1
}

# ---------------------------------------------------------------- 快照删除（--keep）

delete_snapshot_dir() {
    local root="$1" name="$2"
    local target real_root real_target

    if ! valid_snapshot_name "$name"; then
        err "拒绝删除可疑快照名: ${name}"
        return 1
    fi
    target="$root/$name"
    if [ ! -d "$target" ]; then
        warn "快照不存在，跳过: $target"
        return 0
    fi
    real_root="$(abs_dir "$root")" || { err "无法解析快照根: $root"; return 1; }
    real_target="$(abs_dir "$target")" || { err "无法解析快照路径: $target"; return 1; }

    # 路径穿越校验：真实路径必须落在快照根之内
    case "$real_target" in
        "$real_root"/*) : ;;
        *) err "拒绝删除快照根之外的路径: $real_target"; return 1 ;;
    esac
    # 绝不允许删到 prefix 头上
    if [ -n "${PREFIX_ABS:-}" ]; then
        case "$PREFIX_ABS" in
            "$real_target"|"$real_target"/*)
                err "拒绝删除：prefix 位于该目录之内 ($real_target)"
                return 1
                ;;
        esac
    fi

    say "删除旧快照: $real_target"
    if ! rm -rf -- "$real_target"; then
        err "删除失败: $real_target"
        return 1
    fi
    return 0
}

prune_snapshots() {
    local root="$1" keep="$2"
    local -a rows=()
    local line created name path total drop i failed=0

    while IFS= read -r line; do
        [ -n "$line" ] || continue
        rows+=("$line")
    done < <(list_snapshots "$root")

    total="${#rows[@]}"
    if [ "$total" -le "$keep" ]; then
        say "保留策略：现有 $total 个快照，未超过 --keep $keep，无需删除。"
        return 0
    fi
    drop=$((total - keep))
    say "保留策略：现有 $total 个快照，删除最旧的 $drop 个（只删快照目录）。"
    for ((i = 0; i < drop; i++)); do
        line="${rows[$i]}"
        IFS=$'\t' read -r created name path <<<"$line"
        if ! delete_snapshot_dir "$root" "$name"; then
            failed=$((failed + 1))
        fi
    done
    if [ "$failed" -gt 0 ]; then
        warn "$failed 个旧快照删除失败，已保留（不会影响 prefix）。"
        return 1
    fi
    return 0
}

# ---------------------------------------------------------------- 建快照

# create_snapshot <名字>；成功返回 0，失败返回 1（参数不合法直接以 2 退出）
create_snapshot() {
    local name="$1"
    local dest parent_row parent_name parent_path rc size created parent_json excl_json

    if ! valid_snapshot_name "$name"; then
        die_arg "快照名不合法（不能含 /、制表符、换行，不能以 - 开头）: ${name}"
    fi

    dest="$SNAP_ROOT_ABS/$name"
    if [ -e "$dest" ]; then
        die_arg "快照已存在: $dest（换一个 --name，或用 --list 查看现有快照）"
    fi

    # 上一个快照（用于 --link-dest）
    parent_row="$(list_snapshots "$SNAP_ROOT_ABS" | tail -n 1)"
    parent_name=""
    parent_path=""
    if [ -n "$parent_row" ]; then
        IFS=$'\t' read -r created parent_name parent_path <<<"$parent_row"
    fi

    if ! mkdir -p -- "$SNAP_ROOT_ABS"; then
        die_env "无法创建快照根目录: $SNAP_ROOT_ABS"
    fi

    say "建快照: $PREFIX_ABS/ → $dest/"
    if [ -n "$parent_path" ] && [ -d "$parent_path" ]; then
        say "  硬链接基准（上一个快照）: $parent_path"
        rsync -a --delete --link-dest="$parent_path" "${EXCLUDE_ARGS[@]}" \
            -- "$PREFIX_ABS/" "$dest/"
        rc=$?
    else
        say "  没有更早的快照：本次是全量快照（不硬链接）。"
        rsync -a --delete "${EXCLUDE_ARGS[@]}" -- "$PREFIX_ABS/" "$dest/"
        rc=$?
    fi

    if [ "$rc" -ne 0 ]; then
        err "rsync 失败（退出码 $rc），快照不完整: $dest"
        if [ "$rc" -eq 23 ] || [ "$rc" -eq 24 ]; then
            err "23/24 = 传输期间有文件消失或部分文件未能传输；确认没有 wine 进程在写 prefix 后重试。"
        fi
        err "残缺目录已保留以便排查；确认后可手动删除该快照目录（不要动 prefix）。"
        return 1
    fi

    size="$(LC_ALL=C du -sb -- "$dest" 2>/dev/null | cut -f1)"
    case "$size" in
        ''|*[!0-9]*) size=0 ;;
    esac
    created="$(now_iso)"

    if [ -n "$parent_name" ]; then
        parent_json="\"$(json_escape "$parent_name")\""
    else
        parent_json="null"
    fi

    excl_json=""
    local e
    for e in "${EXCLUDES[@]}"; do
        if [ -n "$excl_json" ]; then
            excl_json="$excl_json,"
        fi
        excl_json="$excl_json\"$(json_escape "$e")\""
    done

    {
        printf '{"schema":1,"prefix":"%s","created":"%s","parent":%s,"size_bytes":%s,"excludes":[%s]}\n' \
            "$(json_escape "$PREFIX_ABS")" "$(json_escape "$created")" \
            "$parent_json" "$size" "$excl_json"
    } >"$dest/$SNAP_META" || {
        err "无法写入快照元数据: $dest/$SNAP_META"
        return 1
    }

    say "✅ 快照完成: $dest"
    say "   创建时间: $created"
    say "   父快照  : ${parent_name:-（无）}"
    say "   大小    : $(human_size "$size")（du -sb；未变化的文件与父快照共享 inode）"
    say "   排除项  : ${EXCLUDES[*]}"
    return 0
}

# ---------------------------------------------------------------- --list

do_list() {
    local root="$1"
    local -a rows=()
    local line created name path size total

    say "快照根: $root"
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        rows+=("$line")
    done < <(list_snapshots "$root")

    total="${#rows[@]}"
    if [ "$total" -eq 0 ]; then
        say "无快照"
        return 0
    fi

    printf '%-28s %-26s %s\n' "名字" "创建时间" "大小"
    for line in "${rows[@]}"; do
        IFS=$'\t' read -r created name path <<<"$line"
        size="$(meta_get "$path" size_bytes num)"
        case "$size" in
            ''|*[!0-9]*) size="$(LC_ALL=C du -sb -- "$path" 2>/dev/null | cut -f1)" ;;
        esac
        case "$size" in
            ''|*[!0-9]*) size=0 ;;
        esac
        printf '%-28s %-26s %s\n' "$name" "$created" "$(human_size "$size")"
    done
    say "共 $total 个快照。"
    return 0
}

# ---------------------------------------------------------------- 参数解析

PREFIX=""
NAME=""
SNAP_ROOT=""
RESTORE_NAME=""
KEEP=""
LIST=0
ASSUME_YES=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --prefix)
            [ "$#" -ge 2 ] || die_arg "--prefix 需要一个参数"
            PREFIX="$2"; shift 2 ;;
        --name)
            [ "$#" -ge 2 ] || die_arg "--name 需要一个参数"
            NAME="$2"; shift 2 ;;
        --snap-root)
            [ "$#" -ge 2 ] || die_arg "--snap-root 需要一个参数"
            SNAP_ROOT="$2"; shift 2 ;;
        --restore)
            [ "$#" -ge 2 ] || die_arg "--restore 需要一个快照名"
            RESTORE_NAME="$2"; shift 2 ;;
        --keep)
            [ "$#" -ge 2 ] || die_arg "--keep 需要一个正整数"
            KEEP="$2"; shift 2 ;;
        --list)  LIST=1; shift ;;
        --yes|-y) ASSUME_YES=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die_arg "未知参数: $1" ;;
    esac
done

if [ "$LIST" -eq 1 ] && [ -n "$RESTORE_NAME" ]; then
    die_arg "--list 与 --restore 不能同时给"
fi
if [ "$LIST" -eq 1 ] && [ -n "$NAME" ]; then
    die_arg "--list 是只读操作，不需要 --name"
fi
if [ -n "$RESTORE_NAME" ] && [ -n "$NAME" ]; then
    die_arg "--restore 时不要给 --name（恢复前会自动建 pre-restore-<时间戳> 快照）"
fi
if [ -n "$KEEP" ]; then
    case "$KEEP" in
        ''|*[!0-9]*) die_arg "--keep 需要一个正整数，收到: $KEEP" ;;
    esac
    [ "$KEEP" -ge 1 ] || die_arg "--keep 至少为 1（拒绝删光全部快照），收到: $KEEP"
    [ "$LIST" -eq 0 ] || die_arg "--list 是只读操作，不能与 --keep 同用"
fi

# ---------------------------------------------------------------- prefix / 快照根

PREFIX_ABS=""
if [ -n "$PREFIX" ]; then
    if [ ! -d "$PREFIX" ]; then
        err "prefix 不存在或不是目录: $PREFIX"
        err "先确认真实路径（例：ls -d \"\$HOME/.local/share/neutron/prefixes/<名字>\"），不要凭空猜。"
        exit 1
    fi
    if ! PREFIX_ABS="$(abs_dir "$PREFIX")"; then
        die_env "无法解析 prefix 的绝对路径: $PREFIX"
    fi
    if [ "$PREFIX_ABS" = "/" ]; then
        die_arg "拒绝把 / 当作 prefix"
    fi
elif [ "$LIST" -eq 1 ] && [ -n "$SNAP_ROOT" ]; then
    PREFIX_ABS=""
else
    die_arg "缺少 --prefix <path>"
fi

if [ -n "$SNAP_ROOT" ]; then
    if ! SNAP_ROOT_ABS="$(norm_path "$SNAP_ROOT")"; then
        die_arg "无法解析 --snap-root: $SNAP_ROOT"
    fi
elif [ -n "$PREFIX_ABS" ]; then
    SNAP_ROOT_ABS="$(dirname -- "$PREFIX_ABS")/.wpa-snapshots/$(basename -- "$PREFIX_ABS")"
else
    die_arg "缺少 --snap-root <path>"
fi

if [ -n "$PREFIX_ABS" ] && [ "$PREFIX_ABS" = "$SNAP_ROOT_ABS" ]; then
    die_arg "快照根不能等于 prefix 本身: $SNAP_ROOT_ABS"
fi

# 排除项：基础四项 + 快照根落在 prefix 内部时的保护
EXCLUDES=("${BASE_EXCLUDES[@]}")
if [ -n "$PREFIX_ABS" ]; then
    case "$SNAP_ROOT_ABS" in
        "$PREFIX_ABS"/*)
            SNAP_REL="${SNAP_ROOT_ABS#"$PREFIX_ABS"/}"
            EXCLUDES+=("/$SNAP_REL")
            ;;
    esac
fi
EXCLUDE_ARGS=()
for e in "${EXCLUDES[@]}"; do
    EXCLUDE_ARGS+=(--exclude="$e")
done

# ---------------------------------------------------------------- 动作分发

if [ "$LIST" -eq 1 ]; then
    do_list "$SNAP_ROOT_ABS"
    emit_next "已有快照见上；需要回滚时用 --restore <名字> --yes"
    exit 0
fi

if [ -n "$RESTORE_NAME" ]; then
    if ! valid_snapshot_name "$RESTORE_NAME"; then
        die_arg "快照名不合法: ${RESTORE_NAME}"
    fi
    RESTORE_SRC="$SNAP_ROOT_ABS/$RESTORE_NAME"
    if [ ! -d "$RESTORE_SRC" ]; then
        die_arg "快照不存在: $RESTORE_SRC（先跑 $PROG --prefix <path> --list）"
    fi

    if [ "$ASSUME_YES" -ne 1 ]; then
        say "⚠️  恢复是危险操作，未给 --yes，只打印将要做什么："
        say "  1) 先自动建一个快照: $SNAP_ROOT_ABS/pre-restore-<时间戳>"
        say "  2) 再执行: rsync -a --delete $RESTORE_SRC/ $PREFIX_ABS/"
        say "     排除项: ${EXCLUDES[*]} 与 $SNAP_META（不会 rm -rf prefix）"
        say "  3) prefix 里不在快照中的文件会被删除（排除项受保护，不会被删）"
        warn "确认无误后，用同样的参数重跑并追加 --yes。"
        emit_next "确认无误后追加 --yes 重新执行 --restore"
        exit 3
    fi

    require_rsync
    warn "恢复前请确认没有 wine / wineserver 进程正在写 prefix。"

    PRE_NAME="pre-restore-$(now_stamp)"
    say "步骤 1/2：先建保护快照 $PRE_NAME"
    if ! create_snapshot "$PRE_NAME"; then
        err "保护快照创建失败，已中止恢复（prefix 未被修改）。"
        emit_next "先解决快照失败原因，再重跑 --restore"
        exit 1
    fi

    say "步骤 2/2：恢复 $RESTORE_SRC/ → $PREFIX_ABS/"
    rsync -a --delete "${EXCLUDE_ARGS[@]}" --exclude="$SNAP_META" \
        -- "$RESTORE_SRC/" "$PREFIX_ABS/"
    rc=$?
    if [ "$rc" -ne 0 ]; then
        err "恢复用的 rsync 失败（退出码 $rc），prefix 可能处于中间状态。"
        err "用保护快照回退: $PROG --prefix \"$PREFIX_ABS\" --restore \"$PRE_NAME\" --yes"
        emit_next "先用 pre-restore 快照回退，再排查 rsync 失败原因"
        exit 1
    fi
    say "✅ 已恢复到快照 $RESTORE_NAME（保护快照: $PRE_NAME）"

    if [ -n "$KEEP" ]; then
        prune_snapshots "$SNAP_ROOT_ABS" "$KEEP" || true
    fi
    emit_next "重新跑 scripts/verify-app.sh 复验"
    exit 0
fi

# ---- 默认动作：建快照 ----
require_rsync

if [ -z "$NAME" ]; then
    NAME="$(now_stamp)"
fi

if ! create_snapshot "$NAME"; then
    emit_next "快照失败：先解决上面的错误，不要直接跑 patch.sh apply"
    exit 1
fi

if [ -n "$KEEP" ]; then
    prune_snapshots "$SNAP_ROOT_ABS" "$KEEP" || true
fi

emit_next "继续执行 patch.sh apply"
exit 0
