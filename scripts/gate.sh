#!/usr/bin/env bash
# gate.sh —— 环境闸门：先判定"这台机装不装得上"，再谈怎么装。
#
# 用法：
#   gate.sh --prefix <prefix路径> [--app "<软件名>"] [--installer <安装包>] [--run-dir <目录>]
#           [--wine <wine可执行文件>] [--probe-32bit] [--skip-32bit] [--json]
#
# 为什么需要它：
#   大量时间浪费在"明知装不上还硬试"。闸门把这件事变成一次判定：
#     · Wine 在不在、是不是定制版（决定能不能用 wineboot -u）
#     · prefix 状态、架构、所在文件系统（ntfs3 上大小写与 exec 语义会毁掉一切）
#     · 剩余空间（Adobe 离线包实测 ≥12 GB）
#     · 32 位引导器能不能实跑（唯一可信判据是实跑，不是文件清单）
#     · 挂载漂移：prefix 配置里指向已消失的旧挂载点（性能泄漏与"缺文件"的隐形根因）
#     · 图形与同步：默认 Vulkan 设备是不是核显、/dev/ntsync 在不在
#
# 判定三态（不是两态）：
#   go          关键项全 pass
#   no-go       至少一个关键项 fail —— 停下，如实告知，别试错
#   undetermined 关键项里没有 fail，但有无法判定项 —— 问人，不要替人拍板
#   非关键项只产出 warning，不影响 verdict。
#
# 它只读环境 + 写 <run-dir>/gate.json，**不写 prefix、不启动应用、不杀进程**。
# 唯一会执行的外部动作是 probe-32bit.sh 的 32 位实跑（可 --skip-32bit 关掉）。
#
# 退出码：0 go；1 no-go；2 参数错误；3 undetermined
# shellcheck shell=bash

set -uo pipefail
# shellcheck source=lib/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

PREFIX=""; APP=""; INSTALLER=""; RUN_DIR=""; WINE_BIN=""; JSON=0
FORCE32=0; SKIP32=0

usage() { sed -n '2,32p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

# 取值型参数统一写法：先确认有值，再 shift 2
while [ "$#" -gt 0 ]; do
    case "$1" in
        --prefix)      [ "$#" -ge 2 ] || { wpa_err "--prefix 缺少取值"; exit 2; }; PREFIX="$2"; shift 2 ;;
        --app)         [ "$#" -ge 2 ] || { wpa_err "--app 缺少取值"; exit 2; }; APP="$2"; shift 2 ;;
        --installer)   [ "$#" -ge 2 ] || { wpa_err "--installer 缺少取值"; exit 2; }; INSTALLER="$2"; shift 2 ;;
        --run-dir)     [ "$#" -ge 2 ] || { wpa_err "--run-dir 缺少取值"; exit 2; }; RUN_DIR="$2"; shift 2 ;;
        --wine)        [ "$#" -ge 2 ] || { wpa_err "--wine 缺少取值"; exit 2; }; WINE_BIN="$2"; shift 2 ;;
        --probe-32bit) FORCE32=1; shift ;;
        --skip-32bit)  SKIP32=1; shift ;;
        --json)        JSON=1; shift ;;
        -h|--help)     usage; exit 0 ;;
        *) wpa_err "未知参数: $1"; usage >&2; exit 2 ;;
    esac
done

[ -n "$PREFIX" ] || { wpa_err "缺少 --prefix <prefix路径>"; usage >&2; exit 2; }
if [ -n "$INSTALLER" ] && [ ! -e "$INSTALLER" ]; then
    wpa_err "安装包不存在: $INSTALLER"; exit 2
fi

RUN_DIR="$(wpa_run_dir_use "$RUN_DIR" "$(wpa_slug "$APP")")" || {
    wpa_err "无法创建 run-dir"; exit 1
}
LOG_DIR="$RUN_DIR/logs"
mkdir -p "$LOG_DIR" 2>/dev/null || true

