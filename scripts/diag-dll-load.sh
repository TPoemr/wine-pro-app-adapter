#!/usr/bin/env bash
# diag-dll-load.sh —— 记录目标程序启动时每个 DLL 被加载了几次
#
# 用途:
#   用 WINEDEBUG=+loaddll 启动目标 exe, 把 wine 的 loader 日志落盘, 然后统计:
#     · 每个 DLL 被加载的次数 (>1 次 = 反复初始化, 是 OOM 的直接原因)
#     · import_dll 失败总数 + TOP 缺失库 (定位"哪个 DLL 找不到")
#     · 前 40 次加载的时间线 (看加载顺序有没有异常循环)
#
# 用法:
#   diag-dll-load.sh --prefix <path> --exe <path 或相对 drive_c 的路径>
#   diag-dll-load.sh --prefix P --exe E --exe-dir <程序目录> --timeout 60
#   diag-dll-load.sh --prefix P --exe E --winedebug '+loaddll,+module'
#
# 参数说明:
#   --prefix <path>     wine prefix (默认 $WINEPREFIX, 再默认 ~/.wine)
#   --exe <path>        目标 exe。绝对路径直接用; 相对路径会拼 $prefix/drive_c/
#                       (默认 $WINE_EXE)
#   --exe-dir <path>    cd 到这个目录再启动 exe (程序常依赖同目录的 DLL/资源)。
#                       不指定就用 exe 所在目录。
#   --timeout <秒>      最多等这么久让程序自己撞上内存上限/退出 (默认 40)
#   --winedebug <str>   WINEDEBUG 值 (默认 +loaddll)
#   --out <dir>         日志输出目录 (默认 ~/.local/state/wine-diag)
#   --no-nobus          不用 wine-nobus 包装 (调试用)
#
# 退出码: 0 正常完成; 1 环境缺失或日志为空; 2 参数错误
#
# ------------------------------------------------------------------
# 为什么需要 (实测背景, 保留原文)
# ------------------------------------------------------------------
# 内存探针显示:
#     · 单一 [anon] 映射从 99 MiB 线性长到 5720 MiB (约 850 MiB/秒)
#     · DLL:vcruntime140_1.dll 的 Rss 从 1.2 涨到 47.6 MiB
#       (探针按文件名聚合, 所以这说明它被**反复加载**, 每次一个新 VMA)
#     · 每轮都出现新的一批 DLL: Outl.dll / OStrings.dll / mfc140u.dll /
#       opencv_videoio.dll / opencv_core.dll / crypt32.dll
# => 强烈指向「某个子系统被反复初始化」。
#    WINEDEBUG=+loaddll 会打印每次加载, 数一下次数即可确认。
#
# ------------------------------------------------------------------
# ★ 关键注意事项 ★
# ------------------------------------------------------------------
#   [1] WINEDLLOVERRIDES 必须与正式启动器保持一致!
#       之前这里写死 "mscoree,mshtml=" 会覆盖启动器的设置, 导致追踪到的
#       现象与实际启动不符(踩过一次)。本脚本默认沿用调用方环境里的值,
#       没设才用 mscoree=n,mshtml=b。
#   [2] Wayland 会话下**不要设 DISPLAY** —— 与启动器保持一致。
#   [3] 日志会非常大 (+loaddll 很啰嗦), 一次启动可能上百 MB。
#   [4] 多进程会写同一个日志文件, 输出会互相穿插。日志行前缀里有 pid
#       (WINEDEBUG 加 +pid 或看行首), 本脚本会按 PID 分组给提示。
#       注意: +pid 是 wine 自己的 channel, 默认不在 +loaddll 里,
#       需要显式加: --winedebug '+loaddll,+pid'
#
# ------------------------------------------------------------------
# 关于 set -e
# ------------------------------------------------------------------
# 本脚本**故意不用** `set -e`。本项目踩过这个坑: `set -e` + `pgrep`(无匹配
# 返回 1) 会让脚本**静默退出** —— 而"程序已经退出/被杀"正是本脚本的**正常**
# 结束条件, 用 set -e 的话脚本会在最关键的时刻自杀。
# 所以用 `set -uo pipefail`, 所有可能非零的命令都写成 `if` 或加 `|| true`。

set -uo pipefail

# ------------------------------------------------------------------
# 参数解析
# ------------------------------------------------------------------
prefix="${WINEPREFIX:-}"
exe="${WINE_EXE:-}"
exe_dir=""
timeout=40
winedebug="+loaddll"
out_dir="${WINE_DIAG_OUT:-$HOME/.local/state/wine-diag}"
use_nobus=1

