#!/usr/bin/env bash
# diag-thread-stack.sh —— 卡死时抓取所有线程的内核等待点 (无需 ptrace)
#
# 用途:
#   程序卡死/无响应时, 抓每个线程的 wchan / syscall / state / comm,
#   以及进程的 voluntary_ctxt_switches, 落盘并打印。
#   配合下面的「判读规则」就能区分**自旋(spin)** 和 **死锁(deadlock)**。
#
# 用法:
#   diag-thread-stack.sh --process <进程名>            # 抓一次快照
#   diag-thread-stack.sh --process <进程名> --out <dir>
#   diag-thread-stack.sh --process Origin64.exe --twice  # 隔几秒抓两次, 对比 vol 增长
#
# 参数说明:
#   --process <name>   必需。进程名 (pgrep -x 用的 comm, 一般就是 exe 名,
#                      如 Origin64.exe)。也接受不带 .exe 的写法。
#   --out <dir>        输出目录 (默认 ~/.local/state/wine-diag)
#   --twice            隔 5 秒抓两次快照并对比 voluntary_ctxt_switches 是否增长,
#                      这是**确认自旋**的决定性证据。
#   --interval <秒>    --twice 的间隔 (默认 5)
#   -h|--help          显示本注释
#
# 退出码: 0 成功; 1 没找到进程; 2 参数错误
#
# ------------------------------------------------------------------
# ★★ 不要先 pkill, 在卡死状态下运行本脚本 ★★
# ------------------------------------------------------------------
#   很多人第一反应是 `pkill -9 <进程>` 然后重开 —— **不要**。
#   原因: 卡死现场是唯一的诊断材料, 杀掉就什么都没有了。
#   本脚本只读 /proc, 不需要 ptrace, 不会打扰进程, 也不会触发它的异常处理。
#   正确顺序: 1) 跑本脚本抓快照  2) 判读  3) 再决定杀不杀。
#
# ------------------------------------------------------------------
# ★★ 判读规则 (本项目实测得出的关键知识, 务必读完) ★★
# ------------------------------------------------------------------
#   [主线程 R (running) 且 voluntary_ctxt_switches 极高] => **自旋**, 不是死锁
#       死锁的线程一定在**等**, 状态是 S (sleeping)。
#       状态 R + vol 巨大, 说明线程在不停干活, 只是干的活没意义
#       (典型: wine 每 32ms 反复重建两张尺寸矛盾的 surface)。
#       实测数据: voluntary_ctxt_switches = 110682
#       这种情况下"等一会儿"是等不好的, 只能改配置绕开。
#
#   [wchan 是 futex 且状态 S] => **锁等待**
#       线程在等一把锁 (futex_wait)。这可能是:
#         · 真死锁: 两个线程互相等对方的锁 (锁反转)
#         · 正常等待: 等 IO / 等另一个线程干活
#       区分方法: 抓两次快照, 看它是不是**一直**卡在同一个 futex 上不动。
#       若长时间不动 + 涉及 D-Bus/udisks2 -> 参见 wine-nobus.sh 里的锁反转解释。
#
#   [wchan 是 poll/epoll 且状态 S] => 在等事件 (正常, 说明线程空闲)
#
#   [wchan 是 futex_wait_queue_me / do_exit] => 快退出了
#
#   [间隔数秒抓两次快照, 对比 voluntary_ctxt_switches]
#       这是**确认自旋的决定性证据**:
#         · vol 明显增长 (几秒涨几千) -> 自旋, 线程在烧 CPU
#         · vol 完全不变             -> 阻塞, 线程在等 (死锁或 IO)
#       用 --twice 自动做这件事。
#
#   [多个线程都 R 且 wchan 为 0/空] => 多线程同时烧 CPU, 查内存增长
#
#   [主线程 S 而某个子线程 R] => 活锁: 主线程在等子线程, 子线程在空转
#
# ------------------------------------------------------------------
# 关于 set -e
# ------------------------------------------------------------------
# 本脚本**故意不用** `set -e`。本项目踩过这个坑: `set -e` + `pgrep`(无匹配
# 返回 1) 会让脚本**静默退出**, 表现为"没有任何输出" —— 而"没找到进程"
# 是本脚本必须**明确报告**的情况。所以用 `set -uo pipefail`, 所有可能非零的
# 命令都写成 `if` 或加 `|| true`。