# ---------------------------------------------------------------- 检查登记
# status: pass | fail | warn | undetermined；critical=1 才影响 verdict
CHK_FILE="$LOG_DIR/gate-checks.tsv"
: > "$CHK_FILE"
WARN_IDS=(); BLOCK_IDS=(); UND_IDS=()

add_check() {
    local id="$1" st="$2" crit="$3" msg="$4"
    msg="$(printf '%s' "$msg" | tr '\t\n' '  ')"
    printf '%s\t%s\t%s\t%s\n' "$id" "$st" "$crit" "$msg" >> "$CHK_FILE"
    case "$st" in
        warn) WARN_IDS+=("$id") ;;
        fail) BLOCK_IDS+=("$id") ;;
        undetermined) [ "$crit" = "1" ] && UND_IDS+=("$id") ;;
    esac
}

resolve_dir() {
    local p="$1"
    while [ -n "$p" ] && [ ! -d "$p" ]; do
        p="$(dirname "$p")"
        [ "$p" = "/" ] && break
    done
    printf '%s' "${p:-/}"
}

wpa_head "环境闸门"
wpa_note "run-dir : $RUN_DIR"
wpa_note "prefix  : $PREFIX"
[ -n "$INSTALLER" ] && wpa_note "安装包  : $INSTALLER"

# ---------------------------------------------------------------- 1. Wine
WINE_VER=""; CUSTOM=0
[ -n "$WINE_BIN" ] || WINE_BIN="$(command -v wine 2>/dev/null || true)"
if [ -z "$WINE_BIN" ]; then
    add_check wine fail 1 "找不到 wine：装 Wine/Neutron 运行时，或用 --wine 指定二进制"
else
    WINE_VER="$("$WINE_BIN" --version 2>/dev/null | head -1 || true)"
    if wpa_is_custom_wine "$WINE_BIN"; then
        CUSTOM=1
    elif [ -n "$WINE_VER" ] && wpa_is_custom_wine "$WINE_VER"; then
        CUSTOM=1
    fi
    if [ -n "$WINE_VER" ]; then
        if [ "$CUSTOM" -eq 1 ]; then
            add_check wine pass 1 "$WINE_VER · 定制 Wine（禁止 wineboot -u）"
        else
            add_check wine pass 1 "$WINE_VER · 标准 Wine"
        fi
    else
        add_check wine undetermined 1 "$WINE_BIN 跑不动 --version（缺 32 位库或运行时没 source env.sh）"
    fi
fi

