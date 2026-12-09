#!/usr/bin/env bash
# probe-32bit.sh —— 32 位能力「实跑」探针
#
# 用途:
#   判定「这套 Wine 到底能不能跑 32 位程序」。**只做实测，不做推断**。
#
#   为什么需要它: 判断 32 位能力时最容易被文件清单骗到 ——
#     · i386-windows/ 有 1103 个 PE、wow64.dll 齐全，看起来"支持 32 位"
#     · prefix 里 syswow64/ 有 881 个条目，看起来"32 位已就绪"
#   但实测仍可能**一个 32 位进程都起不来**（静默挂死、无任何日志）。
#   所以本脚本直接跑一个 32 位 cmd.exe，按"跑通 / 报错 / 挂死"三态判决。
#
# 用法:
#   probe-32bit.sh [--wine <path>] [--prefix <path>] [--timeout <秒>] [--quiet]
#
#   --wine <path>     wine 可执行文件（默认 $WINE，再默认 PATH 里的 wine）
#   --prefix <path>   已初始化的 prefix（默认 $WINEPREFIX，再默认 ~/.wine）
#   --timeout <秒>    单次实跑超时（默认 30）
#   --quiet           只输出结论行
#
# 退出码:
#   0 = 32 位可运行
#   1 = 32 位不可运行（有明确报错）
#   2 = 32 位挂死（超时无输出）★ 最迷惑的一种
#   3 = 无法判定（缺 wine / prefix 未初始化 / 缺 syswow64）
#
# 判读:
#   ✅ 可运行      → 32 位安装器（Adobe CC Set-up.exe、旧版 InstallShield）放心用
#   ❌ 不可运行    → 换 Wine 构建；不要试图用"补 syswow64 文件"绕开
#   ⏳ 挂死        → 先看 wineserver 探测行：
#                    · wineserver 也挂 → 是 wineserver/宿主层问题（见 NTsync 提示）
#                    · wineserver 正常 → 是 32 位 loader 层问题
#                    · 两种都**不能**靠换 prefix 解决，换构建或换机器
#
# ------------------------------------------------------------------
# 关于 set -e
# ------------------------------------------------------------------
# 同 wine-env-probe.sh：故意不用 set -e。本脚本大量依赖"命令非零退出"
# （超时、kill、pgrep 无匹配）来分支，set -e 会把它变成静默退出。

set -uo pipefail

wine="${WINE:-}"
prefix="${WINEPREFIX:-}"
timeout_s=30
quiet=0

usage() { sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'; }

while [ "$#" -gt 0 ]; do
    case "$1" in
        --wine)     wine="${2:-}"; shift 2 2>/dev/null || shift ;;
        --prefix)   prefix="${2:-}"; shift 2 2>/dev/null || shift ;;
        --timeout)  timeout_s="${2:-}"; shift 2 2>/dev/null || shift ;;
        --quiet)    quiet=1; shift ;;
        -h|--help)  usage; exit 0 ;;
        *) echo "未知参数: $1" >&2; echo "用 --help 看用法" >&2; exit 3 ;;
    esac
done

# --timeout 必须是正整数（0.5 这类会让下面的整数比较出错）
case "$timeout_s" in
    ''|*[!0-9]*) echo "--timeout 必须是正整数（秒）" >&2; exit 3 ;;
esac
[ "$timeout_s" -ge 5 ] || timeout_s=5

say() { [ "$quiet" -eq 1 ] || echo "$@"; }
# 不用 printf %-16s 对齐: 中文是双宽字符, 按字节补空格反而更乱
kv()  { [ "$quiet" -eq 1 ] || echo "  $1 = $2"; }

