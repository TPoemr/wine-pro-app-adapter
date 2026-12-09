#!/usr/bin/env bash
# new-app-launcher.sh —— 为一个新 Windows 专业软件生成完整启动器骨架
#
# 用途:
#   输出一份可直接用的 bash 启动器, 内含本项目实测出来的**五层适配关卡**:
#     关卡 1  环境探测        (wine / prefix / lib32 / exe 是否就绪)
#     关卡 2  DLL override    (只留 mscoree=n,mshtml=b —— 原因见生成物注释)
#     关卡 3  显示后端 + 图形栈 (Wayland/X11 分支; 不设 MESA_LOADER_DRIVER_OVERRIDE)
#     关卡 4  虚拟桌面        (默认开, 环境变量可关)
#     关卡 5  运行时保护      (wine-nobus 包装 + systemd scope 内存上限 + 日志落盘)
#   生成的脚本自带 `--check` 自检模式, 并保证通过 `bash -n` 语法检查。
#
# 用法:
#   new-app-launcher.sh --name <app> --prefix <path> --exe <相对路径>
#   new-app-launcher.sh --name myapp --prefix ~/.local/share/neutron/prefixes/myapp \
#                       --exe "Program Files/MyVendor/MyApp/bin/myapp.exe"
#   new-app-launcher.sh ... --vdesk 1600x1000 --mem-max 8G --out ~/bin/myapp
#
# 参数说明:
#   --name <app>        必需。应用名 (同时用作虚拟桌面名与日志目录名)
#   --prefix <path>     必需。wine prefix 路径
#   --exe <相对路径>    必需。相对 prefix 的 drive_c 的 exe 路径,
#                       例: "Program Files/Vendor/App/app.exe"
#   --vdesk <WxH>       虚拟桌面尺寸 (默认 1792x1120)
#                       ★ 不要设成和屏幕一样大 —— 见生成物里关卡 4 的注释
#   --mem-max <size>    systemd MemoryMax (默认 5G)
#   --arch <win64|win32> 生成物里 export 的 WINEARCH (默认 win64)
#                       ★ WINEARCH 在 prefix **创建时就确定且不可更改** —— 它只对
#                       新建 prefix 生效, 已有 prefix 必须与它的 #arch 一致。
#                       32 位老软件用 win32 prefix 更稳 (不需要 wow64 转换层)。
#   --out <路径>        输出文件路径 (默认 ~/.local/bin/<name>)
#   -h|--help           显示本注释
#
# 退出码: 0 成功; 2 参数错误; 1 生成失败或生成的脚本没过 bash -n
#
# ------------------------------------------------------------------
# 关于 set -e
# ------------------------------------------------------------------
# 本脚本**故意不用** `set -e`。本项目踩过这个坑: `set -e` + `pgrep`(无匹配
# 返回 1) / `grep -c`(0 匹配返回 1) / `find`(无结果返回 1) 会让脚本**静默
# 退出**, 表现为"什么都没发生也没有报错"。
# 所以用 `set -uo pipefail`, 所有可能非零的命令都写成 `if` 或加 `|| true`。
#
# 另外: 生成的启动器同样**不用** `set -e`, 原因写在生成物的注释里
# (踩过 `set -e` + pgrep 返回 1 导致脚本静默退出的坑)。

set -uo pipefail

# ------------------------------------------------------------------
# 参数解析
# ------------------------------------------------------------------
app=""
prefix=""
exe_rel=""
vdesk="1792x1120"
mem_max="5G"
arch="win64"
out=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        --name)    app="${2:-}"; shift 2 2>/dev/null || shift ;;
        --prefix)  prefix="${2:-}"; shift 2 2>/dev/null || shift ;;
        --exe)     exe_rel="${2:-}"; shift 2 2>/dev/null || shift ;;
        --vdesk)   vdesk="${2:-1792x1120}"; shift 2 2>/dev/null || shift ;;
        --mem-max) mem_max="${2:-5G}"; shift 2 2>/dev/null || shift ;;
        --arch)    arch="${2:-}"; shift 2 2>/dev/null || shift ;;
        --out)     out="${2:-}"; shift 2 2>/dev/null || shift ;;
        -h|--help) sed -n '2,34p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "未知参数: $1" >&2; echo "用 --help 看用法" >&2; exit 2 ;;
    esac
done

missing=()
[ -z "$app" ]     && missing+=("--name")
[ -z "$prefix" ]  && missing+=("--prefix")
[ -z "$exe_rel" ] && missing+=("--exe")
if [ "${#missing[@]}" -gt 0 ]; then
    echo "❌ 缺少必需参数: ${missing[*]}" >&2
    echo "   用 --help 看用法" >&2
    exit 2
fi