# ---------------------------------------------------------------- 1b. 运行时归属
# Neutron 的 prefix 只能由它自己的 runtime wine 建/跑；系统 wine 会把版本戳和
# patched natives 搞坏。这里把“prefix 属于 Neutron 布局”和“当前 wine 是不是
# Neutron runtime”分别判定，不一致时判 undetermined（退出码 3），不替人猜。
NEUTRON_PREFIX=0; NEUTRON_WINE=0
NEUTRON_ROOT="${NEUTRON_ROOT:-}"
case "$PREFIX" in
    */neutron/prefixes/*|*/neutron-deploy/prefixes/*)
        NEUTRON_PREFIX=1 ;;
esac
if [ -d "$PREFIX" ] && wpa_is_neutron_prefix "$PREFIX"; then
    NEUTRON_PREFIX=1
fi
if [ -n "$WINE_BIN" ]; then
    WINE_REAL="$(readlink -f "$WINE_BIN" 2>/dev/null || printf '%s' "$WINE_BIN")"
    if printf '%s' "$WINE_REAL" | grep -qi 'neutron'; then
        NEUTRON_WINE=1
    fi
    if [ -n "$NEUTRON_ROOT" ]; then
        case "$WINE_REAL" in "$NEUTRON_ROOT"/*) NEUTRON_WINE=1 ;; esac
    fi
fi
if [ "$NEUTRON_PREFIX" -eq 1 ]; then
    if [ "$NEUTRON_WINE" -eq 1 ]; then
        add_check neutron_wine pass 1 "Neutron prefix 与运行时 wine 匹配"
    else
        add_check neutron_wine undetermined 1 \
            "prefix 属于 Neutron 布局，但当前 wine 不是 Neutron runtime（$WINE_BIN）。先 source \$NEUTRON_ROOT/env.sh，或用 --wine <runtime>/bin/wine；不要用系统 wine 建/跑这个 prefix"
    fi
fi

# ---------------------------------------------------------------- 2. prefix 状态与架构
PREFIX_EXISTS=0; ARCH=""
if [ -d "$PREFIX" ]; then
    PREFIX_EXISTS=1
    if [ -f "$PREFIX/system.reg" ]; then
        ARCH="$(grep -m1 '^#arch' "$PREFIX/system.reg" 2>/dev/null | tr -d '\r' | sed 's/^#arch=//' || true)"
        add_check prefix pass 1 "已初始化 · WINEARCH=${ARCH:-未知}（创建后不可改）"
    else
        add_check prefix undetermined 1 "目录存在但没有 system.reg：不是 Wine prefix，或还没初始化"
    fi
else
    add_check prefix pass 1 "尚未创建（将新建；WINEARCH 一旦创建不可改）"
fi

# ---------------------------------------------------------------- 3. 文件系统
FS="$(wpa_prefix_fs "$PREFIX" 2>/dev/null || true)"
case "$FS" in
    ntfs|ntfs3|fuseblk)
        add_check prefix_fs fail 1 "prefix 在 $FS 上：大小写不敏感 + 无 exec 语义，DLL/驱动必炸 → 换 ext4/xfs/btrfs" ;;
    ext2|ext3|ext4|xfs|btrfs|f2fs|overlay|tmpfs|zfs)
        add_check prefix_fs pass 1 "$FS" ;;
    "")
        add_check prefix_fs undetermined 1 "df -T 读不到文件系统类型" ;;
    *)
        add_check prefix_fs warn 0 "$FS 不在已知安全列表里：装完重点验 DLL 大小写与 exec" ;;
esac

# ---------------------------------------------------------------- 4. 剩余空间
PDIR="$(resolve_dir "$PREFIX")"
FREE_KB="$(df -Pk "$PDIR" 2>/dev/null | awk 'NR==2 {print $4}' || true)"
FREE_GB="未知"
if [ -n "$FREE_KB" ]; then
    FREE_GB="$(awk -v k="$FREE_KB" 'BEGIN {printf "%.1f", k/1048576}')"
    if [ "$FREE_KB" -lt 2097152 ]; then
        add_check disk fail 1 "仅剩 ${FREE_GB} GB（< 2 GB），连 prefix 都建不起来"
    elif [ "$FREE_KB" -lt 12582912 ]; then
        add_check disk warn 0 "剩 ${FREE_GB} GB，低于 Adobe 类离线包实测的 12 GB 预算（vendor-adobe §6.5）"
    else
        add_check disk pass 0 "剩 ${FREE_GB} GB"
    fi
else
    add_check disk undetermined 0 "df 读不到剩余空间"
fi

# ---------------------------------------------------------------- 5. 32 位能力（唯一可信判据：实跑）
PE_KIND=""; INSTALLER_PE=""
if [ -n "$INSTALLER" ]; then
    if [ -d "$INSTALLER" ]; then
        INSTALLER_PE="$(find "$INSTALLER" -maxdepth 2 -type f -iname 'set-up.exe' 2>/dev/null | head -1)"
        [ -n "$INSTALLER_PE" ] || INSTALLER_PE="$(find "$INSTALLER" -maxdepth 2 -type f -iname 'setup.exe' 2>/dev/null | head -1)"
        [ -n "$INSTALLER_PE" ] || INSTALLER_PE="$(find "$INSTALLER" -maxdepth 1 -type f -iname '*.exe' 2>/dev/null | head -1)"
    else
        INSTALLER_PE="$INSTALLER"
    fi
    if [ -n "$INSTALLER_PE" ] && [ -f "$INSTALLER_PE" ]; then
        case "$(file -b "$INSTALLER_PE" 2>/dev/null || true)" in
            *"PE32+"*) PE_KIND="pe64" ;;
            *"PE32"*)  PE_KIND="pe32" ;;
        esac
    fi
fi
[ "$FORCE32" -eq 1 ] && PE_KIND="pe32"

PROBE="$WPA_ROOT/scripts/probe-32bit.sh"
PROBE_LOG="$LOG_DIR/probe-32bit.log"
if [ "$SKIP32" -eq 1 ]; then
    add_check bit32 pass 0 "已按 --skip-32bit 跳过（仅 mudhut 离线安装这类不经过 32 位引导器的路径可用）"
    WARN_IDS+=("bit32-skipped")
elif [ -z "$INSTALLER" ]; then
    add_check bit32 undetermined 1 "未给 --installer：不知道安装器是不是 32 位引导器"
elif [ "$PE_KIND" = "pe64" ]; then
    add_check bit32 pass 0 "安装器是 64 位 PE，不需要 32 位引导器"
elif [ -z "$PE_KIND" ]; then
    add_check bit32 undetermined 1 "认不出安装器位数（${INSTALLER_PE:-未找到 exe}）→ 手工确认是 32 位引导器就加 --probe-32bit"
elif [ -z "$WINE_BIN" ]; then
    add_check bit32 undetermined 1 "没有可用的 wine，无法实跑 32 位探针"
elif [ ! -x "$PROBE" ]; then
    add_check bit32 undetermined 1 "缺 scripts/probe-32bit.sh"
elif [ "$PREFIX_EXISTS" -eq 0 ]; then
    add_check bit32 undetermined 1 "prefix 还没建，探针无从实跑（先建 prefix 再重跑闸门）"
else
    "$PROBE" --wine "$WINE_BIN" --prefix "$PREFIX" --timeout 30 >"$PROBE_LOG" 2>&1
    rc=$?
    case "$rc" in
        0) add_check bit32 pass 1 "32 位实跑通过（探针日志: $PROBE_LOG）" ;;
        1) add_check bit32 fail 1 "32 位有明确报错 → 阻断。日志: $PROBE_LOG" ;;
        2) add_check bit32 fail 1 "32 位实跑挂死 → 阻断，换构建或换机器。日志: $PROBE_LOG" ;;
        3) add_check bit32 undetermined 1 "无法判定（探针自身退出 3：prefix 未初始化/缺 syswow64）。日志: $PROBE_LOG" ;;
        *) add_check bit32 undetermined 1 "探针返回未定义退出码 $rc。日志: $PROBE_LOG" ;;
    esac
fi

# ---------------------------------------------------------------- 6. 挂载漂移
# 定制 Wine 的 prefix 里存着绝对路径（着色器缓存、运行时根）。外置盘换了挂载点后
# 这些路径静默失效：轻则缓存写不进去（性能掉），重则报"缺文件"。
STALE_TSV="$LOG_DIR/stale-paths.tsv"
: > "$STALE_TSV"

collect_stale() {
    local f="$1" p rem new root
    [ -f "$f" ] || return 0
    grep -oE '/(run/media|mnt)/[^[:space:]"'"'"'=,;)]+' "$f" 2>/dev/null | sort -u | while IFS= read -r p; do
        [ -n "$p" ] || continue
        [ -e "$p" ] && continue
        rem=""; new=""
        case "$p" in
            /run/media/*/*/*) rem="${p#/run/media/*/*/}" ;;
            /mnt/*/*)        rem="${p#/mnt/*/}" ;;
        esac
        if [ -n "$rem" ]; then
            for root in /mnt/* /run/media/*/*; do
                [ -d "$root" ] || continue
                if [ -e "$root/$rem" ]; then new="$root/$rem"; break; fi
            done
        fi
        printf '%s\t%s\t%s\n' "$f" "$p" "$new" >> "$STALE_TSV"
    done
    return 0
}