while [ "$#" -gt 0 ]; do
    case "$1" in
        --prefix)   prefix="${2:-}"; shift 2 2>/dev/null || shift ;;
        --exe)      exe="${2:-}"; shift 2 2>/dev/null || shift ;;
        --exe-dir)  exe_dir="${2:-}"; shift 2 2>/dev/null || shift ;;
        --timeout)  timeout="${2:-40}"; shift 2 2>/dev/null || shift ;;
        --winedebug) winedebug="${2:-+loaddll}"; shift 2 2>/dev/null || shift ;;
        --out)      out_dir="${2:-}"; shift 2 2>/dev/null || shift ;;
        --no-nobus) use_nobus=0; shift ;;
        -h|--help)  sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "未知参数: $1" >&2; echo "用 --help 看用法" >&2; exit 2 ;;
    esac
done

prefix="${prefix:-$HOME/.wine}"

if [ -z "$exe" ]; then
    echo "❌ 必须用 --exe 指定目标 exe (或设 WINE_EXE)" >&2
    exit 2
fi

case "$exe" in
    /*) exe_abs="$exe" ;;
    *)  exe_abs="$prefix/drive_c/$exe" ;;
esac

if [ ! -f "$exe_abs" ]; then
    echo "❌ 找不到 exe: $exe_abs" >&2
    exit 1
fi
exe_name=$(basename "$exe_abs")
[ -z "$exe_dir" ] && exe_dir=$(dirname "$exe_abs")

mkdir -p "$out_dir" 2>/dev/null || true
trace="$out_dir/loaddll-$(date +%Y%m%d-%H%M%S).log"

# ------------------------------------------------------------------
# 找 wine
# ------------------------------------------------------------------
find_wine_bin() {
    local root cand w
    root="${NEUTRON_ROOT:-}"
    if [ -z "$root" ]; then
        for cand in "$HOME/.local/share/neutron" \
                    /run/media/*/winer/neutron-deploy /media/*/winer/neutron-deploy \
                    /run/media/*/neutron-deploy /media/*/neutron-deploy \
                    "$HOME/winer/neutron-deploy"; do
            if [ -d "$cand/xdg/data/neutron/runtimes" ]; then root="$cand"; break; fi
        done
    fi
    if [ -n "$root" ]; then
        local ver="${NEUTRON_WINE_VERSION:-}"
        if [ -z "$ver" ]; then
            ver=$(find "$root/xdg/data/neutron/runtimes" -maxdepth 1 -mindepth 1 -type d \
                  -name 'neutron-wine-*' -printf '%f\n' 2>/dev/null \
                  | sort -V | head -1 | sed 's/^neutron-wine-//' || true)
        fi
        cand="$root/xdg/data/neutron/runtimes/neutron-wine-$ver/bin"
        if [ -x "$cand/wine" ]; then echo "$cand"; return; fi
        w=$(find "$root" -maxdepth 7 -type f -path "*neutron-wine*/bin/wine" 2>/dev/null | head -1 || true)
        if [ -n "$w" ]; then dirname "$w"; return; fi
    fi
    w=$(command -v wine 2>/dev/null || true)
    if [ -n "$w" ]; then dirname "$w"; return; fi
    echo ""
}

winebin="$(find_wine_bin)"
if [ -z "$winebin" ] || [ ! -x "$winebin/wine" ]; then
    echo "❌ 找不到 wine 可执行文件。" >&2
    echo "   检查 NEUTRON_ROOT / 外部盘是否挂载 / PATH。" >&2
    echo "   可以先跑 wine-env-probe.sh 看环境。" >&2
    exit 1
fi

# 32 位库
lib32=""
for cand in \
    "${NEUTRON_ROOT:-/nonexistent}/lib32root/usr/lib32" \
    "$HOME/.local/share/neutron/lib32root/usr/lib32" \
    /run/media/*/winer/neutron-deploy/lib32root/usr/lib32 \
    /media/*/winer/neutron-deploy/lib32root/usr/lib32
do
    if [ -f "$cand/libfreetype.so" ] || [ -f "$cand/libfreetype.so.6" ]; then
        lib32="$cand"; break
    fi
done

# ------------------------------------------------------------------
# 环境
# ------------------------------------------------------------------
export WINEPREFIX="$prefix"
export WINEARCH=win64
export WINESERVER="$winebin/wineserver"
export PATH="$winebin:$PATH"
# ★ 与启动器保持一致: 不覆盖调用方已设的值 ★
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-mscoree=n,mshtml=b}"
[ -n "$lib32" ] && export LD_LIBRARY_PATH="$lib32${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export WINEDEBUG="$winedebug"