set -uo pipefail

# ------------------------------------------------------------------
# 参数解析
# ------------------------------------------------------------------
proc_name=""
out_dir="${WINE_DIAG_OUT:-$HOME/.local/state/wine-diag}"
twice=0
interval=5

while [ "$#" -gt 0 ]; do
    case "$1" in
        --process)  proc_name="${2:-}"; shift 2 2>/dev/null || shift ;;
        --out)      out_dir="${2:-}"; shift 2 2>/dev/null || shift ;;
        --twice)    twice=1; shift ;;
        --interval) interval="${2:-5}"; shift 2 2>/dev/null || shift ;;
        -h|--help)  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "未知参数: $1" >&2; echo "用 --help 看用法" >&2; exit 2 ;;
    esac
done

if [ -z "$proc_name" ]; then
    echo "❌ 必须用 --process 指定进程名, 例如: --process Origin64.exe" >&2
    echo "   (不确定进程名就先跑:  ps -eo pid,comm | grep -i <关键字>)" >&2
    exit 2
fi

mkdir -p "$out_dir" 2>/dev/null || true
out="$out_dir/stack-$(date +%Y%m%d-%H%M%S).txt"

echo "============================================================"
echo " $proc_name 卡死 —— 线程等待点快照 (无需 ptrace)"
echo "============================================================"
echo "输出: $out"
echo

# pgrep 无匹配返回 1, 必须 || true
# ★ P2 修复：文档承诺接受不带 .exe 的进程名，这里补上 .exe 再试一次 ★
pids=$(pgrep -x "$proc_name" 2>/dev/null || true)
if [ -z "$pids" ]; then
    case "$proc_name" in
        *.[Ee][Xx][Ee]) : ;;
        *) pids=$(pgrep -x "$proc_name.exe" 2>/dev/null || true) ;;
    esac
fi
if [ -z "$pids" ]; then
    echo "❌ 没有找到 $proc_name 进程。"
    echo "   请在程序 **卡死状态下** 运行本脚本 (不要先 pkill!)。"
    echo
    echo "   当前所有相关进程:"
    ps -eo pid,comm 2>/dev/null | grep -i "$(printf '%s' "$proc_name" | sed 's/\.[Ee][Xx][Ee]$//')" | head -10 || true
    echo
    echo "   提示: comm 超过 15 字符会被截断, 可能需要用 --process 指定截断后的名字。"
    exit 1
fi