if [ "$PREFIX_EXISTS" -eq 1 ]; then
    for f in "$PREFIX"/neutron-*.conf "$PREFIX"/neutron-*.json "$PREFIX"/.wine-patches/env.conf; do
        [ -f "$f" ] && collect_stale "$f"
    done
fi
NSTALE="$(wc -l < "$STALE_TSV" 2>/dev/null | tr -d ' ' || echo 0)"
if [ "${NSTALE:-0}" -gt 0 ]; then
    add_check mount_drift warn 0 "prefix 配置里有 $NSTALE 条失效路径（详见 $STALE_TSV）→ 用 patch mount-drift-paths 改写"
    WARN_IDS+=("stale-paths")
else
    add_check mount_drift pass 0 "prefix 配置里没有失效的挂载路径"
fi

# ---------------------------------------------------------------- 7. Neutron prefix 完整性
if [ "$PREFIX_EXISTS" -eq 1 ] && wpa_is_neutron_prefix "$PREFIX"; then
    if [ -f "$PREFIX/neutron-env.conf" ]; then
        add_check neutron_env pass 0 "neutron-env.conf 存在（NEUTRON_* 门已固化到 prefix）"
    else
        add_check neutron_env warn 0 "缺 $PREFIX/neutron-env.conf：性能门只能靠命令行 --with/--without，升级易丢 → patch neutron-env-conf-create"
        WARN_IDS+=("neutron-env-conf-missing")
    fi