# 名字合法性: 只允许字母数字下划线短横线点 (要当文件名和虚拟桌面名用)
case "$app" in
    *[!A-Za-z0-9_.-]*)
        echo "❌ --name 只能含字母/数字/下划线/短横线/点 (实得: $app)" >&2
        exit 2 ;;
esac

# vdesk 格式
case "$vdesk" in
    *x*) : ;;
    *) echo "❌ --vdesk 格式应为 WxH, 例如 1792x1120 (实得: $vdesk)" >&2; exit 2 ;;
esac

# arch 只能是 win64 / win32 (WINEARCH 创建 prefix 时确定, 之后不可改)
case "$arch" in
    win64|win32) : ;;
    *) echo "❌ --arch 只能是 win64 或 win32 (实得: ${arch:-(空)})" >&2; exit 2 ;;
esac

# exe 必须是相对路径 (相对 drive_c)
case "$exe_rel" in
    /*) echo "❌ --exe 应是相对 prefix 的 drive_c 的路径, 不要以 / 开头 (实得: $exe_rel)" >&2; exit 2 ;;
esac

# 环境变量前缀: my-app -> MY_APP
app_upper=$(printf '%s' "$app" | tr 'a-z.-' 'A-Z__')
[ -z "$out" ] && out="$HOME/.local/bin/$app"

out_dir=$(dirname "$out")
if [ ! -d "$out_dir" ]; then
    if ! mkdir -p "$out_dir" 2>/dev/null; then
        echo "❌ 无法创建输出目录: $out_dir" >&2
        exit 1
    fi
fi

if [ -f "$out" ]; then
    echo "⚠️  $out 已存在, 将覆盖 (原文件备份为 ${out}.bak-$(date +%Y%m%d-%H%M%S))"
    cp -f "$out" "${out}.bak-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
fi

echo "════════════════════════════════════════════════════════"
echo " 生成启动器骨架"
echo "════════════════════════════════════════════════════════"
echo "  应用名     : $app"
echo "  prefix     : $prefix"
echo "  exe        : $exe_rel"
echo "  虚拟桌面   : $vdesk"
echo "  内存上限   : $mem_max"
echo "  架构       : $arch"
echo "  输出       : $out"
echo "  环境变量前缀: ${app_upper}_"
echo

# ------------------------------------------------------------------
# 模板 (用 quoted heredoc, 内部 $ / ` / \ 全部保持字面量)
# ------------------------------------------------------------------
template=$(cat <<'GENEOF'
#!/usr/bin/env bash
# @@APP@@ —— @@APP@@ 启动器 (由 new-app-launcher.sh 生成)
#
# 用法:
#   @@APP@@                    # 正常启动
#   @@APP@@ --check            # 只打印环境自检
#   @@APP@@ <任意参数>          # 透传给 exe
#
# 可用环境变量:
#   @@APP_UPPER@@_PREFIX       覆盖 prefix 路径
#   @@APP_UPPER@@_NO_VDESK=1   关掉虚拟桌面, 直接启动 exe
#   @@APP_UPPER@@_DESKTOP=WxH  改虚拟桌面尺寸 (默认 @@VDESK@@)
#   @@APP_UPPER@@_MEM_MAX=5G   改 systemd 内存上限
#   @@APP_UPPER@@_NO_MEM_LIMIT=1  关掉内存上限
#   @@APP_UPPER@@_NO_NOBUS=1   不用 wine-nobus 包装 (调试用)
#
# ------------------------------------------------------------------
# 这个启动器包含五层适配关卡, 每一层都是本项目实测踩出来的坑。
# 顺序不要乱改: 探测 -> override -> 显示/图形 -> 虚拟桌面 -> 运行时保护。
# ------------------------------------------------------------------
#
# ★ 关于 set -e ★
#   本脚本**故意不用** `set -e`。
#   本项目踩过这个坑: `set -e` + `pgrep`(无匹配时返回 1) 配合 pipefail,
#   会让**整个脚本静默退出** —— 表现为"应用打不开且没有任何日志"。
#   2026-12-07 就因此踩过一次: wineserver 刚被杀掉 -> pgrep 无匹配 -> 脚本自杀。
#   所以这里用 `set -uo pipefail`, 所有可能返回非零的命令都写成 `if` 或加
#   `|| true`。
set -uo pipefail

# ------------------------------------------------------------------
# 关卡 0: 基本变量
# ------------------------------------------------------------------
app_name="@@APP@@"

# ★ 生成时由 new-app-launcher.sh 用 printf %q 转义写入的字面量。
# 放在裸赋值位置（不在双引号内），保证含 $(...) / 反引号 / 空格 / 分号的
# 值在生成物里只是数据，不会被 shell 再次解释执行（见 P0 命令注入修复）。
__DEF_PREFIX=@@PREFIX_Q@@
__DEF_EXE=@@EXE_Q@@
__DEF_VDESK=@@VDESK_Q@@
__DEF_MEM_MAX=@@MEM_MAX_Q@@
__DEF_ARCH=@@ARCH_Q@@

prefix="${@@APP_UPPER@@_PREFIX:-$__DEF_PREFIX}"
exe_rel="$__DEF_EXE"

# Wine 运行时版本 (Neutron 的运行时目录名里带版本号, 如 11.10-240)
runtime_ver="${NEUTRON_WINE_VERSION:-}"

# ------------------------------------------------------------------
# 关卡 1: 环境探测
# ------------------------------------------------------------------
# 为什么要探测:
#   1) Neutron 的「用户数据目录」(prefix 放这) 和「运行时目录」经常不在一处,
#      运行时可能在**外置盘**上 (/run/media/<卷标>/winer/neutron-deploy),
#      没挂载就报"找不到 wine", 但真实原因是盘没插。
#   2) 32 位侧需要 lib32root/usr/lib32 里的 libfreetype.so。缺了 wine 会报
#      非常误导的 "cannot find the FreeType font library", 让人以为是字体问题。
#   3) prefix 是否初始化完成要看 system.reg 的 #arch 行。

# 找 Neutron 部署根 (必须是**含运行时**的那个目录)
_has_runtime() {
    [ -n "${1:-}" ] && [ -d "$1/xdg/data/neutron/runtimes" ] || return 1
    ls "$1/xdg/data/neutron/runtimes" 2>/dev/null | grep -q neutron-wine
}

_find_neutron_root() {
    local c
    if _has_runtime "${NEUTRON_ROOT:-}"; then echo "$NEUTRON_ROOT"; return; fi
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

neutron_root="$(_find_neutron_root)"

# 找 wine 的 bin 目录
winebin=""
if [ -n "$neutron_root" ]; then
    if [ -z "$runtime_ver" ]; then
        # 版本号里带短横线 (如 11.10-240) —— 用前缀剥离而不是正则截数字
        runtime_ver=$(ls "$neutron_root"/xdg/data/neutron/runtimes/ 2>/dev/null \
                      | grep '^neutron-wine-' | head -1 | sed 's/^neutron-wine-//' || true)
    fi
    for cand in \
        "$neutron_root/xdg/data/neutron/runtimes/neutron-wine-$runtime_ver/bin" \
        "$neutron_root/runtime/neutron-wine-$runtime_ver/bin" \
        "$neutron_root/../neutron-deploy/xdg/data/neutron/runtimes/neutron-wine-$runtime_ver/bin"
    do
        if [ -x "$cand/wine" ]; then winebin="$cand"; break; fi
    done
    if [ -z "$winebin" ]; then
        w=$(find "$neutron_root" -maxdepth 7 -type f -path "*neutron-wine*/bin/wine" 2>/dev/null | head -1 || true)
        if [ -n "$w" ]; then winebin=$(dirname "$w"); fi
    fi