# ------------------------------------------------------------------
# 一个可复用的「限时实跑」函数
# ------------------------------------------------------------------
# 为什么不用 timeout(1): timeout 只杀直接子进程，wine 会 fork 出
# wineserver + 多个 Windows 进程；父进程被杀后子进程继续挂死，
# 下次探测会被残留进程干扰。这里用 setsid 起独立进程组，超时后整组杀。
#
# 输出: 全局变量 RUN_STATE = ok|fail|hang，RUN_LOG 为输出文件路径
run_limited() {
    local limit="$1"; shift
    RUN_LOG=$(mktemp "${TMPDIR:-/tmp}/probe32.XXXXXX")
    RUN_STATE="fail"

    if command -v setsid >/dev/null 2>&1; then
        setsid "$@" >"$RUN_LOG" 2>&1 &
    else
        "$@" >"$RUN_LOG" 2>&1 &
    fi
    local pid=$!
    local i=0 max=$((limit * 5))      # 每 0.2s 一轮
    while [ "$i" -lt "$max" ]; do
        if ! kill -0 "$pid" 2>/dev/null; then
            RUN_STATE="ok"            # 进程自行退出（成功或报错，看日志判）
            break
        fi
        sleep 0.2
        i=$((i + 1))
    done
    if [ "$i" -ge "$max" ] && kill -0 "$pid" 2>/dev/null; then
        RUN_STATE="hang"
        kill -TERM -"$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null
        sleep 1
        kill -KILL -"$pid" 2>/dev/null || kill -KILL "$pid" 2>/dev/null
    fi
    wait "$pid" 2>/dev/null
    return 0
}

# ------------------------------------------------------------------
# 0. 参数与环境
# ------------------------------------------------------------------
say "════════════════════════════════════════════════════════"
say " 32 位能力实跑探针"
say "════════════════════════════════════════════════════════"

if [ -z "$wine" ]; then
    wine=$(command -v wine 2>/dev/null || true)
fi
if [ -z "$wine" ] || [ ! -x "$wine" ]; then
    echo "结论: ❓ 无法判定 —— 找不到可执行的 wine（用 --wine 指定）"
    exit 3
fi
prefix="${prefix:-$HOME/.wine}"

ver=$("$wine" --version 2>/dev/null | head -1 || true)
kv "wine"   "$wine${ver:+  ($ver)}"
kv "prefix" "$prefix"

# prefix 必须已初始化：新建 prefix 本身就要拉起 32 位组件，
# 用一个坏 prefix 去测等于用故障测故障。
if [ ! -f "$prefix/system.reg" ]; then
    echo "结论: ❓ 无法判定 —— prefix 未初始化（缺 $prefix/system.reg）"
    echo "      曲线救国: 先克隆一个已初始化的 prefix 再测，见 references/methodology.md §1.4"
    exit 3
fi
arch=$(grep -m1 '^#arch' "$prefix/system.reg" 2>/dev/null | cut -d= -f2- || true)
kv "prefix 架构" "${arch:-未知}"

cmd32="$prefix/drive_c/windows/syswow64/cmd.exe"
if [ ! -f "$cmd32" ]; then
    echo "结论: ❓ 无法判定 —— prefix 里没有 syswow64/cmd.exe"
    echo "      说明这个 prefix 从未装过 32 位组件（纯 64 位初始化），见 §1.4 克隆方案"
    exit 3
fi
kv "syswow64" "$(ls "$prefix/drive_c/windows/syswow64" 2>/dev/null | wc -l) 个条目"

# ------------------------------------------------------------------
# 1. 静态信息（只作参考，不作为判决依据）
# ------------------------------------------------------------------
bindir=$(dirname "$wine")
libdir="$bindir/../lib/wine"
n_pe=$(find "$libdir/i386-windows" -maxdepth 1 -type f 2>/dev/null | wc -l | tr -d ' ')
has_unix="无"; [ -d "$libdir/i386-unix" ] && has_unix="有"
has_wow64="无"; [ -f "$libdir/x86_64-windows/wow64.dll" ] && has_wow64="有"
kv "静态信息" "i386-windows ${n_pe} 个 / i386-unix ${has_unix} / wow64.dll ${has_wow64}"
say "  ↳ 静态信息**不能**当判据：下面才是实测结论"