fi

# ---------------------------------------------------------------- 8. Vulkan 默认设备
if wpa_have vulkaninfo; then
    VK_SUM="$(vulkaninfo --summary 2>/dev/null || true)"
    VK_TYPES="$(printf '%s\n' "$VK_SUM" | sed -n 's/^[[:space:]]*deviceType[[:space:]]*=[[:space:]]*//p')"
    VK_FIRST="$(printf '%s' "$VK_TYPES" | head -1)"
    VK_NDISCRETE="$(printf '%s' "$VK_TYPES" | grep -c 'DISCRETE' 2>/dev/null || true)"
    [ -n "$VK_NDISCRETE" ] || VK_NDISCRETE=0
    if [ -z "$VK_FIRST" ]; then
        add_check vulkan undetermined 0 "vulkaninfo --summary 没有 deviceType 输出"
    else
        case "$VK_FIRST" in
            *DISCRETE*)
                add_check vulkan pass 0 "默认设备是独显" ;;
            *INTEGRATED*)
                if [ "$VK_NDISCRETE" -gt 0 ]; then
                    add_check vulkan warn 0 "默认设备是核显，但系统里有独显 → 重负载软件会明显变慢（patch prefer-discrete-gpu）"
                    WARN_IDS+=("vulkan-default-integrated")
                else
                    add_check vulkan pass 0 "只有核显（没有独显可选）"
                fi ;;
            *CPU*|*VIRTUAL*)
                add_check vulkan warn 0 "默认设备是软件/虚拟设备（llvmpipe/lavapipe）→ 3D 慢到不可用"
                WARN_IDS+=("software-rendering") ;;
            *)
                add_check vulkan undetermined 0 "deviceType=$VK_FIRST 无法归类" ;;
        esac
    fi
else
    add_check vulkan undetermined 0 "没装 vulkaninfo（装 vulkan-tools 才能判默认 GPU）"
fi

# ---------------------------------------------------------------- 9. ntsync / 会话 / 工具
if [ -e /dev/ntsync ]; then
    add_check ntsync pass 0 "/dev/ntsync 存在（线程密集软件明显更快）"
else
    add_check ntsync warn 0 "缺 /dev/ntsync：同步原语退化到 futex，线程密集软件会慢（内核模块/权限问题）"
    WARN_IDS+=("ntsync-missing")
fi

