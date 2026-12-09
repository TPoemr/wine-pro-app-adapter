#!/usr/bin/env bash
# wine-env-probe.sh —— 通用 Wine 环境探测
#
# 用途:
#   在动手装/配一个 Windows 专业软件之前, 一次性把「环境是否就绪」探测清楚,
#   输出结构化报告, 让 AI(或人)能直接判断缺什么、下一步该做什么。
#
# 用法:
#   wine-env-probe.sh [--prefix <path>] [--exe <path>] [--runtime <ver>]
#                     [--neutron-root <path>] [--quiet]
#
#   也可用环境变量:
#     WINEPREFIX          prefix 路径          (--prefix 优先)
#     WINE_EXE            目标 exe 路径        (--exe 优先)
#     NEUTRON_WINE_VERSION  Neutron 运行时版本号 (如 11.10-240)
#     NEUTRON_ROOT        Neutron 部署根目录
#
# 参数说明:
#   --prefix <path>        wine prefix 目录 (默认 $WINEPREFIX, 再默认 ~/.wine)
#   --exe <path>           目标 exe (可以是绝对路径, 也可以是相对 prefix 的
#                          drive_c 的路径; 相对路径会自动拼 $prefix/drive_c/)
#   --runtime <ver>        指定 Neutron wine 运行时版本, 不指定就自动发现
#   --neutron-root <path>  指定 Neutron 部署根, 不指定就自动发现
#   --quiet                只输出结论行, 不输出探测过程
#
# 输出:
#   一段 KEY=VALUE + 中文说明的报告, 末尾给「就绪 / 未就绪」结论和缺失项清单。
#   退出码: 0 = 就绪; 1 = 有阻断性缺失; 2 = 参数错误。
#
# ------------------------------------------------------------------
# 为什么要单独探测 (踩过的坑)
# ------------------------------------------------------------------
#   1) Neutron 的「用户数据目录」和「运行时目录」经常不在一处:
#      prefix 在 ~/.local/share/neutron/prefixes/<app>, 而 wine 运行时在
#      <部署根>/xdg/data/neutron/runtimes/neutron-wine-<ver>/bin。
#      部署根可能在**外置盘**上 (/run/media/<卷标>/winer/neutron-deploy),
#      没挂载就报"找不到 wine", 但真实原因是盘没插。
#   2) 32 位侧需要 lib32root/usr/lib32 里的 libfreetype.so。缺了 wine 会报
#      非常误导的 "cannot find the FreeType font library", 让人以为是字体问题。
#   3) prefix 架构要从 system.reg 的 `#arch` 行读, 不能靠目录名猜。
#   4) wineserver 是**长驻**进程, 它继承的是它自己被启动时的环境 —— 它的
#      locale 决定了经它启动的程序的界面语言。探测它比看当前 shell 的 LANG 有用。
#   5) wineserver 被 `wineserver -k` 杀掉后, /tmp/.wine-<uid>/server-*/ 会残留
#      没有 socket 的空目录, 下次启动会去连死掉的 socket -> "应用打不开"。
#
# ------------------------------------------------------------------
# 关于 set -e
# ------------------------------------------------------------------
# 本脚本**故意不用** `set -e`。本项目踩过这个坑: `set -e` + `pgrep`(无匹配
# 返回 1) 会让脚本**静默退出**, 表现为"没有任何输出"。探测脚本必须尽量
# 多地输出信息, 所以用 `set -uo pipefail`, 所有可能非零的命令都写成 `if`
# 或加 `|| true`。

set -uo pipefail

# ------------------------------------------------------------------
# 参数解析
# ------------------------------------------------------------------
prefix="${WINEPREFIX:-}"
exe="${WINE_EXE:-}"
runtime_ver="${NEUTRON_WINE_VERSION:-}"
neutron_root_arg="${NEUTRON_ROOT:-}"
quiet=0