fi
if [ -z "$winebin" ]; then
    w=$(command -v wine 2>/dev/null || true)
    if [ -n "$w" ]; then winebin=$(dirname "$w"); fi
fi

# 32 位库 (lib32root) —— 缺了 wine 会报 "cannot find the FreeType font library"
lib32=""
for cand in \
    "${neutron_root:-/nonexistent}/lib32root/usr/lib32" \
    "${neutron_root:-/nonexistent}/../neutron-deploy/lib32root/usr/lib32" \
    "$HOME/.local/share/neutron/lib32root/usr/lib32" \
    /run/media/*/winer/neutron-deploy/lib32root/usr/lib32 \
    /media/*/winer/neutron-deploy/lib32root/usr/lib32
do
    if [ -f "$cand/libfreetype.so" ] || [ -f "$cand/libfreetype.so.6" ]; then
        lib32="$cand"; break
    fi
done

exe="$prefix/drive_c/$exe_rel"
exe_dir=$(dirname "$exe")

# ---- --check 自检模式 ----
if [ "${1:-}" = "--check" ]; then
    echo "prefix   : $prefix"
    echo "exe      : $exe"
    echo "exe 目录 : $exe_dir"
    echo "wine     : ${winebin:-<未找到>}/wine"
    echo "lib32    : ${lib32:-<未找到>}"
    echo "运行时   : ${runtime_ver:-(未找到)}"
    echo
    if [ -f "$exe" ]; then echo "  ✅ exe 存在"; else echo "  ❌ exe 缺失"; fi
    if [ -n "$winebin" ] && [ -x "$winebin/wine" ]; then
        echo "  ✅ wine 运行时可用"
    else
        echo "  ❌ wine 运行时不可用 (外部盘未挂载? 或 NEUTRON_ROOT 没设?)"
    fi
    if [ -n "$lib32" ]; then echo "  ✅ 32 位库可用"; else echo "  ❌ 缺 32 位 libfreetype"; fi
    if [ -f "$prefix/system.reg" ]; then
        arch=$(grep -m1 '^#arch' "$prefix/system.reg" 2>/dev/null | cut -d= -f2- || true)
        echo "  ✅ prefix 已初始化 (arch=${arch:-未知})"
    else
        echo "  ❌ prefix 未初始化 (缺 system.reg)"
    fi
    echo
    echo "  显示会话 : XDG_SESSION_TYPE=${XDG_SESSION_TYPE:-(未设置)} WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-(未设置)} DISPLAY=${DISPLAY:-(未设置)}"
    echo "  虚拟桌面 : $([ "${@@APP_UPPER@@_NO_VDESK:-0}" = "1" ] && echo '关' || echo "开(${@@APP_UPPER@@_DESKTOP:-$__DEF_VDESK})")"
    echo "  内存上限 : $([ -n "${@@APP_UPPER@@_NO_MEM_LIMIT:-}" ] && echo '关' || echo "${@@APP_UPPER@@_MEM_MAX:-$__DEF_MEM_MAX}")"
    echo
    echo "  建议先跑: wine-env-probe.sh --prefix \"$prefix\" --exe \"$exe_rel\""
    exit 0