SESSION="${XDG_SESSION_TYPE:-unknown}"
[ -n "${WAYLAND_DISPLAY:-}" ] && SESSION="wayland"
add_check session pass 0 "$SESSION"
if [ "$SESSION" = "x11" ] && ! wpa_have xdotool; then
    add_check window_probe warn 0 "缺 xdotool：verify 的窗口项会被跳过（装 xdotool 才能自动验三按钮）"
    WARN_IDS+=("xdotool-missing")
fi

# ---------------------------------------------------------------- 9b. 挂载 noexec
if [ -n "$PDIR" ] && [ -d "$PDIR" ] && wpa_have findmnt; then
    MOPTS="$(findmnt -no OPTIONS --target "$PDIR" 2>/dev/null || true)"
    case ",$MOPTS," in
        *,noexec,*)
            add_check mount_noexec fail 1 "prefix 在 noexec 挂载点（$MOPTS）：Wine 无法执行 DLL/启动器 → 重挂 exec 或把 prefix 移到普通 ext4 路径" ;;
        ",,") add_check mount_noexec undetermined 0 "findmnt 读不到挂载选项" ;;
        *)  add_check mount_noexec pass 0 "挂载选项: $MOPTS" ;;
    esac
fi

# ---------------------------------------------------------------- 9c. 新 WoW64 与旧 win32 prefix
if [ "$PREFIX_EXISTS" -eq 1 ] && [ "$ARCH" = "win32" ]; then
    if [ -z "$(command -v wine64 2>/dev/null || true)" ]; then
        add_check wow64_prefix fail 1 "prefix 是 win32，但当前 Wine 没有 wine64（新 WoW64）：WINEARCH=win32 已不受支持 → 备份后重建 64 位 prefix 并重装（见 compatibility §3）"
    else
        add_check wow64_prefix warn 0 "prefix 是 win32，当前 Wine 仍有 wine64；升级到新 WoW64 后该 prefix 会失效，建议提前重建"
    fi
elif [ "$PREFIX_EXISTS" -eq 0 ] && [ "${WINEARCH:-}" = "win32" ]; then
    add_check wow64_prefix warn 0 "WINEARCH=win32：新 WoW64 不支持纯 32 位 prefix；64 位 prefix 可直接跑 32 位 PE"
else
    add_check wow64_prefix pass 0 "win64/未创建 prefix（新 WoW64 可直接跑 32 位 PE）"
fi

# ---------------------------------------------------------------- 9d. 32 位宿主运行库
has_32bit() {
    local pat="$1" d
    for d in \
        "${NEUTRON_LIB32_ROOT:-}/usr/lib32" \
        "$HOME/.local/share/neutron/lib32root/usr/lib32" \
        /mnt/data/winer/neutron-deploy/lib32root/usr/lib32 \
        /usr/lib32 /usr/lib/i386-linux-gnu /usr/lib32/wine
    do
        [ -n "$d" ] && [ -d "$d" ] || continue
        find "$d" -maxdepth 1 -name "$pat" -print -quit 2>/dev/null | grep -q . && return 0
    done
    return 1
}
MISSING32=()
has_32bit 'libgnutls.so*' || MISSING32+=("libgnutls（Arch: lib32-gnutls；Debian: libgnutls30:i386）")
has_32bit 'libpulse.so*'  || MISSING32+=("libpulse（Arch: lib32-libpulse；Debian: libpulse0:i386）")
if ! has_32bit 'libGL.so*' && ! has_32bit 'libGLX_mesa.so*' && ! has_32bit 'libEGL.so*'; then
    MISSING32+=("libGL/libEGL（Arch: lib32-mesa 或 lib32-nvidia-utils）")
fi
if [ "${#MISSING32[@]}" -eq 0 ]; then
    add_check lib32_runtime pass 0 "32 位 gnutls/pulse/GL 均在"
else
    add_check lib32_runtime warn 0 "缺 32 位运行库: $(printf '%s; ' "${MISSING32[@]}")→ HTTPS 登录/声音/32 位 3D 会失败"
fi

