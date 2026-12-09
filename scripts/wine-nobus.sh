#!/usr/bin/env bash
# wine-nobus.sh —— 在「看不到系统总线」的命名空间里运行 wine
#
# 用途:
#   给 wine 套一层 unshare 用户+挂载命名空间, 用空 tmpfs 把 /run/dbus 遮住,
#   让 wine 的 mountmgr.sys 连不上宿主的 D-Bus 系统总线, 从而规避下面那条
#   锁反转死锁。
#
# 用法:
#   wine-nobus.sh <wine 可执行文件及其参数...>
#   例:
#     wine-nobus.sh /path/to/wine explorer /desktop=MyApp,1792x1120 app.exe
#     wine-nobus.sh /path/to/wine app.exe
#
#   也可以在别的脚本里当数组用:
#     runner=("$(dirname "$0")/wine-nobus.sh" "$winebin/wine" app.exe)
#     "${runner[@]}"
#
# 可选环境变量:
#   WINE_NOBUS_DISABLE=1   强制不做命名空间包装(调试用, 会重新暴露死锁)
#   WINE_NOBUS_QUIET=1     退回普通方式时不打印警告
#
# ------------------------------------------------------------------
# 为什么需要它 (2026-12-06 实测得出的根因, 保留原文)
# ------------------------------------------------------------------
#   wine 的 mountmgr.sys 在启动 prefix 时会同时做两件事:
#     1) 主线程处理 MOUNTMGR 的 IOCTL (持有 device_section 临界区)
#     2) udisks2 线程接收 D-Bus 系统总线的属性变更信号 (bluez / UPower /
#        NetworkManager / udisks2 都在刷事件)
#   两者互相等待 -> device_section 锁反转死锁, 线程 100% 占满 CPU,
#   prefix 的「启动完成」事件永远不置位。
#   于是 wineboot 卡在 anon_pipe_read, 任何 wine 程序都停在启动阶段,
#   界面就永远显示「正在初始化」。
#
#   把 /run/dbus 用空 tmpfs 遮住后, mountmgr 连不上系统总线,
#   退化为只按 dosdevices 建卷, 不再有那条死锁路径。
#   Windows 程序本身不使用 Linux 系统总线, 遮住没有副作用。
#
# ------------------------------------------------------------------
# 关于 set -e
# ------------------------------------------------------------------
# 本脚本**故意不用** `set -e`。
# 本项目踩过这个坑: `set -e` + `pgrep`(无匹配时返回 1) / `rm` 失败 / `find`
# 无结果, 会让脚本**静默退出**, 表现为"应用打不开且没有任何日志"。
# 所以这里用 `set -uo pipefail`, 并且所有可能返回非零的命令都写成 `if` 或加 `|| true`。

set -uo pipefail

if [ "$#" -eq 0 ]; then
    echo "用法: wine-nobus.sh <wine 可执行文件及其参数...>" >&2
    echo "  例: wine-nobus.sh /path/to/wine explorer /desktop=App,1792x1120 app.exe" >&2
    exit 2
fi

# ---- 强制关闭包装 (调试用) ----
if [ "${WINE_NOBUS_DISABLE:-0}" = "1" ]; then
    if [ "${WINE_NOBUS_QUIET:-0}" != "1" ]; then
    echo "== NEXT ==" >&2
    echo "下一步 : scripts/verify-app.sh --prefix <P> --exe <exe> --run-dir <run-dir>" >&2
    echo "该读   : references/diagnostics.md §11 D-Bus 锁反转死锁" >&2
    echo "若失败 : 检查 user namespaces；仍失败就交人，不要改系统 D-Bus" >&2
    echo "禁止   : mask udisks2 / 改 ptrace_scope 作为默认流程" >&2
fi

exec "$@"
fi

# ---- 探测用户命名空间是否可用 ----
# unshare -Ur -m: -U 新用户命名空间 + -r 把当前 uid 映射成 root(这样才有
# mount 权限), -m 新挂载命名空间(遮 /run/dbus 不会影响宿主)。
if unshare -Ur -m true 2>/dev/null; then
    # 在命名空间内: 先把 /run/dbus 用空 tmpfs 盖掉, 再 exec 真正的命令。
    # mount 失败也要继续 (没有 /run/dbus 的机器上 mount 会返回非零) —— 用 || true。
    exec unshare -Ur -m sh -c \
        'mount -t tmpfs none /run/dbus 2>/dev/null || true; exec "$@"' \
        sh "$@"
fi

# ---- 用户命名空间被禁用时退回普通方式 ----
# (会重新暴露死锁, 但至少能跑。常见原因: kernel.unprivileged_userns_clone=0
#  或 /proc/sys/user/max_user_namespaces=0, 或 systemd 的 UserNamespace 限制)
if [ "${WINE_NOBUS_QUIET:-0}" != "1" ]; then
    echo "[wine-nobus] ⚠️  用户命名空间不可用 (unshare -Ur -m 失败), 退回普通方式运行。" >&2
    echo "[wine-nobus]     死锁路径重新暴露, 应用可能卡在「正在初始化」。" >&2
    echo "[wine-nobus]     检查: sysctl kernel.unprivileged_userns_clone user.max_user_namespaces" >&2
fi
exec "$@"