usage() {
    sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --prefix)       prefix="${2:-}"; shift 2 2>/dev/null || shift ;;
        --exe)          exe="${2:-}"; shift 2 2>/dev/null || shift ;;
        --runtime)      runtime_ver="${2:-}"; shift 2 2>/dev/null || shift ;;
        --neutron-root) neutron_root_arg="${2:-}"; shift 2 2>/dev/null || shift ;;
        --quiet)        quiet=1; shift ;;
        -h|--help)      usage; exit 0 ;;
        *) echo "未知参数: $1" >&2; echo "用 --help 看用法" >&2; exit 2 ;;
    esac
done

prefix="${prefix:-$HOME/.wine}"

# ★ --quiet 承诺"只输出结论行" ★
#   所以 kv / say / 段落分隔的空行全部受 quiet 控制 (原来 kv 无条件 echo,
#   导致 --quiet 仍然输出 8 节详情)。结论与阻断项在末尾单独输出, 不受影响。
say() { [ "$quiet" -eq 1 ] || echo "$@"; }
kv()  { [ "$quiet" -eq 1 ] || echo "  $1 = $2"; }

say "════════════════════════════════════════════════════════"
say " Wine 环境探测"
say "════════════════════════════════════════════════════════"
say ""

blockers=()   # 阻断性缺失
warnings=()   # 非阻断但要留意

# ------------------------------------------------------------------
# 1. wine / wineserver 二进制
# ------------------------------------------------------------------
# 探测顺序 (越靠前越优先):
#   a) 显式 --neutron-root / NEUTRON_ROOT
#   b) 标准 Neutron 用户数据目录 ~/.local/share/neutron
#   c) 外部盘 /run/media/*/winer/neutron-deploy 与 /media/*/winer/neutron-deploy
#   d) 家目录 ~/winer/neutron-deploy
#   e) 全盘 find 兜底
#   f) 系统标准 wine (command -v wine)
#   g) winetricks 自带的 wine (winetricks 会在 ~/.cache/winetricks 或
#      /usr/lib/winetricks 附近放一份, 也可能装在 /opt/wine-*)

_has_runtime() {
    local dir="${1:-}/xdg/data/neutron/runtimes"
    [ -n "${1:-}" ] && [ -d "$dir" ] || return 1
    compgen -G "$dir/neutron-wine*" >/dev/null
}

_find_neutron_root() {
    local c
    if _has_runtime "${neutron_root_arg:-}"; then echo "$neutron_root_arg"; return; fi
    for c in "$HOME/.local/share/neutron" "$HOME/.local/share/neutron/neutron-deploy"; do
        if _has_runtime "$c"; then echo "$c"; return; fi
    done
    for c in /run/media/*/winer/neutron-deploy /media/*/winer/neutron-deploy \
             /run/media/*/neutron-deploy /media/*/neutron-deploy; do
        if _has_runtime "$c"; then echo "$c"; return; fi
    done
    for c in "$HOME/winer/neutron-deploy" "$HOME/neutron-deploy"; do
        if _has_runtime "$c"; then echo "$c"; return; fi
    done
    c=$(find /run/media /media "$HOME" -maxdepth 6 -type d -name neutron-deploy 2>/dev/null | head -1 || true)
    if [ -n "$c" ] && _has_runtime "$c"; then echo "$c"; return; fi
    echo ""
}

say "--- 1. wine 运行时 ---"
neutron_root="$(_find_neutron_root)"
if [ -z "$neutron_root" ]; then
    # 外部盘没挂载时给一条明确的提示
    if ls -d /run/media/*/winer 2>/dev/null | head -1 >/dev/null 2>&1; then
        : # 有 winer 目录但没有 runtimes, 继续往下找
    fi
fi

winebin=""
wine_src=""
if [ -n "$neutron_root" ]; then
    if [ -z "$runtime_ver" ]; then
        # 版本号里带短横线 (如 11.10-240) —— 用前缀剥离而不是正则截数字
        runtime_ver=$(find "$neutron_root/xdg/data/neutron/runtimes" \
                      -maxdepth 1 -mindepth 1 -type d -name 'neutron-wine-*' \
                      -printf '%f\n' 2>/dev/null \
                      | sort -V | head -1 | sed 's/^neutron-wine-//' || true)
    fi
    for cand in \
        "$neutron_root/xdg/data/neutron/runtimes/neutron-wine-$runtime_ver/bin" \
        "$neutron_root/runtime/neutron-wine-$runtime_ver/bin" \
        "$neutron_root/../neutron-deploy/xdg/data/neutron/runtimes/neutron-wine-$runtime_ver/bin"
    do
        if [ -x "$cand/wine" ]; then winebin="$cand"; wine_src="neutron"; break; fi
    done
    if [ -z "$winebin" ]; then
        w=$(find "$neutron_root" -maxdepth 7 -type f -path "*neutron-wine*/bin/wine" 2>/dev/null | head -1 || true)
        if [ -n "$w" ]; then winebin="$(dirname "$w")"; wine_src="neutron(find)"; fi
    fi