# ---------------------------------------------------------------- 9e. CJK 字体
if wpa_have fc-list; then
    NCN=$(fc-list :lang=zh 2>/dev/null | wc -l | tr -d ' ')
    if [ "${NCN:-0}" -eq 0 ]; then
        add_check cjk_fonts warn 0 "没有任何 CJK 字体（fc-list :lang=zh = 0）：中文会显示方框 → 装 noto-fonts-cjk / fonts-noto-cjk"
    else
        add_check cjk_fonts pass 0 "CJK 字体 $NCN 个"
    fi
else
    add_check cjk_fonts undetermined 0 "缺 fc-list（fontconfig），无法判断 CJK 字体"
fi

# ---------------------------------------------------------------- 10. 安装包速判
if [ -z "$INSTALLER" ]; then
    add_check installer undetermined 1 "未给 --installer：无法判断是否需要 32 位引导器与解包工具"
else
    if [ -d "$INSTALLER" ]; then
        add_check installer pass 1 "目录型离线包（无需解包；注意 products/<SAP>/application.json 的大小写）"
    else
        case "$(file -b "$INSTALLER" 2>/dev/null || true)" in
            *"PE32+"*)  add_check installer pass 1 "64 位 PE 安装器" ;;
            *"PE32"*)   add_check installer pass 1 "32 位 PE 安装器（走 32 位引导器路径，见 bit32）" ;;
            *"Nullsoft"*) add_check installer pass 1 "NSIS 安装器（7z 可解包）" ;;
            *"Inno Setup"*) add_check installer pass 1 "Inno Setup 安装器（innoextract 可解包）" ;;
            *"InstallShield"*) add_check installer pass 1 "InstallShield 安装器（7z 部分可解包）" ;;
            *"ISO 9660"*) add_check installer pass 1 "ISO 镜像（先挂载或用 7z 解包）" ;;
            *"MSI"*|*"Windows Installer"*) add_check installer pass 1 "MSI（msiextract 解包）" ;;
            *) add_check installer undetermined 1 "无法识别类型: $(file -b "$INSTALLER" 2>/dev/null | cut -c1-60 || true)" ;;
        esac
    fi
fi

# ---------------------------------------------------------------- verdict
VERDICT="go"
if [ "${#BLOCK_IDS[@]}" -gt 0 ]; then
    VERDICT="no-go"
elif [ "${#UND_IDS[@]}" -gt 0 ]; then
    VERDICT="undetermined"
fi

# ---------------------------------------------------------------- 输出
printf '\n  检查项:\n'
while IFS=$'\t' read -r id st crit msg; do
    [ -n "$id" ] || continue
    case "$st" in
        pass)         printf '    ✅ %-14s %s\n' "$id" "$msg" ;;
        fail)         printf '    ❌ %-14s %s\n' "$id" "$msg" ;;
        warn)         printf '    ⚠️  %-14s %s\n' "$id" "$msg" ;;
        undetermined) printf '    ❔ %-14s %s\n' "$id" "$msg" ;;
    esac
done < "$CHK_FILE"

if [ "${#WARN_IDS[@]}" -gt 0 ]; then
    printf '\n  警告（不阻断，但会掉性能/掉体验）:\n'
    declare -A _seen=()
    for w in "${WARN_IDS[@]}"; do
        [ -n "${_seen[$w]:-}" ] && continue
        _seen["$w"]=1
        printf '    · %s\n' "$w"
    done
    printf '    处理方式：scripts/patch.sh suggest --gate %s/gate.json\n' "$RUN_DIR"
fi

# ---------------------------------------------------------------- gate.json
python3 - "$RUN_DIR/gate.json" "$CHK_FILE" "$STALE_TSV" "$VERDICT" "$APP" "$PREFIX" "$INSTALLER" \
        "$WINE_BIN" "$WINE_VER" "$CUSTOM" "$ARCH" "$FS" "$FREE_GB" "$SESSION" "$(wpa_iso)" \
        "$NEUTRON_PREFIX" "$NEUTRON_ROOT" "$NEUTRON_WINE" "$(wpa_skill_version)" <<'PY' || { wpa_err "gate.json 写入失败"; exit 1; }