fi

if [ ! -f "$exe" ]; then
    echo "找不到 $exe" >&2
    echo "请先装好程序, 或用 @@APP_UPPER@@_PREFIX 指定正确的 prefix。" >&2
    exit 1
fi
if [ -z "$winebin" ] || [ ! -x "$winebin/wine" ]; then
    echo "找不到 wine 运行时。" >&2
    echo "如果它装在外部盘上, 请先挂载该盘; 或设置 NEUTRON_ROOT。" >&2
    exit 1
fi

export WINEPREFIX="$prefix"
# ★ WINEARCH 在 prefix **创建时就确定且不可更改** —— 这里只能与 prefix 的
#   #arch 一致; 改了也不会重建已有 prefix 的架构。
export WINEARCH="$__DEF_ARCH"
export WINEDEBUG="${WINEDEBUG:--all}"
export WINESERVER="$winebin/wineserver"
export PATH="$winebin:$PATH"

# ------------------------------------------------------------------
# 关卡 2: DLL override
# ------------------------------------------------------------------
# ★ 只留 mscoree=n,mshtml=b, 不要在这里加 VC++ 的 override ★
#
# 为什么:
#   1) WINEDLLOVERRIDES 里每个 DLL 的取值是 n / b / n,b:
#        n    只用 native
#        b    只用 builtin
#        n,b  逗号分隔的**加载顺序** (先试 native, 失败再试 builtin)
#      写 "nb" 是**非法**的 —— 没有这种单字符组合。
#      不同 DLL 之间用分号分隔; 空值 (dll=) 表示禁用该 override。
#      "native,builtin" 这种写法只在**注册表**的 DllOverrides 里有效。
#   2) 实测: env 里带 vcruntime140=n / msvcp140=n 会让程序**更早死**
#      (模块 34、存活否), 而只写 mscoree=n 时能加载 41 个模块并存活 25 秒。
#   => VC++ 的 override 全部交给 user.reg 的 DllOverrides
#      (由 install-ucrt-fwd.sh 写入), env 这里只留必要的两项。
#
#   mscoree 必须 n: .NET 4.8 是 Neutron 装进 prefix 的微软真品, 不能用 wine 的 stub。
#   mshtml 必须 b: 用 wine 的 builtin, 微软的 IE 组件在 wine 下跑不起来。
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-mscoree=n,mshtml=b}"

# ------------------------------------------------------------------
# wineserver 的 locale (只检测, 绝不自动杀)
# ------------------------------------------------------------------
# wine 的界面/程序 locale 由 **wineserver** 的环境决定 —— wineserver 是长驻的,
# 它继承的是**它自己被启动时**的环境。如果那个 wineserver 是在英文 locale
# 下起来的, 经由它启动的程序(含 COM/automation)就会是英文界面。
#
# ★ 这里只**检测并提示**, 绝不自动 `wineserver -k` ★
#   wineserver -k 会杀掉该 prefix 下的**所有**进程(包括刚启动的程序),
#   并可能留下陈旧 socket 导致之后启动失败 —— 本项目因此打不开过。
#   需要重启 wineserver 时, 请在**没开程序**的时候手动跑。
#
# ★ 注意 || true ★
#   顶部是 `set -uo pipefail` (没用 set -e), 但 pgrep 无匹配返回 1 时若后面
#   跟着管道仍可能出问题, 所以统一加 || true。
ws_pid=$(pgrep -x wineserver 2>/dev/null | head -1 || true)
if [ -n "$ws_pid" ] && [ -r "/proc/$ws_pid/environ" ]; then
    ws_lang=$(tr '\0' '\n' < "/proc/$ws_pid/environ" 2>/dev/null \
              | grep -m1 -E '^(LC_ALL|LC_CTYPE|LANG)=' | cut -d= -f2- || true)
    if [ -n "$ws_lang" ] && ! echo "$ws_lang" | grep -qiE 'zh|chinese'; then
        echo "  ⚠️  wineserver 的 locale 是 '$ws_lang' (非中文) —— 界面会是英文。" >&2
        echo "      需要中文界面: 关掉程序后手动跑 wineserver -k, 再用中文 locale 重启。" >&2
    fi