# NTsync 提示：高版本 TkG/Staging 构建带 NTsync，但宿主没有 /dev/ntsync 时
# 可能整条启动路径静默挂死（连 wineboot 都不建 drive_c）。
case "$ver" in
    *NTsync*|*ntsync*)
        if [ -e /dev/ntsync ]; then
            kv "NTsync" "构建含 NTsync，/dev/ntsync 存在"
        else
            kv "NTsync" "构建含 NTsync，但 /dev/ntsync **不存在**（启动可能静默挂死）"
        fi
        ;;
esac

# ------------------------------------------------------------------
# 2. wineserver 层探测（用于区分「wineserver 挂」和「32 位挂」）
# ------------------------------------------------------------------
# wineserver -p 只是"确保有一个 wineserver 在跑"并保持连接，不碰用户程序。
# 它本身挂死 → 问题在 wineserver/宿主层，跟 32 位无关，换 prefix 也没用。
ws_bin="$bindir/wineserver"
if [ -x "$ws_bin" ]; then
    run_limited 8 env WINEPREFIX="$prefix" WINEDEBUG=-all "$ws_bin" -p
    case "$RUN_STATE" in
        ok)   kv "wineserver" "正常" ;;
        hang) kv "wineserver" "**挂死**（8s 无响应，问题在 wineserver/宿主层）" ;;
    esac
    rm -f "$RUN_LOG"
else
    kv "wineserver" "(同目录没有 wineserver，跳过该层探测)"
fi

# ------------------------------------------------------------------
# 3. 实跑 32 位程序（唯一判据）
# ------------------------------------------------------------------
# 直接给 unix 路径：wine 会解析成 Z:\... 交给 PE 加载器，
# 该文件是 PE32(i386)，必然走 32 位加载路径 —— 这正是我们要测的。
kv "实跑命令" "wine <prefix>/drive_c/windows/syswow64/cmd.exe /c echo PROBE32_OK"

run_limited "$timeout_s" env WINEPREFIX="$prefix" WINEDEBUG=-all \
    "$wine" "$cmd32" /c "echo PROBE32_OK"

result=""
if grep -qa "PROBE32_OK" "$RUN_LOG" 2>/dev/null; then
    result="ok"
elif [ "$RUN_STATE" = "hang" ]; then
    result="hang"
else
    result="fail"
fi

case "$result" in
    ok)
        # 顺带确认跑起来的确实是 32 位（避免误判成 64 位 cmd）
        if grep -qaiE "Bad EXE|is not a valid|Wine32 is missing" "$RUN_LOG" 2>/dev/null; then
            result="fail"
        fi
        ;;
esac

case "$result" in
    ok)
        say ""
        echo "结论: ✅ 32 位可运行（实测跑通 32 位 cmd.exe）"
        rm -f "$RUN_LOG"; exit 0
        ;;
    hang)
        say ""
        echo "结论: ⏳ 32 位挂死（${timeout_s}s 无任何输出，已终止进程组）"
        echo "      这是最难判的一种：没有任何报错，看起来像「卡在初始化」。"
        echo "      · 若上面 wineserver 一行是「挂死」→ 宿主/wineserver 层问题，优先查 NTsync / 外部盘 / 陈旧 socket"
        echo "      · 若 wineserver 正常 → 32 位 loader 层问题，换 Wine 构建或换机器，补文件救不回来"
        echo "      排查步骤见 references/methodology.md §1.3.2「零输出挂死三分类」"
        rm -f "$RUN_LOG"; exit 2
        ;;
    *)
        say ""
        echo "结论: ❌ 32 位不可运行（有明确报错）"
        echo "  ---- 输出末尾 ----"
        tail -15 "$RUN_LOG" 2>/dev/null | sed 's/^/  /'
        echo "  ------------------"
        rm -f "$RUN_LOG"; exit 1
        ;;
esac

echo
echo "== NEXT =="
echo "下一步 : scripts/gate.sh --prefix \"${prefix:-<prefix>}\" --installer <包> --run-dir <run-dir>"
echo "该读   : references/methodology.md §1.3（32 位实跑三态）"
echo "若失败 : 退出码 3=无法判定（≠不可用）；补 syswow64 不是修复"
echo "禁止   : 把退出码 3 当 no-go / 用文件清单代替实跑"