import json, os, sys
(path, chk, stale, verdict, app, prefix, installer, wine_bin, wine_ver,
 custom, arch, fs, free_gb, session, ts, neutron_prefix, neutron_root,
 neutron_wine, ver) = sys.argv[1:20]

checks = []
if os.path.exists(chk):
    for line in open(chk, encoding="utf-8"):
        parts = line.rstrip("\n").split("\t")
        if len(parts) != 4:
            continue
        checks.append({
            "id": parts[0], "status": parts[1],
            "critical": parts[2] == "1", "detail": parts[3],
        })

stale_paths = []
if os.path.exists(stale):
    for line in open(stale, encoding="utf-8"):
        parts = line.rstrip("\n").split("\t")
        if len(parts) != 3:
            continue
        stale_paths.append({"file": parts[0], "old": parts[1], "new": parts[2] or None})

warnings = [c["id"] for c in checks if c["status"] == "warn"]
blockers = [c["id"] for c in checks if c["status"] == "fail"]
undetermined = [c["id"] for c in checks if c["status"] == "undetermined" and c["critical"]]

data = {
    "schema": 1,
    "skill_version": ver,
    "checked_at": ts,
    "app": app,
    "prefix": prefix,
    "installer": installer,
    "verdict": verdict,
    "wine": {"bin": wine_bin, "version": wine_ver, "custom": custom == "1"},
    "neutron": {"prefix": neutron_prefix == "1", "root": neutron_root,
                 "runtime_wine": neutron_wine == "1"},
    "prefix_state": {"exists": os.path.isdir(prefix), "arch": arch, "fs": fs, "free_gb": free_gb},
    "session": session,
    "checks": checks,
    "warnings": warnings,
    "blockers": blockers,
    "undetermined": undetermined,
    "stale_paths": stale_paths,
}
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, path)
PY

printf '\n  判决: %s\n' "$VERDICT"
printf '  gate.json: %s/gate.json\n' "$RUN_DIR"

case "$VERDICT" in
go)
    wpa_next \
        "scripts/plan.sh --run-dir \"$RUN_DIR\" --app \"${APP:-<软件名>}\" --prefix \"$PREFIX\"${INSTALLER:+ --installer \"$INSTALLER\"}" \
        "references/preflight.md §3 报告解读 / §4 依赖→处置、scripts/match-case.py 点名的 references/cases/*.md" \
        "plan 退出码 3=资料不足 → 记进 decisions.md 后继续" \
        "跳过预检直接开装" ;;
undetermined)
    wpa_ask \
        "关键项无法判定：${UND_IDS[*]}（详见 $RUN_DIR/gate.json）" \
        "(1) 补齐缺失前提后重跑闸门；(2) 人工确认后继续（记进 decisions.md）；(3) 判定为不装" \
        "先补前提重跑——undetermined 多数是缺信息，不是缺能力" \
        "把 undetermined 当成 pass 直接开装，或当成 fail 直接放弃" ;;
no-go)
    wpa_next \
        "scripts/evolve.sh --run-dir \"$RUN_DIR\" --app \"${APP:-<软件名>}\" --status blocked（把这台机为什么装不上留档）" \
        "references/methodology.md §1.3 / §1.4（32 位与 prefix 兜底）、$RUN_DIR/gate.json 的 blockers" \
        "-" \
        "补 syswow64 硬试 / 换软件名重试同一个包 / 用绕过授权或 DRM 的手段继续" ;;
esac

[ "$JSON" -eq 1 ] && [ -f "$RUN_DIR/gate.json" ] && sed 's/^/    /' "$RUN_DIR/gate.json"

case "$VERDICT" in
    go) exit 0 ;;
    no-go) exit 1 ;;
    undetermined) exit 3 ;;
esac
exit 0