fi
# 只在变量未设置时才给默认值, 避免覆盖用户已有的 locale 设置
export LC_ALL="${LC_ALL:-${LANG:-}}"
export LANG="${LANG:-}"

# ------------------------------------------------------------------
# 清理陈旧 wineserver socket
# ------------------------------------------------------------------
# wineserver 被 `wineserver -k` 杀掉后, /tmp/.wine-<uid>/server-*/ 目录会残留。
# 下次启动时 wine 会去连这个死掉的 socket, 表现为**应用打不开**。
# 只删"没有 socket 文件"的目录 —— 有 socket 说明 wineserver 还活着, 不能动。
# ★ 只检测并告警，绝不自动 rm ★
# 与 wine-env-probe.sh §7 保持一致：并发启动时 wineserver 可能已建目录但
# 尚未建 socket，自动删除会破坏正在启动的 prefix。请在确认无 wine 程序
# 运行时手动删除告警里的目录。
if [ -d "/tmp/.wine-$(id -u)" ]; then
    for d in "/tmp/.wine-$(id -u)"/server-*; do
        [ -d "$d" ] || continue
        if [ ! -S "$d/socket" ]; then
            echo "  ⚠️  陈旧 wineserver 目录: $d" >&2
            echo "     若确认无 wine 程序在运行，可手动: rm -rf \"$d\"" >&2
        fi
    done
fi