# Wayland 会话下不设 DISPLAY
if [ "${XDG_SESSION_TYPE:-}" = "wayland" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
    unset DISPLAY
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    graph_mode="wayland"
else
    export DISPLAY="${DISPLAY:-:0}"
    graph_mode="x11"
fi

echo "════════════════════════════════════════════════════════"
echo " DLL 加载追踪"
echo "════════════════════════════════════════════════════════"
echo "  prefix    : $prefix"
echo "  exe       : $exe_abs"
echo "  exe 目录  : $exe_dir"
echo "  wine      : $winebin/wine"
echo "  lib32     : ${lib32:-(未找到)}"
echo "  WINEDEBUG : $winedebug"
echo "  图形后端  : $graph_mode"
echo "  overrides : $WINEDLLOVERRIDES"
echo "  超时      : ${timeout}s"
echo "  日志      : $trace"
echo "  (程序可能在十几秒内被 OOM 杀掉, 属正常现象)"
echo

# ------------------------------------------------------------------
# 启动
# ------------------------------------------------------------------
if ! cd "$exe_dir" 2>/dev/null; then
    echo "❌ 进不去 exe 目录: $exe_dir" >&2
    exit 1
fi

script_dir=$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")
if [ "$use_nobus" -eq 1 ] && [ -x "$script_dir/wine-nobus.sh" ]; then
    runner=("$script_dir/wine-nobus.sh" "$winebin/wine")
elif [ "$use_nobus" -eq 1 ] && [ -x "$HOME/.local/bin/wine-nobus" ]; then
    runner=("$HOME/.local/bin/wine-nobus" "$winebin/wine")
else
    runner=("$winebin/wine")
fi

# 后台跑, 让它自己撞上内存上限 / 自然退出
# ★ 用记录的 PID 判存活，不用 pgrep -f "$exe_name" ★
#   后者会匹配到本脚本自身的命令行（含 --exe 路径），导致"进程已退出"永不成立、
#   必然空等满 timeout；且正则元字符未转义还会误匹配其它进程。
"${runner[@]}" "$exe_name" > "$trace" 2>&1 &
app_pid=$!

# 等它被杀掉或超时
i=0
while [ "$i" -lt "$timeout" ]; do
    if ! kill -0 "$app_pid" 2>/dev/null; then
        break
    fi
    sleep 1
    i=$((i+1))
done
if [ "$i" -ge "$timeout" ]; then
    echo "  ⏱  达到 ${timeout}s 超时 (程序仍在运行, 直接分析已有日志)"
    echo "  (提示: 卡死状态下可另外跑 diag-thread-stack.sh 抓线程等待点)"
    # 结束后台 wine，避免它继续写日志污染分析、也避免遗留进程
    if kill -0 "$app_pid" 2>/dev/null; then
        kill "$app_pid" 2>/dev/null || true
        sleep 1
        kill -9 "$app_pid" 2>/dev/null || true
    fi
fi
sleep 2

size=$(du -h "$trace" 2>/dev/null | cut -f1 || echo '?')
echo "  日志大小: $size"
echo

if [ ! -s "$trace" ]; then
    echo "❌ 日志为空 —— WINEDEBUG 可能没生效, 或 wine 根本没起来。"
    echo "   排查: wine-env-probe.sh --prefix \"$prefix\" --exe \"$exe_abs\""
    exit 1
fi

# ------------------------------------------------------------------
# 统计
# ------------------------------------------------------------------
# wine 的 loaddll 输出格式: 'Loaded L"<路径>" at <地址>: builtin'
RE='Loaded L"[^"]+\.dll" at [0-9a-f]+'

# ★ P2 修复：SKILL.md 阶段 5 验收第 1 项要求"模块数 ≥ 100"，这里给出量化判据 ★
mod_count=$(grep -a -o -E "$RE" "$trace" 2>/dev/null \
    | awk '{print $2}' | sort -u | grep -c . || true)
echo "=== 0. 模块数（去重 DLL 数，验收第 1 项）==="
echo "  模块数: ${mod_count:-0}  (判据 ≥ 100；约 40 说明卡在依赖加载)"
echo

echo "=== 1. 每个 DLL 被加载的次数 (前 30) ==="
grep -a -o -E "$RE" "$trace" 2>/dev/null \
    | awk '{print $2}' | sort | uniq -c | sort -rn | head -30 \
    | while read -r n f; do
        printf "  %5d 次  %s\n" "$n" "$(basename "$f" | tr -d '"')"
    done
echo

echo "=== 2. 被加载 >1 次的 DLL (反复初始化, 前 20) ==="
multi=$(grep -a -o -E "$RE" "$trace" 2>/dev/null \
    | awk '{print $2}' | sort | uniq -c | sort -rn | awk '$1>1' | head -20 || true)
if [ -n "$multi" ]; then
    echo "$multi" | while read -r n f; do
        printf "  ⚠️  %5d 次  %s\n" "$n" "$(basename "$f" | tr -d '"')"
    done
    echo
    echo "  ★ 同一个 DLL 被加载多次 = 某个子系统在**反复初始化**。"
    echo "    这直接解释了内存线性增长(每次加载都新建一个 VMA)。"
    echo "    通常的根因是它依赖的某个 DLL 加载失败 -> 上层不断重试。"
    echo "    看下面第 3 段的 import_dll 失败列表找那个缺失的库。"
else
    echo "  ✅ 没有 DLL 被加载超过 1 次 (loader 行为正常)"
fi
echo

echo "=== 3. import_dll 失败统计 (最重要) ==="
imp_total=$(grep -a -c "import_dll" "$trace" 2>/dev/null || true)
echo "  总数: ${imp_total:-0}"
if [ "${imp_total:-0}" -gt 0 ]; then
    echo
    echo "  缺失的库 TOP 10:"
    grep -a -o -E 'Library [^ ]+ \(which is needed by' "$trace" 2>/dev/null \
        | sed 's/Library //; s/ (which is needed by//' \
        | sort | uniq -c | sort -rn | head -10 \
        | sed 's/^/    /'
    echo
    echo "  ★ 解读:"
    echo "    · 名字是**大写**而 prefix 里只有小写 -> 用 fix-dll-case.sh 建大写硬链接"
    echo "    · 名字是 api-ms-win-crt-* / api-ms-win-core-* -> 用 install-ucrt-fwd.sh"
    echo "    · 名字完全不存在 -> 需要装对应的运行库 (winetricks / vcredist / .NET)"
    echo "    · 失败数极大(上千) -> 已经有级联失败, 先解决最上游那个库"
fi
echo

echo "=== 4. 时间线: 前 40 次加载 ==="
grep -a -o -E "$RE" "$trace" 2>/dev/null | head -40 \
    | awk '{print "  " $2}' | sed 's#.*[\\/]##; s/"//g'
echo

echo "=== 5. 多进程噪声提示 ==="
pids=$(grep -a -o -E '^[0-9a-f]{4}:' "$trace" 2>/dev/null | sort -u | head -20 || true)
npid=$(echo "$pids" | grep -c . 2>/dev/null || echo 0)
if [ "${npid:-0}" -gt 1 ]; then
    echo "  ⚠️  日志里出现 ${npid} 个不同的进程前缀 —— 多个 wine 进程在写同一个日志,"
    echo "      输出会互相穿插, 上面的计数会**偏高**。"
    echo "      需要精确按进程分组时, 用:  --winedebug '+loaddll,+pid'"
    echo "      然后按 pid 前缀 grep 分开统计。"
else
    echo "  日志里只有 1 个进程前缀 (或无前缀), 计数可信。"
fi
echo

echo "════════════════════════════════════════════════════════"
echo " 完整日志: $trace"
echo "════════════════════════════════════════════════════════"
echo
echo " 下一步:"
echo "   · 缺 api-ms-win-*  -> install-ucrt-fwd.sh --prefix \"$prefix\""
echo "   · 大小写不匹配      -> fix-dll-case.sh --prefix \"$prefix\" --apply"
echo "   · 程序卡死不退出    -> diag-thread-stack.sh --process \"$exe_name\""
echo "   · 按钮要点很多次    -> diag-window-click.sh --prefix \"$prefix\" --exe \"$exe_abs\""

echo
echo "== NEXT =="
echo "下一步 : 缺 api-ms-win-* → install-ucrt-fwd.sh；大小写 → fix-dll-case.sh；然后 verify-app.sh"
echo "该读   : references/diagnostics.md §6 OOM 诊断 / §7 DLL 加载日志判读"
echo "若失败 : 按 PID 分组重统计（--winedebug '+loaddll,+pid'），排除多进程噪声"
echo "禁止   : 只看总错误数就断定缺库 / 一次改多层"

exit 0