fi

if [ -z "$winebin" ]; then
    w=$(command -v wine 2>/dev/null || true)
    if [ -n "$w" ]; then winebin="$(dirname "$w")"; wine_src="system PATH"; fi
fi

if [ -z "$winebin" ]; then
    # winetricks 自带 / 独立安装的 wine
    for cand in "$HOME/.cache/winetricks"/*/bin /opt/wine*/bin /usr/lib/winetricks/*/bin; do
        if [ -x "$cand/wine" ]; then winebin="$cand"; wine_src="winetricks/opt"; break; fi
    done
fi

if [ -z "$winebin" ]; then
    w=$(find /opt /usr/local /run/media /media -maxdepth 6 -type f -name wine -perm -u+x 2>/dev/null | head -1 || true)
    if [ -n "$w" ]; then winebin="$(dirname "$w")"; wine_src="find 兜底"; fi
fi

kv "Neutron 部署根" "${neutron_root:-(未找到)}"
kv "Neutron 运行时版本" "${runtime_ver:-(未找到)}"
if [ -n "$winebin" ]; then
    kv "wine 路径" "$winebin/wine"
    kv "wine 来源" "$wine_src"
    if [ -x "$winebin/wineserver" ]; then
        kv "wineserver 路径" "$winebin/wineserver"
    else
        kv "wineserver 路径" "(缺失: $winebin/wineserver 不存在)"
        warnings+=("wineserver 不在 wine 同目录, 可能启动失败")
    fi
    wv=$("$winebin/wine" --version 2>/dev/null | head -1 || true)
    kv "wine --version" "${wv:-(无法执行, 可能缺依赖)}"

    # ★ 多套 Wine 共存检测 ★
    #   同一台机器上可能同时有 Neutron 定制 Wine（外部盘）与系统 Wine（/usr/bin/wine）。
    #   ★ 不要按「定制版 / 系统版」贴能力标签 ★ —— 标签会骗人：
    #     本项目实测一套 Neutron 运行时**带** lib/wine/i386-unix（真 32 位 loader），
    #     而一套 wow64 构建的 /usr/bin/wine 却一个 32 位进程都起不来。
    #     32 位能力只能实测（probe-32bit.sh），不能靠发行方式推断。
    other_wine=""
    for cand in $(command -v wine 2>/dev/null || true) /usr/bin/wine /usr/local/bin/wine; do
        [ -n "$cand" ] && [ -x "$cand" ] || continue
        [ "$(dirname "$cand")" = "$winebin" ] && continue
        other_wine="$cand"
        break
    done
    if [ -n "$other_wine" ]; then
        ow_ver=$("$other_wine" --version 2>/dev/null | head -1 || true)
        kv "另一套 Wine" "$other_wine  (${ow_ver:-版本未知})"
        if [ "$wine_src" != "system PATH" ] && [ "$wine_src" != "find 兜底" ]; then
            warnings+=("本机存在两套 Wine：当前用 $winebin，另一套在 $other_wine。")
            warnings+=("32 位能力**不要按「定制版 / 系统版」猜**，两套各自实测：")
            warnings+=("    scripts/probe-32bit.sh --wine <wine 路径> --prefix <已初始化的 prefix>")
        fi
    fi
    # ★ 32 位能力：静态清单 + 实跑判决 ★
    #   静态清单（i386-windows / i386-unix / wow64.dll）只能说明「文件在不在」，
    #   **不能**说明「能不能跑」。实测反例：i386 PE 1103 个、wow64.dll 齐全、
    #   prefix 的 syswow64 有 881 个条目 —— 32 位进程照样静默挂死、零日志。
    #   所以判决权交给 probe-32bit.sh：真跑一个 32 位 cmd.exe，三态输出。
    n32=$(find "$winebin/../lib/wine/i386-windows" -maxdepth 1 -type f 2>/dev/null | wc -l)
    has_iunix="无"; [ -d "$winebin/../lib/wine/i386-unix" ] && has_iunix="有"
    has_wow64="无"; [ -f "$winebin/../lib/wine/x86_64-windows/wow64.dll" ] && has_wow64="有"
    kv "32 位文件" "i386 PE ${n32} 个 / i386-unix ${has_iunix} / wow64.dll ${has_wow64}（仅供参考）"

    here="$(cd "$(dirname "$0")" && pwd)"
    if [ -x "$here/probe-32bit.sh" ]; then
        # 注意：probe 用的是本探针要用的那套 wine，不是 PATH 里那套
        if [ "$quiet" -eq 1 ]; then
            "$here/probe-32bit.sh" --wine "$winebin/wine" --prefix "$prefix" --quiet >>/dev/null 2>&1
            p32_rc=$?
        else
            p32_out=$("$here/probe-32bit.sh" --wine "$winebin/wine" --prefix "$prefix" 2>&1)
            p32_rc=$?
        fi
        case "$p32_rc" in
            0) kv "32 位实跑" "✅ 可运行（实测跑通）" ;;
            1) kv "32 位实跑" "❌ 不可运行（有明确报错，见 probe-32bit.sh 输出）"
               warnings+=("此 Wine 的 32 位路径有明确报错 —— 32 位安装器（Adobe CC Set-up.exe 等）装不了。") ;;
            2) kv "32 位实跑" "⏳ 挂死（超时无任何输出）★ 最迷惑的一种"
               warnings+=("★ 32 位进程静默挂死：没有任何报错、看起来像「卡在初始化」。")
               warnings+=("  典型受影响场景：Adobe CC 的 32 位 Set-up.exe、旧版 InstallShield、部分 ODIS 安装器。")
               warnings+=("  **不要**试图补 syswow64 文件绕开 —— 挂死在 loader 层，补文件无效。")
               warnings+=("  先看同一份输出里 wineserver 那行：它也挂 → 宿主/服务层问题；它正常 → loader 层问题。")
               warnings+=("  排查顺序见 references/methodology.md §1.3.2「零输出挂死三分类」。") ;;
            3) kv "32 位实跑" "❓ 无法判定（缺已初始化的 prefix / syswow64）"
               warnings+=("32 位能力未能实测 —— 先按 references/methodology.md §1.4 准备一个可用的 prefix。") ;;
            *) kv "32 位实跑" "❓ 未知退出码 $p32_rc" ;;
        esac
        # 非 quiet 模式下，失败时把探针原始输出打出来，否则用户只看到
        # “见 probe-32bit.sh 输出”却根本看不到那份输出。
        if [ "$quiet" -eq 0 ] && [ "${p32_rc:-0}" -ne 0 ] && [ -n "${p32_out:-}" ]; then
            say ""
            say "  ── probe-32bit.sh 原始输出 ──"
            printf '%s\n' "$p32_out" | sed 's/^/  /'
        fi
    else
        kv "32 位实跑" "(probe-32bit.sh 不在同目录，跳过实跑)"
        warnings+=("未做 32 位实跑探测 —— 判断 32 位能力必须实测，别信 i386 PE 文件数量。")
    fi
else
    kv "wine 路径" "(未找到)"
    blockers+=("找不到 wine 可执行文件 (检查 NEUTRON_ROOT / 外部盘是否挂载 / PATH)")
fi
say ""

# ------------------------------------------------------------------
# 2. prefix 路径与架构
# ------------------------------------------------------------------
# 架构必须读 system.reg 里的 `#arch=win64` / `#arch=win32` —— 目录名猜不出来。
say "--- 2. prefix ---"
kv "prefix 路径" "$prefix"
# ★ 一应用一 prefix 提醒 (只提示, 不影响就绪判断) ★
#   默认 ~/.wine 是 wine 的公共 prefix, 多装几个专业软件后 DLL/注册表/字体
#   会互相污染, 且 WINEARCH 在 prefix 创建时就固定了 —— 混装不同架构的软件
#   根本做不到。专业软件应为每个应用建独立 prefix。
if [ "$prefix" = "$HOME/.wine" ]; then
    say "  ⚠️  探测的是默认 prefix (~/.wine) —— 专业软件应使用独立 prefix"
    say "      (一应用一 prefix: 避免 DLL/注册表互相污染; WINEARCH 创建后不可改)"
    warnings+=("当前是默认 ~/.wine prefix —— 专业软件应使用独立 prefix, 避免 DLL/注册表互相污染 (WINEARCH 在 prefix 创建时确定且不可改)")
fi
if [ -d "$prefix" ]; then
    kv "prefix 存在" "是"
    if [ -f "$prefix/system.reg" ]; then
        arch=$(grep -m1 '^#arch' "$prefix/system.reg" 2>/dev/null | cut -d= -f2- || true)
        kv "prefix 架构" "${arch:-(system.reg 里没有 #arch 行)}"
        if [ -z "$arch" ]; then
            warnings+=("system.reg 缺 #arch 行, prefix 可能未初始化完成")
        fi
    else
        kv "prefix 架构" "(system.reg 不存在, prefix 未初始化)"
        blockers+=("prefix 未初始化: 缺 $prefix/system.reg")
    fi
    for scope in system32 syswow64; do
        if [ -d "$prefix/drive_c/windows/$scope" ]; then
            n=$(ls "$prefix/drive_c/windows/$scope" 2>/dev/null | wc -l || true)
            kv "drive_c/windows/$scope" "存在 ($n 个条目)"
        else
            kv "drive_c/windows/$scope" "(不存在)"
        fi
    done
    if [ -L "$prefix/dosdevices/c:" ] || [ -e "$prefix/dosdevices/c:" ]; then
        kv "dosdevices/c:" "$(readlink "$prefix/dosdevices/c:" 2>/dev/null || echo '存在')"
    else
        kv "dosdevices/c:" "(缺失)"
        warnings+=("缺 dosdevices/c: 符号链接, wine 可能无法访问 C 盘")
    fi
    # prefix 是否在外部盘上(影响启动速度与挂载依赖)
    case "$prefix" in
        /run/media/*|/media/*) kv "prefix 位置" "外部盘 (必须先挂载)" ;;
        *) kv "prefix 位置" "本地盘" ;;
    esac
else
    kv "prefix 存在" "否"
    blockers+=("prefix 目录不存在: $prefix")
fi
say ""

# ------------------------------------------------------------------
# 3. 32 位库目录 (lib32root)
# ------------------------------------------------------------------
# 判据: 找 libfreetype.so。缺了 wine 会报非常误导的
# "cannot find the FreeType font library", 让人以为是字体问题。
say "--- 3. 32 位库 (lib32root) ---"
lib32=""
for cand in \
    "${neutron_root:-/nonexistent}/lib32root/usr/lib32" \
    "${neutron_root:-/nonexistent}/../neutron-deploy/lib32root/usr/lib32" \
    "${neutron_root:-/nonexistent}/lib32root/usr/lib" \
    "$HOME/.local/share/neutron/lib32root/usr/lib32" \
    /run/media/*/winer/neutron-deploy/lib32root/usr/lib32 \
    /media/*/winer/neutron-deploy/lib32root/usr/lib32 \
    /usr/lib32 /usr/lib/i386-linux-gnu
do
    if [ -f "$cand/libfreetype.so" ] || [ -f "$cand/libfreetype.so.6" ]; then
        lib32="$cand"; break
    fi
done
if [ -n "$lib32" ]; then
    kv "lib32 目录" "$lib32"
    kv "libfreetype.so" "存在"
else
    kv "lib32 目录" "(未找到含 libfreetype.so 的 32 位库目录)"
    warnings+=("缺 32 位 libfreetype —— wine 会报 'cannot find the FreeType font library'(误导!)")
fi
say ""

# ------------------------------------------------------------------
# 4. 目标 exe
# ------------------------------------------------------------------
say "--- 4. 目标 exe ---"
if [ -n "$exe" ]; then
    # 相对路径按 prefix 的 drive_c 解析
    case "$exe" in
        /*) exe_abs="$exe" ;;
        *)  exe_abs="$prefix/drive_c/$exe" ;;
    esac
    kv "exe 原始值" "$exe"
    kv "exe 解析后" "$exe_abs"
    if [ -f "$exe_abs" ]; then
        kv "exe 存在" "是"
        kv "exe 大小" "$(du -h "$exe_abs" 2>/dev/null | cut -f1 || echo '?')"
        kv "exe 所在目录" "$(dirname "$exe_abs")"
    else
        kv "exe 存在" "否"
        blockers+=("目标 exe 不存在: $exe_abs")
    fi
else
    kv "exe" "(未指定 —— 用 --exe 或 WINE_EXE 传入)"
    warnings+=("未指定目标 exe, 无法校验程序是否已安装")
fi
say ""

# ------------------------------------------------------------------
# 5. 显示会话类型
# ------------------------------------------------------------------
# 关键知识: Neutron 的 patched wine 有原生 Wayland 驱动 (winewayland), 源码注释:
#   "every graphics fix so far lives in winewayland"
#   "X11 support is experimental"
#   apply_session_display() 在 wayland 模式下会 **pop 掉 DISPLAY**, 只留
#   WAYLAND_DISPLAY, 并把 prefix 的 HKCU\Software\Wine\Drivers 的 Graphics
#   写成 "wayland"。自写启动器必须按同一规则对齐, 否则和 Neutron 自己的
#   启动路径环境不一致。
say "--- 5. 显示会话 ---"
sess="${XDG_SESSION_TYPE:-}"
kv "XDG_SESSION_TYPE" "${sess:-(未设置)}"
kv "WAYLAND_DISPLAY" "${WAYLAND_DISPLAY:-(未设置)}"
kv "DISPLAY" "${DISPLAY:-(未设置)}"
if [ "$sess" = "wayland" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
    graph_mode="wayland"
    kv "判定图形后端" "Wayland —— 必须 unset DISPLAY, 只留 WAYLAND_DISPLAY"
else
    graph_mode="x11"
    kv "判定图形后端" "X11 —— 需要 DISPLAY (默认 :0)"
    if [ -z "${DISPLAY:-}" ]; then
        warnings+=("X11 会话但 DISPLAY 未设置")
    fi
fi
# prefix 里记录的 Graphics 驱动
if [ -f "$prefix/user.reg" ]; then
    reg_gfx=$(grep -a -m1 '"Graphics"=' "$prefix/user.reg" 2>/dev/null | tr -d '\r' || true)
    kv "user.reg Graphics" "${reg_gfx:-(未记录)}"
    if [ -n "$reg_gfx" ] && ! echo "$reg_gfx" | grep -qi "$graph_mode"; then
        warnings+=("user.reg 记录的 Graphics 与当前会话类型($graph_mode)不一致")
    fi
fi
# Wayland 下确认 wayland socket 真的在
if [ "$graph_mode" = "wayland" ]; then
    wd="${WAYLAND_DISPLAY:-wayland-0}"
    if [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/$wd" ]; then
        kv "Wayland socket" "存在 (${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/$wd)"
    else
        kv "Wayland socket" "(未找到 $wd)"
        warnings+=("Wayland socket 不可见, 图形可能初始化失败")
    fi
fi
say ""

# ------------------------------------------------------------------
# 6. wineserver 进程与它的 locale
# ------------------------------------------------------------------
# 关键知识: wine 的界面/程序 locale 由 **wineserver** 的环境决定 —— wineserver
# 是长驻的, 它继承的是它自己被启动时的环境。如果那个 wineserver 是在英文
# locale 下起来的, 经由它启动的程序(含 COM/automation)就会是英文界面。
#
# ★ 这里只检测并提示, 绝不自动 `wineserver -k` ★
#   wineserver -k 会杀掉该 prefix 下的**所有**进程(包括刚启动的应用),
#   并可能留下陈旧 socket 导致之后启动失败 —— 本项目因此打不开过。
say "--- 6. wineserver 进程 ---"
ws_pids=$(pgrep -x wineserver 2>/dev/null || true)
if [ -n "$ws_pids" ]; then
    kv "wineserver 进程" "$(echo "$ws_pids" | tr '\n' ' ')"
    ws_pid=$(echo "$ws_pids" | head -1)
    if [ -r "/proc/$ws_pid/environ" ]; then
        # ★ P2 修复：按优先级 LC_ALL > LC_CTYPE > LANG 取值 ★
        # 原实现用 grep -m1，environ 顺序不定，可能读到 LANG=C 而忽略 LC_ALL=zh_CN
        ws_env=$(tr '\0' '\n' < "/proc/$ws_pid/environ" 2>/dev/null || true)
        ws_lang=$(printf '%s\n' "$ws_env" | grep -m1 '^LC_ALL=' | cut -d= -f2- || true)
        [ -n "$ws_lang" ] || ws_lang=$(printf '%s\n' "$ws_env" | grep -m1 '^LC_CTYPE=' | cut -d= -f2- || true)
        [ -n "$ws_lang" ] || ws_lang=$(printf '%s\n' "$ws_env" | grep -m1 '^LANG=' | cut -d= -f2- || true)
        kv "wineserver locale" "${ws_lang:-(未设置)}"
        if [ -n "$ws_lang" ] && ! echo "$ws_lang" | grep -qiE 'zh|chinese'; then
            warnings+=("wineserver 的 locale 是 '$ws_lang' (非中文) —— 应用界面会是英文。"
                       "需要中文界面时: 关掉应用后手动跑 wineserver -k, 再用中文 locale 重启")
        fi
    else
        kv "wineserver locale" "(读不到 /proc/$ws_pid/environ, 权限不足)"
    fi
    ws_prefix=$(tr '\0' '\n' < "/proc/$ws_pid/environ" 2>/dev/null \
                | grep -m1 '^WINEPREFIX=' | cut -d= -f2- || true)
    kv "wineserver 的 WINEPREFIX" "${ws_prefix:-(未设置)}"
    if [ -n "$ws_prefix" ] && [ "$ws_prefix" != "$prefix" ]; then
        warnings+=("存活的 wineserver 属于另一个 prefix ($ws_prefix), "
                   "本次启动会拉起新的 wineserver; 确认不会互相干扰")
    fi
else
    kv "wineserver 进程" "(无 —— 首次启动会新建)"
fi
say ""

# ------------------------------------------------------------------
# 7. 陈旧 wineserver socket
# ------------------------------------------------------------------
# 关键知识: wineserver 被 `wineserver -k` 杀掉后, /tmp/.wine-<uid>/server-*/
# 目录会残留。下次启动时 wine 会去连这个死掉的 socket, 表现为**应用打不开**。
# 只报告「没有 socket 文件」的目录 —— 有 socket 说明 wineserver 还活着。
say "--- 7. 陈旧 socket ---"
sockdir="/tmp/.wine-$(id -u)"
if [ -d "$sockdir" ]; then
    stale=0
    alive=0
    for d in "$sockdir"/server-*; do
        [ -d "$d" ] || continue
        if [ -S "$d/socket" ]; then
            alive=$((alive+1))
        else
            stale=$((stale+1))
            kv "陈旧目录" "$(basename "$d")  (无 socket -> 下次启动会去连死 socket)"
        fi
    done
    kv "有 socket 的目录" "$alive 个 (wineserver 存活, 不能动)"
    kv "陈旧目录" "$stale 个"
    if [ "$stale" -gt 0 ]; then
        warnings+=("有 $stale 个陈旧 wineserver 目录, 建议在**未运行任何 wine 程序**时"
                   "删除: rm -rf $sockdir/server-<无socket的>")
    fi