# ------------------------------------------------------------------
# 关卡 3: 显示后端 + 图形栈
# ------------------------------------------------------------------
# ---- 3a. Wayland / X11 分支 ----
# 必须跟 Neutron 的 apply_session_display() 一致:
#   Neutron 的 patched wine 有原生 Wayland 驱动 (winewayland), 源码注释:
#     "every graphics fix so far lives in winewayland"
#     "X11 support is experimental"
#   apply_session_display() 在 wayland 模式下 **pop 掉 DISPLAY**, 只留
#   WAYLAND_DISPLAY; 并把 prefix 的 HKCU\Software\Wine\Drivers 的 Graphics
#   值写成 "wayland"。
#   自写启动器必须按同一规则对齐, 否则与 Neutron 自己的启动路径环境不一致。
if [ "${XDG_SESSION_TYPE:-}" = "wayland" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
    unset DISPLAY
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    graph_mode="wayland"
else
    export DISPLAY="${DISPLAY:-:0}"
    graph_mode="x11"
fi

# Wayland 窗口 app_id —— 任务栏/停靠栏图标归属。
# Neutron 的 winewayland.drv 用 NEUTRON_WAYLAND_APP_ID 设置窗口的 Wayland
# app_id (wayland_init_process_name); GNOME 靠这个 id 把运行中的窗口匹配回
# 对应的 .desktop 条目, 从而决定任务栏图标和分组。
# 必须与 .desktop 的 Icon= / StartupWMClass= 三者一致 (= desktop 文件名)。
# 不覆盖调用方显式传入的值。
export NEUTRON_WAYLAND_APP_ID="${NEUTRON_WAYLAND_APP_ID:-neutron-@@APP@@-@@APP@@}"

# ---- 3b. 图形栈: 什么都不设, 让 mesa 自己选驱动 ----
# ★★ 两次踩坑的完整因果链 ★★
#
# 【第一版】设了 MESA_LOADER_DRIVER_OVERRIDE=radeon
#   mesa 26 早就没有 radeon (GL 1.4 老驱动) -> 必然失败。
#
# 【第二版】改设 MESA_LOADER_DRIVER_OVERRIDE=iris —— 仍然失败, 但错误变了:
#       MESA: warning: Driver does not support the 0x1638 PCI ID.
#       MESA-EGL: warning: egl: failed to create dri2 screen
#   0x1638 = AMD Cezanne (集显, 1002:1638, amdgpu 驱动)。
#   **iris 是现代 gallium 驱动, 不支持 Vega/GCN 架构**; Vega 归 radeonsi 管。
#   (mesa 26 的 radeonsi_drv_video.so 里能查到 vega10/vega12/carrizo/raven,
#    证明 radeonsi 支持 Vega, iris 不支持)
#   => 强制 iris 等于强制一个不认识这块卡的驱动, dri2 screen 必然创建失败。
#
# 【正确做法】什么都不设, 让 mesa 自己按设备选驱动:
#   mesa 会为 AMD 卡选 radeonsi (支持 Vega), 一切正常。
#
# 关于 NVIDIA: 若本机是**按需加载** (modprobe.d 里 blacklist nvidia*), 默认不加载,
# 要用脚本才加载。所以 EGL 枚举时 NVIDIA 设备探测失败是**正常现象** ——
# 靠 mesa 回落即可, 不需要特别处理。
unset MESA_LOADER_DRIVER_OVERRIDE
unset LIBGL_DRIVERS_PATH
export __GLX_VENDOR_LIBRARY_NAME="${__GLX_VENDOR_LIBRARY_NAME:-mesa}"
# 明确不要软件渲染 —— llvmpipe 跑 3D 会慢到不可用
export LIBGL_ALWAYS_SOFTWARE="${LIBGL_ALWAYS_SOFTWARE:-0}"

if [ -n "$lib32" ]; then
    export LD_LIBRARY_PATH="$lib32${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi

# ------------------------------------------------------------------
# 关卡 4: 虚拟桌面
# ------------------------------------------------------------------
# ★ 默认开启。为什么要虚拟桌面 ★
#
#   专业软件常是【自绘标题栏】应用: 它自己画标题栏, 但最小化/最大化/关闭
#   那三个按钮靠 Windows DWM 绘制, wine 画不出来。
#   直接 wine app.exe 时: 满屏靠 Neutron FRAME_FIT 撑满 + 合成器套框才有按钮;
#   一旦窗口化就没有三按钮, 且满屏<->还原切换会触发 winewayland 的
#   calc_winpos 把 client 矩形算错 (右/下各超出 window 212px) ->
#   建两张尺寸矛盾的 surface (2432x1536 与 1920x1152) ->
#   wine 每 32ms 反复刷两张 -> 主线程自旋 (voluntary_ctxt_switches=110682)
#   -> 画面不全 + 输入/退出无响应。
#
#   解法: 用 wine 虚拟桌面 (explorer /desktop=...) 启动 —— wine 自己扮演
#   窗口管理器画真窗框 + 三按钮, 绕开 DWM 依赖, 不再触发那个还原 bug。
#
# ★ 虚拟桌面**不要**铺满整个显示器 ★
#   实测: 虚拟桌面与屏幕一样大 (1920x1200) 时, 在 2560x1600 的屏幕上它被
#   合成器拉满/贴近右边缘, 鼠标落到 Wine 坐标 x=1919 时命中的是
#   【标题栏 caption】而不是还原按钮:
#       WM_SYSCOMMAND f012  = SC_MOVE + HTCAPTION  -> 只是拖动标题栏, 不还原
#       要点很多次, 偶尔有一次落到按钮上才出现 f120 = SC_RESTORE
#   把虚拟桌面改成比屏幕小一圈, 三按钮就落在屏幕内部, 一次点击即可命中。
#   用 diag-window-click.sh 可以量化验证 f012 / f120 的次数。
vd_size="${@@APP_UPPER@@_DESKTOP:-$__DEF_VDESK}"
if [ "${@@APP_UPPER@@_NO_VDESK:-0}" = "1" ]; then
    vd_mode="off(直接启动)"
    vd_args=()
else
    vd_mode="on(${vd_size})"
    vd_args=(explorer "/desktop=$app_name,${vd_size}")
fi

# 可选: 关掉 FRAME_FIT 重定位 (当虚拟桌面也不管用时)
#   让窗口以真实大小显示, "还原/最大化"按钮即恢复正常语义,
#   不再触发错误的 client 计算。
if [ "${@@APP_UPPER@@_NO_FRAME_FIT:-0}" = "1" ]; then
    export NEUTRON_FRAME_FIT=0
    export NEUTRON_SESSION_FIT=0
    export NEUTRON_MAX_CROP=0
    export NEUTRON_MAXKEEP_FIX=0
    export NEUTRON_MAX_SHORT=0
fi

# ------------------------------------------------------------------
# 关卡 5: 运行时保护
# ------------------------------------------------------------------
# ---- 5a. 日志落盘 ----
# 从桌面图标启动时 stderr 没人看得到, 落到文件里下次好查。
log_dir="${XDG_STATE_HOME:-$HOME/.local/state}/wine-@@APP@@"
mkdir -p "$log_dir" 2>/dev/null || true
log_file="$log_dir/@@APP@@-$(date +%Y%m%d-%H%M%S).log"

{
    echo "===== $(date '+%F %T') @@APP@@ 启动"
    echo "  prefix          : $prefix"
    echo "  exe             : $exe"
    echo "  wine            : $winebin/wine"
    echo "  显示驱动        : $graph_mode  (DISPLAY=${DISPLAY:-(已清除)} WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-(无)})"
    echo "  虚拟桌面        : $vd_mode"
    echo "  EGL vendor files: ${__EGL_VENDOR_LIBRARY_FILENAMES:-(system default)}"
    echo "  MESA driver     : ${MESA_LOADER_DRIVER_OVERRIDE:-(autodetect)}"
    echo "  overrides       : $WINEDLLOVERRIDES"
    echo "  核数            : $(nproc 2>/dev/null || echo '?')"
    echo "  MemoryMax       : ${@@APP_UPPER@@_MEM_MAX:-$__DEF_MEM_MAX}"
    echo "  ---"
} >> "$log_file" 2>/dev/null || true

if ! cd "$exe_dir" 2>/dev/null; then
    echo "进不去 exe 目录: $exe_dir" >&2
    exit 1
fi

# ---- 5b. wine-nobus 包装 ----
# 规避 mountmgr.sys 与宿主 udisks2 的 D-Bus 系统总线信号线程**锁反转死锁**:
#   主线程持 device_section 处理 MOUNTMGR IOCTL, udisks2 线程收 D-Bus 属性
#   变更信号, 两者互等 -> prefix 启动事件永不置位 -> 卡在「正在初始化」。
#   wine-nobus 用 unshare -Ur -m + tmpfs 遮住 /run/dbus 来规避。
#   ★ 必须把 wine-nobus 包在 scope 里面, 否则死锁依旧 ★
nobus=""
if [ "${@@APP_UPPER@@_NO_NOBUS:-0}" != "1" ]; then
    script_dir=$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")
    for cand in "$script_dir/wine-nobus.sh" \
                "$HOME/.local/bin/wine-nobus.sh" \
                "$HOME/.local/bin/wine-nobus"; do
        if [ -x "$cand" ]; then nobus="$cand"; break; fi
    done
    # ★ 找不到就裸跑 = 第 5 层保护**静默失效**, 必须告警 ★
    #   (卡在「正在初始化」时, 没有这条警告会让人以为是别的问题)
    if [ -z "$nobus" ]; then
        echo "⚠️ 未找到 wine-nobus.sh，第 5 层 D-Bus 死锁保护未生效" >&2
        echo "    期望位置: $script_dir/wine-nobus.sh 或 ~/.local/bin/wine-nobus.sh" >&2
    fi
fi

if [ -n "$nobus" ]; then
    runner=("$nobus" "$winebin/wine" "${vd_args[@]}" "$(basename "$exe")")
else
    runner=("$winebin/wine" "${vd_args[@]}" "$(basename "$exe")")
fi

# ---- 5c. systemd scope 内存上限 ----
# 内存保护: 加上 systemd 内存上限, 让程序自己 OOM 退出, 而不是把桌面拖垮。
#
# ★ 先探测 systemd user bus 是否可用 —— 不能用「应用退出码」来判断 ★
#   因为应用被 OOM 杀掉时退出码也是非 0, 会被误当成 systemd-run 起不来,
#   从而在**没有内存保护**的情况下把程序再跑一遍 (实测踩过)。
mem_max="${@@APP_UPPER@@_MEM_MAX:-$__DEF_MEM_MAX}"
used_limit="无"
use_scope=0

if command -v systemd-run >/dev/null 2>&1 && [ -z "${@@APP_UPPER@@_NO_MEM_LIMIT:-}" ]; then
    if systemd-run --user --scope --quiet true >/dev/null 2>&1; then
        use_scope=1
    else
        echo "[$app_name] systemd user scope 不可用, 不设内存上限" >> "$log_file" 2>/dev/null || true
    fi
fi

if [ "$use_scope" -eq 1 ]; then
    # --scope 把整个进程组放进 transient scope, 内存上限对其内部所有进程生效。
    used_limit="$mem_max"
    systemd-run --user --scope -p "MemoryMax=$mem_max" -p "MemorySwapMax=0" \
        "${runner[@]}" "$@" >> "$log_file" 2>&1
    rc=$?
else
    "${runner[@]}" "$@" >> "$log_file" 2>&1
    rc=$?
fi

echo "退出码: $rc  (内存上限: $used_limit, 日志: $log_file)"
exit $rc
GENEOF
)