# ------------------------------------------------------------------
# 抓一次快照的函数
# ------------------------------------------------------------------
snapshot() {
    local label="$1"
    echo "===== $(date '+%F %T') $proc_name 线程快照 ($label) ====="
    echo "pids: $pids"
    echo
    for pid in $pids; do
        echo "########## PID $pid ##########"
        echo "--- cmdline ---"
        tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || echo "(读不到)"
        echo
        echo "--- 进程状态 ---"
        grep -E '^(State|Threads|VmRSS|VmSize|voluntary_ctxt_switches|nonvoluntary_ctxt_switches):' \
            "/proc/$pid/status" 2>/dev/null || echo "(读不到 /proc/$pid/status)"
        echo
        echo "--- 各线程 wchan / syscall / state / comm ---"
        for t in /proc/$pid/task/*; do
            [ -d "$t" ] || continue
            tid=$(basename "$t")
            wchan=$(cat "$t/wchan" 2>/dev/null || echo '?')
            [ -z "$wchan" ] && wchan="0"
            syscall=$(cat "$t/syscall" 2>/dev/null | awk '{print $1"("$2","$3","$4")"}' || echo '?')
            [ -z "$syscall" ] && syscall="?"
            state=$(grep '^State:' "$t/status" 2>/dev/null | awk '{print $2}')
            vol=$(grep '^voluntary_ctxt_switches:' "$t/status" 2>/dev/null | awk '{print $2}')
            name=$(cat "$t/comm" 2>/dev/null || echo '?')
            printf 'tid=%-7s state=%-2s vol=%-9s wchan=%-28s syscall=%-28s comm=%s\n' \
                "$tid" "${state:-?}" "${vol:-?}" "$wchan" "$syscall" "$name"
        done
        echo
    done
}

# ------------------------------------------------------------------
# 落盘
# ------------------------------------------------------------------
{
    snapshot "第 1 次"
} > "$out" 2>&1

cat "$out"
echo

# ------------------------------------------------------------------
# 第二次快照 + 对比 (确认自旋的决定性证据)
# ------------------------------------------------------------------
if [ "$twice" -eq 1 ]; then
    echo "============================================================"
    echo " 等 ${interval} 秒后抓第 2 次快照, 用于对比 voluntary_ctxt_switches ..."
    echo "============================================================"
    sleep "$interval"
    out2="$out_dir/stack-$(date +%Y%m%d-%H%M%S)-2.txt"
    { snapshot "第 2 次"; } > "$out2" 2>&1

    echo "===== 对比 voluntary_ctxt_switches (进程级) ====="
    echo "  PID   第1次vol    第2次vol    增量    判定"
    # 按 PID 段提取某次快照里的 voluntary_ctxt_switches
    _vol_of() {
        local f="$1" pid="$2"
        awk -v p="PID $pid " '
                $0 ~ ("^########## " p "##########") {inblk=1; next}
                /^########## / {inblk=0}
                inblk && /^voluntary_ctxt_switches:/ {print $2; exit}
            ' "$f" 2>/dev/null || true
    }
    for pid in $pids; do
        v1=$(_vol_of "$out" "$pid")
        v2=$(_vol_of "$out2" "$pid")
        [ -z "$v1" ] && v1="?"
        [ -z "$v2" ] && v2="?"
        if [ "$v1" != "?" ] && [ "$v2" != "?" ]; then
            delta=$((v2 - v1))
            if [ "$delta" -gt 100 ]; then
                verdict="⚠️ 自旋 (在烧 CPU)"
            elif [ "$delta" -eq 0 ]; then
                verdict="阻塞 (在等锁/IO)"
            else
                verdict="轻微活动"
            fi
            printf '  %-6s %-12s %-12s %-8s %s\n' "$pid" "$v1" "$v2" "$delta" "$verdict"
        else
            printf '  %-6s %-12s %-12s %-8s %s\n' "$pid" "$v1" "$v2" "?" "(读不到)"
        fi
    done
    echo
    echo "  ★ 判读: vol 明显增长 = 自旋(spin), 只能改配置绕开, 等是等不好的。"
    echo "          vol 完全不变 = 阻塞(blocked), 查 wchan 是不是 futex -> 死锁。"
    echo
    echo "  第 2 次快照: $out2"
    echo
    cat "$out2"
    echo
fi

# ------------------------------------------------------------------
# 判读提示
# ------------------------------------------------------------------
echo "============================================================"
echo " 判读规则 (摘要)"
echo "============================================================"
echo "  · 主线程 R (running) + voluntary_ctxt_switches 极高"
echo "      => 自旋, 不是死锁。实测见过 vol=110682。"
echo "      典型成因: wine 反复重建尺寸矛盾的 surface, 每 32ms 刷一次。"
echo "      对策: 改配置绕开(虚拟桌面 / 关 FRAME_FIT), 等它自己好不了。"
echo
echo "  · wchan 是 futex 且状态 S"
echo "      => 锁等待。可能是真死锁(锁反转), 也可能是正常等待。"
echo "      区分: 用 --twice 抓两次, 看它是不是一直卡在同一个 futex 上。"
echo "      若涉及 D-Bus / udisks2 / mountmgr -> 见 wine-nobus.sh 的锁反转解释。"
echo
echo "  · wchan 是 poll/epoll 且状态 S"
echo "      => 在等事件, 线程空闲, 正常。"
echo
echo "  · 多个线程同时 R 且 wchan=0"
echo "      => 多线程烧 CPU, 查内存是否线性增长(用 diag-dll-load.sh 看反复加载)。"
echo
echo "  · 间隔数秒抓两次对比 vol 是否增长, 是确认自旋的决定性证据。"
echo "      本脚本加 --twice 自动做这件事。"
echo
echo "============================================================"
echo " 快照已保存: $out"
echo "============================================================"

echo
echo "== NEXT =="
echo "下一步 : 自旋→diag-window-click.sh 或第 3 层；锁等待→看 diagnostics §3 死锁"
echo "该读   : references/diagnostics.md §3 死锁诊断 / §5 线程快照法"
echo "若失败 : 加 --twice 对比两次快照；仍无进展就交人"
echo "禁止   : 用 kill -9 代替定位 / 在证据不足时改 prefix"

exit 0