else
    kv "socket 目录" "(不存在, 正常)"
fi
say ""

# ------------------------------------------------------------------
# 8. 其他辅助信息
# ------------------------------------------------------------------
say "--- 8. 其他 ---"
kv "当前 shell LANG" "${LANG:-(未设置)}"
kv "当前 shell LC_ALL" "${LC_ALL:-(未设置)}"
kv "CPU 核数" "$(nproc 2>/dev/null || echo '?')"
if [ -r /proc/meminfo ]; then
    mem=$(awk '/^MemTotal:/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo 2>/dev/null || true)
    kv "总内存" "${mem:-?}"
fi
if command -v systemd-run >/dev/null 2>&1; then
    if systemd-run --user --scope --quiet true >/dev/null 2>&1; then
        kv "systemd user scope" "可用 (可用 systemd-run --user --scope -p MemoryMax=... 限内存)"
    else
        kv "systemd user scope" "不可用 (无法用 scope 限制内存)"
        warnings+=("systemd user scope 不可用, 内存保护会失效")
    fi
else
    kv "systemd user scope" "(systemd-run 未安装)"
fi
if command -v unshare >/dev/null 2>&1; then
    if unshare -Ur -m true 2>/dev/null; then
        kv "unshare -Ur -m" "可用 (可用 wine-nobus 规避 D-Bus 死锁)"
    else
        kv "unshare -Ur -m" "不可用 (wine-nobus 会退回普通方式, D-Bus 死锁风险)"
        warnings+=("用户命名空间不可用, wine-nobus 只能退回普通方式")
    fi
else
    kv "unshare -Ur -m" "(unshare 未安装)"
fi
for tool in cabextract curl python3 winetricks; do
    if command -v "$tool" >/dev/null 2>&1; then
        kv "$tool" "$(command -v "$tool")"
    else
        kv "$tool" "(未安装)"
    fi
done
say ""

# ------------------------------------------------------------------
# 结论
# ------------------------------------------------------------------
echo "════════════════════════════════════════════════════════"
if [ "${#blockers[@]}" -eq 0 ]; then
    echo " 结论: ✅ 环境就绪 (可进入适配流程)"
else
    echo " 结论: ❌ 环境未就绪 (有 ${#blockers[@]} 项阻断性缺失)"
fi
echo "════════════════════════════════════════════════════════"
if [ "${#blockers[@]}" -gt 0 ]; then
    echo
    echo " 阻断项 (必须先解决):"
    for b in "${blockers[@]}"; do echo "   ✗ $b"; done
fi
if [ "${#warnings[@]}" -gt 0 ]; then
    say ""
    say " 提示项 (不一定阻断, 但要留意):"
    for w in "${warnings[@]}"; do say "   · $w"; done
fi
say ""
say " 关键环境变量 (可直接复制给启动器):"
say "   WINEPREFIX=\"$prefix\""
[ -n "$winebin" ] && say "   WINESERVER=\"$winebin/wineserver\""
[ -n "$winebin" ] && say "   PATH=\"$winebin:\$PATH\""
[ -n "$lib32" ]   && say "   LD_LIBRARY_PATH=\"$lib32\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}\""
[ "$graph_mode" = "wayland" ] && say "   # Wayland: unset DISPLAY; export WAYLAND_DISPLAY=\"${WAYLAND_DISPLAY:-wayland-0}\""
[ "$graph_mode" = "x11" ]     && say "   export DISPLAY=\"${DISPLAY:-:0}\""
say ""

[ "${#blockers[@]}" -eq 0 ] || exit 1

echo
echo "== NEXT =="
echo "下一步 : scripts/gate.sh --prefix \"${prefix:-<prefix>}\" --run-dir <run-dir>"
echo "该读   : references/agent-protocol.md §1 三态判定"
echo "若失败 : 按上面的阻断项逐条补前提；无法判定项列成待人工清单"
echo "禁止   : 把 undetermined 写成 pass / 反复试错代替判定"

exit 0