if [ -z "$template" ]; then
    echo "❌ 模板为空 (heredoc 读取失败)" >&2
    exit 1
fi

# ------------------------------------------------------------------
# 替换占位符 (用 bash 字符串替换, 不用 sed —— 避免 / 和 & 的转义地狱)
#
# ★ P0 命令注入修复 ★
# 数据类参数一律先经 printf %q 转义，再填入模板里的裸赋值位置 (@@XXX_Q@@)，
# 使 $() / 反引号 / 空格 / 引号 / 分号在生成物中只是字面数据，不会被 shell 执行。
# 模板里残留的 @@XXX@@ 仅出现在注释/提示文本中，保留原值便于阅读。
# 另外拒绝含 @@ 的值，防止参数内容充当占位符造成交叉注入。
# ------------------------------------------------------------------
for check_val in "$app" "$prefix" "$exe_rel" "$vdesk" "$mem_max" "$arch"; do
    case "$check_val" in
        *@@*)
            echo "❌ 参数值不能包含 '@@'（占位符保留序列）: $check_val" >&2
            exit 2 ;;
    esac
done

# app / app_upper / arch 有严格白名单，转义后仍是纯字面量；其余按原样转义。
q_app=$(printf '%q' "$app")
q_app_upper=$(printf '%q' "$app_upper")
q_prefix=$(printf '%q' "$prefix")
q_exe=$(printf '%q' "$exe_rel")
q_vdesk=$(printf '%q' "$vdesk")
q_mem_max=$(printf '%q' "$mem_max")
q_arch=$(printf '%q' "$arch")

content="$template"
# 先替换 _Q 系列（执行位，转义后的字面量）
content="${content//@@APP_Q@@/$q_app}"
content="${content//@@APP_UPPER_Q@@/$q_app_upper}"
content="${content//@@PREFIX_Q@@/$q_prefix}"
content="${content//@@EXE_Q@@/$q_exe}"
content="${content//@@VDESK_Q@@/$q_vdesk}"
content="${content//@@MEM_MAX_Q@@/$q_mem_max}"
content="${content//@@ARCH_Q@@/$q_arch}"
# 再替换普通占位符（仅注释/提示文本，保留可读性）
content="${content//@@APP@@/$app}"
content="${content//@@APP_UPPER@@/$app_upper}"
content="${content//@@PREFIX@@/$prefix}"
content="${content//@@EXE@@/$exe_rel}"
content="${content//@@VDESK@@/$vdesk}"
content="${content//@@MEM_MAX@@/$mem_max}"
content="${content//@@ARCH@@/$arch}"

# 检查是否还有未替换的占位符
if printf '%s' "$content" | grep -q '@@[A-Z_]*@@'; then
    echo "⚠️  生成的脚本里还有未替换的占位符:"
    printf '%s' "$content" | grep -o '@@[A-Z_]*@@' | sort -u | sed 's/^/    /'
fi

# ------------------------------------------------------------------
# 写出 + 语法检查
# ------------------------------------------------------------------
if ! printf '%s\n' "$content" > "$out" 2>/dev/null; then
    echo "❌ 写入失败: $out" >&2
    exit 1
fi

echo "=== bash -n 语法检查 ==="
if bash -n "$out" 2>&1; then
    echo "  ✅ 语法检查通过"
else
    echo "  ❌ 语法检查失败 (见上)" >&2
    exit 1
fi

if chmod +x "$out" 2>/dev/null; then
    echo "  ✅ 已加可执行权限"
else
    echo "  ⚠️  chmod +x 失败, 请手动执行: chmod +x \"$out\""
fi

echo
echo "════════════════════════════════════════════════════════"
echo " ✅ 启动器已生成: $out"
echo "════════════════════════════════════════════════════════"
echo "  行数: $(wc -l < "$out")"
echo
echo " 下一步:"
echo "   1) 自检:  $out --check"
echo "   2) 环境:  wine-env-probe.sh --prefix \"$prefix\" --exe \"$exe_rel\""
echo "   3) 装 wine-nobus (第 5 层 D-Bus 保护, 找不到会静默失效):"
echo "        cp \"$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")/wine-nobus.sh\" \"\$HOME/.local/bin/\" && chmod +x \"\$HOME/.local/bin/wine-nobus.sh\""
echo "        (或把它放到 $out 同目录)"
echo "   4) 补 UCRT 转发器(若日志有 import_dll 失败):"
echo "        install-ucrt-fwd.sh --prefix \"$prefix\""
echo "   5) 修大小写(若日志有大写 DLL 找不到):"
echo "        fix-dll-case.sh --prefix \"$prefix\" --apply"
echo "   6) 启动:  $out"
echo
echo " ★ 生成的启动器里有五层关卡的完整注释, 排障前先读一遍 ★"

echo
echo "== NEXT =="
echo "下一步 : scripts/verify-app.sh --prefix \"$prefix\" --exe <exe> --run-dir <run-dir>"
echo "该读   : references/acceptance.md §自动项 / §人工项"
echo "若失败 : 先看启动器日志；app_id/图标问题见 references/vendor-adobe.md §6.7"
echo "禁止   : 只看启动器退出 0 就宣布能用 / 在定制 prefix 上 wineboot -u"

exit 0

