#!/usr/bin/env bash
# diag-window-click.sh —— 点击事件诊断 (定位"某个按钮要点很多次才生效")
#
# 用途:
#   用 WINEDEBUG=+timestamp,+tid,+win,+user32 启动目标程序, 日志落盘, 然后统计
#   并**解释**关键事件:
#     · WM_SYSCOMMAND f012 = SC_MOVE + HTCAPTION -> 被当成"拖动标题栏"
#     · WM_SYSCOMMAND f120 = SC_RESTORE         -> 真正的还原
#     · WM_SYSCOMMAND f030 = SC_MAXIMIZE        -> 最大化
#     · handle_nc_hit_test 的 pt 坐标             -> 命中测试落在哪里
#   最后给诊断结论: 命中测试坐标是否落在按钮区。
#
# 用法:
#   diag-window-click.sh --prefix <path> --exe <path>
#   diag-window-click.sh --prefix P --exe E --vdesk MyApp,1792x1120 --timeout 60
#   diag-window-click.sh --prefix P --exe E --exe-dir <dir>
#
# 参数说明:
#   --prefix <path>      wine prefix (默认 $WINEPREFIX, 再默认 ~/.wine)
#   --exe <path>         目标 exe (绝对路径, 或相对 $prefix/drive_c/ 的路径)
#   --exe-dir <path>     cd 到这个目录再启动 (默认 exe 所在目录)
#   --vdesk <name,WxH>   用 wine 虚拟桌面启动。例: --vdesk MyApp,1792x1120
#                        ★ 排查"按钮点不准"时强烈建议用虚拟桌面: 它能绕开
#                          合成器把窗口拉满/贴边导致的坐标错位。
#                        不指定则直接启动 exe。
#   --timeout <秒>       录多久就停 (默认 60; 期间请**手动去点**那个按钮)
#   --out <dir>          日志目录 (默认 ~/.local/state/wine-diag)
#   --no-nobus           不用 wine-nobus 包装
#
# 退出码: 0 正常; 1 环境缺失或日志为空; 2 参数错误
#
# ------------------------------------------------------------------
# 为什么需要 (本项目为定位"还原按钮要点很多次"写的)
# ------------------------------------------------------------------
#   现象: 窗口看起来是满屏/最大化的, 但点"还原"按钮经常没反应, 要点很多次,
#         偶尔有一次生效。
#   实际根因 (diag-restore-*.log 实测):
#     窗口以 SW_SHOWNORMAL 启动, 但 NEUTRON_FRAME_FIT=1 把它撑满 workarea
#     显示(看起来像最大化), 却没有置 WS_MAXIMIZE 标志。
#     更糟的是: 当虚拟桌面被合成器拉满/贴近屏幕边缘时, 鼠标落到的 wine 坐标
#     命中的是【标题栏 caption】而不是还原按钮:
#         WM_SYSCOMMAND f012  = SC_MOVE + HTCAPTION  -> 只是拖动标题栏, 不还原
#         要点很多次, 偶尔有一次落到按钮上才出现 f120 = SC_RESTORE
#     把虚拟桌面改成比屏幕小一圈(1792x1120, 16:10), 三按钮就落在屏幕内部,
#     一次点击即可命中还原按钮。
#
#   另外还查到一个独立问题: 点"还原"时 wine 的 calc_winpos 把 client 矩形
#   算错(右/下各超出 window 212px) -> 建两张尺寸矛盾的 surface
#   (2432x1536 与 1920x1152) -> wine 每 32ms 反复刷两张 -> 主线程自旋
#   (voluntary_ctxt_switches=110682) -> 画面不全 + 输入/退出无响应。
#   那个问题用 diag-thread-stack.sh 抓快照确认(判读规则见该脚本)。
#
# ------------------------------------------------------------------
# ★ WM_SYSCOMMAND 的 wParam 速查 ★
# ------------------------------------------------------------------
#   f012 = 0xF012 = SC_MOVE | (HTCAPTION << 8)   -> 被当成"拖动标题栏"
#   f120 = 0xF120 = SC_RESTORE                   -> 真正的还原
#   f030 = 0xF030 = SC_MAXIMIZE                  -> 最大化
#   f020 = 0xF020 = SC_MINIMIZE                  -> 最小化
#   f060 = 0xF060 = SC_CLOSE                     -> 关闭
#   f010 = 0xF010 = SC_MOVE                      -> 移动(无 HTCAPTION)
#   f008 = 0xF008 = SC_SIZE                      -> 调整大小
#   低 8 位是 SC_* 命令, 高 8 位是鼠标命中位置(HT*)。
#   ★ 只要出现 f012 而不出现 f120, 就说明点击全被标题栏吃掉了 ★
#
#   命中测试返回值 (WM_NCHITTEST 的结果):
#     HTCAPTION=2  HTCLIENT=1  HTMENU=5  HTSYSMENU=3
#     HTMINBUTTON=8  HTMAXBUTTON=9  HTCLOSE=20
#     HTLEFT=10 HTRIGHT=11 HTTOP=12 HTBOTTOM=15  ...
#
# ------------------------------------------------------------------
# 关于 set -e
# ------------------------------------------------------------------
# 本脚本**故意不用** `set -e`。本项目踩过这个坑: `set -e` + `pgrep`(无匹配
# 返回 1) / `grep -c`(0 匹配返回 1) 会让脚本**静默退出**, 表现为"没有任何
# 输出" —— 而"没有出现 f120"正是本脚本要**明确报告**的关键结论。
# 所以用 `set -uo pipefail`, 所有可能非零的命令都写成 `if` 或加 `|| true`。

set -uo pipefail

# ------------------------------------------------------------------
# 参数解析
# ------------------------------------------------------------------
prefix="${WINEPREFIX:-}"
exe="${WINE_EXE:-}"
exe_dir=""
vdesk=""
timeout=60
out_dir="${WINE_DIAG_OUT:-$HOME/.local/state/wine-diag}"
use_nobus=1

while [ "$#" -gt 0 ]; do
    case "$1" in
        --prefix)   prefix="${2:-}"; shift 2 2>/dev/null || shift ;;
        --exe)      exe="${2:-}"; shift 2 2>/dev/null || shift ;;
        --exe-dir)  exe_dir="${2:-}"; shift 2 2>/dev/null || shift ;;
        --vdesk)    vdesk="${2:-}"; shift 2 2>/dev/null || shift ;;
        --timeout)  timeout="${2:-60}"; shift 2 2>/dev/null || shift ;;
        --out)      out_dir="${2:-}"; shift 2 2>/dev/null || shift ;;
        --no-nobus) use_nobus=0; shift ;;
        -h|--help)  sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "未知参数: $1" >&2; echo "用 --help 看用法" >&2; exit 2 ;;
    esac
done

prefix="${prefix:-$HOME/.wine}"

if [ -z "$exe" ]; then
    echo "❌ 必须用 --exe 指定目标 exe (或设 WINE_EXE)" >&2
    exit 2
fi

# --vdesk 参数格式校验 (放在最前面, 尽早发现参数写错)
if [ -n "$vdesk" ]; then
    case "$vdesk" in
        *,*x*) : ;;
        *) echo "❌ --vdesk 格式应为 <名字,WxH>, 例如 MyApp,1792x1120 (实得: $vdesk)" >&2; exit 2 ;;
    esac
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
trace="$out_dir/click-$(date +%Y%m%d-%H%M%S).log"

# ------------------------------------------------------------------
# 找 wine
# ------------------------------------------------------------------
find_wine_bin() {
    local root cand w ver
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
        ver="${NEUTRON_WINE_VERSION:-}"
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
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-mscoree=n,mshtml=b}"
[ -n "$lib32" ] && export LD_LIBRARY_PATH="$lib32${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export WINEDEBUG="+timestamp,+tid,+win,+user32"

if [ "${XDG_SESSION_TYPE:-}" = "wayland" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
    unset DISPLAY
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    graph_mode="wayland"
else
    export DISPLAY="${DISPLAY:-:0}"
    graph_mode="x11"
fi

echo "════════════════════════════════════════════════════════"
echo " 点击事件诊断"
echo "════════════════════════════════════════════════════════"
echo "  prefix    : $prefix"
echo "  exe       : $exe_abs"
echo "  exe 目录  : $exe_dir"
echo "  wine      : $winebin/wine"
echo "  图形后端  : $graph_mode"
echo "  虚拟桌面  : ${vdesk:-(未启用, 直接启动)}"
echo "  WINEDEBUG : $WINEDEBUG"
echo "  录制时长  : ${timeout}s"
echo "  日志      : $trace"
echo
echo "  ┌──────────────────────────────────────────────────┐"
echo "  │ ★ 启动后请**手动去点**那个要点很多次的按钮,      │"
echo "  │   每秒点一下, 持续点 20~30 次, 尽量点你认为      │"
echo "  │   \"正确\"的位置。                                  │"
echo "  │   录制期间日志在增长, ${timeout}s 后自动分析。     │"
echo "  └──────────────────────────────────────────────────┘"
echo

if ! cd "$exe_dir" 2>/dev/null; then
    echo "❌ 进不去 exe 目录: $exe_dir" >&2
    exit 1
fi

# 组装命令行
vd_args=()
if [ -n "$vdesk" ]; then
    vd_args=(explorer "/desktop=$vdesk")
fi

script_dir=$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")
if [ "$use_nobus" -eq 1 ] && [ -x "$script_dir/wine-nobus.sh" ]; then
    runner=("$script_dir/wine-nobus.sh" "$winebin/wine" "${vd_args[@]}" "$exe_name")
elif [ "$use_nobus" -eq 1 ] && [ -x "$HOME/.local/bin/wine-nobus" ]; then
    runner=("$HOME/.local/bin/wine-nobus" "$winebin/wine" "${vd_args[@]}" "$exe_name")
else
    runner=("$winebin/wine" "${vd_args[@]}" "$exe_name")
fi

# 后台启动
# ★ 用记录的 PID 判存活，不用 pgrep -f "$exe_name" ★
#   后者会匹配本脚本自身命令行（含 --exe 路径），使"进程已退出"永不成立。
"${runner[@]}" > "$trace" 2>&1 &
app_pid=$!

i=0
while [ "$i" -lt "$timeout" ]; do
    if ! kill -0 "$app_pid" 2>/dev/null; then
        # 进程没了: 可能是被 OOM 杀 / 自己退了, 也要分析已有日志
        if [ "$i" -lt 3 ]; then break; fi
        echo "  ⚠️  程序在第 ${i} 秒就退出了 (可能崩溃/被 OOM 杀), 分析已有日志。"
        break
    fi
    sleep 1
    i=$((i+1))
done
if [ "$i" -ge "$timeout" ]; then
    echo "  ⏱  录制 ${timeout}s 完成。"
    # 结束后台 wine 再分析日志，避免录制期间继续写入
    if kill -0 "$app_pid" 2>/dev/null; then
        kill "$app_pid" 2>/dev/null || true
        sleep 1
        kill -9 "$app_pid" 2>/dev/null || true
    fi
fi

sleep 1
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
echo "=== 1. WM_SYSCOMMAND 事件统计 ==="
n_f012=$(grep -a -c -i 'WM_SYSCOMMAND f012' "$trace" 2>/dev/null || true)
n_f120=$(grep -a -c -i 'WM_SYSCOMMAND f120' "$trace" 2>/dev/null || true)
n_f030=$(grep -a -c -i 'WM_SYSCOMMAND f030' "$trace" 2>/dev/null || true)
n_f020=$(grep -a -c -i 'WM_SYSCOMMAND f020' "$trace" 2>/dev/null || true)
n_f060=$(grep -a -c -i 'WM_SYSCOMMAND f060' "$trace" 2>/dev/null || true)
printf '  %-28s %6s 次   %s\n' "WM_SYSCOMMAND f012" "${n_f012:-0}" "= SC_MOVE+HTCAPTION (被当成拖动标题栏!)"
printf '  %-28s %6s 次   %s\n' "WM_SYSCOMMAND f120" "${n_f120:-0}" "= SC_RESTORE (真正的还原)"
printf '  %-28s %6s 次   %s\n' "WM_SYSCOMMAND f030" "${n_f030:-0}" "= SC_MAXIMIZE (最大化)"
printf '  %-28s %6s 次   %s\n' "WM_SYSCOMMAND f020" "${n_f020:-0}" "= SC_MINIMIZE (最小化)"
printf '  %-28s %6s 次   %s\n' "WM_SYSCOMMAND f060" "${n_f060:-0}" "= SC_CLOSE (关闭)"
echo
echo "  参考: 低 8 位是 SC_* 命令, 高 8 位是鼠标命中位置(HT*)。"
echo "        f012 的高 8 位 HTCAPTION=2 -> 命中的是**标题栏**, 不是按钮。"
echo

echo "=== 2. handle_nc_hit_test 的 pt 坐标 (前 25 条) ==="
ht=$(grep -a -o -E 'handle_nc_hit_test[^)]*pt [^)]*' "$trace" 2>/dev/null | head -25 || true)
if [ -n "$ht" ]; then
    echo "$ht" | sed 's/^/  /'
    echo
    echo "  ★ 解读: pt 是 wine 坐标系下的鼠标位置。"
    echo "    如果你点的是右上角的还原按钮, pt 的 x 应该接近窗口右边缘。"
    echo "    若 pt 落在窗口**顶部标题栏高度**内 (通常 y < 30~40), 说明"
    echo "    命中测试判成了 HTCAPTION -> 变成 f012 拖动, 按钮永远点不到。"
else
    echo "  (日志里没有 handle_nc_hit_test 行)"
    echo "  提示: 需要 +user32 channel 生效; 若程序没走到命中测试就不会有这行。"
fi
echo

echo "=== 3. 命中测试返回值分布 (WM_NCHITTEST 结果) ==="
# wine 的 WM_NCHITTEST 结果常以 "WM_NCHITTEST ... -> N" 或 ht= 形式出现
htres=$(grep -a -o -E '(WM_NCHITTEST[^>]*-> *[0-9]+|ht=[0-9]+|HTCAPTION|HTCLIENT|HTMAXBUTTON|HTMINBUTTON|HTCLOSE)' \
        "$trace" 2>/dev/null | sort | uniq -c | sort -rn | head -20 || true)
if [ -n "$htres" ]; then
    echo "$htres" | sed 's/^/  /'
    echo
    echo "  命中测试返回值对照:"
    echo "    HTCLIENT=1     客户区 (点到了内容, 不是边框/按钮)"
    echo "    HTCAPTION=2    标题栏 (会被当成拖动 -> f012)"
    echo "    HTSYSMENU=3    系统菜单图标"
    echo "    HTMENU=5       菜单栏"
    echo "    HTMINBUTTON=8  最小化按钮"
    echo "    HTMAXBUTTON=9  最大化/还原按钮"
    echo "    HTLEFT=10 HTRIGHT=11 HTTOP=12 HTBOTTOM=15  边框"
    echo "    HTCLOSE=20     关闭按钮"
else
    echo "  (没解析出命中测试返回值)"
fi
echo

echo "=== 4. 鼠标/键盘消息概览 (前 20) ==="
msgs=$(grep -a -o -E 'WM_(LBUTTONDOWN|LBUTTONUP|LBUTTONDBLCLK|RBUTTONDOWN|MOUSEMOVE|NCHITTEST|NCMOUSEMOVE|SYSCOMMAND|NCLBUTTONDOWN|NCLBUTTONUP)' \
       "$trace" 2>/dev/null | sort | uniq -c | sort -rn | head -20 || true)
if [ -n "$msgs" ]; then
    echo "$msgs" | sed 's/^/  /'
    echo
    echo "  ★ NCLBUTTONDOWN 出现 = 点击落在**非客户区**(标题栏/边框),"
    echo "    这正是「点不到按钮」的表现: 你以为点的是按钮, 其实点在标题栏上。"
else
    echo "  (没解析出鼠标消息)"
fi
echo

# ------------------------------------------------------------------
# 诊断结论
# ------------------------------------------------------------------
echo "════════════════════════════════════════════════════════"
echo " 诊断结论"
echo "════════════════════════════════════════════════════════"
f012=${n_f012:-0}
f120=${n_f120:-0}
f030=${n_f030:-0}

if [ "$f012" -gt 0 ] && [ "$f120" -eq 0 ]; then
    echo "  ❌ 命中测试坐标**没有落在按钮区**。"
    echo
    echo "     证据: 出现 $f012 次 f012 (SC_MOVE+HTCAPTION, 即拖动标题栏),"
    echo "           但 0 次 f120 (SC_RESTORE, 真正的还原)。"
    echo "     => 你所有的点击都被判成了「点在标题栏上」, 所以只是拖动窗口,"
    echo "        按钮永远不响应。偶尔生效的那一次是坐标碰巧落进了按钮区。"
    echo
    echo "     根因: 窗口/虚拟桌面被合成器拉满或贴近屏幕边缘, 鼠标的 wine 坐标"
    echo "           落在标题栏高度内, 而不是右上角的按钮区。"
    echo
    echo "     对策 (按优先级):"
    echo "       1) 用比屏幕小一圈的虚拟桌面, 让三按钮落在屏幕内部:"
    echo "            --vdesk <名字>,1792x1120"
    echo "          (实测: 满屏 1920x1200 时 x=1919 命中的是标题栏;"
    echo "           改成 1792x1120 后一次点击即可命中还原按钮)"
    echo "       2) 关掉 FRAME_FIT 重定位, 让窗口以真实大小显示:"
    echo "            export NEUTRON_FRAME_FIT=0 NEUTRON_SESSION_FIT=0 \\"
    echo "                   NEUTRON_MAX_CROP=0 NEUTRON_MAXKEEP_FIX=0 \\"
    echo "                   NEUTRON_MAX_SHORT=0"
    echo "       3) 直接用虚拟桌面启动 (wine 自己扮演窗口管理器画真窗框+三按钮,"
    echo "          绕开 DWM 依赖, 不再触发 calc_winpos 算错 client 矩形)。"
elif [ "$f120" -gt 0 ] && [ "$f012" -gt 0 ]; then
    echo "  ⚠️  部分点击命中标题栏, 部分命中按钮 (混合)。"
    echo
    echo "     证据: f012 (拖动标题栏) $f012 次, f120 (还原) $f120 次。"
    echo "     => 命中测试坐标有时落在按钮区, 有时落在标题栏 —— 典型的"
    echo "        \"按钮区太小 / 窗口贴边\" 问题。"
    echo
    echo "     对策: 用比屏幕小一圈的虚拟桌面, 让按钮区稳定落在屏幕内:"
    echo "            --vdesk <名字>,1792x1120"
elif [ "$f120" -gt 0 ] && [ "$f012" -eq 0 ]; then
    echo "  ✅ 命中测试坐标**落在按钮区** (f120 还原生效 $f120 次)。"
    echo
    echo "     没有出现 f012, 说明点击没有被标题栏吃掉。"
    if [ "$f030" -eq 0 ]; then
        echo "     但也没出现 f030 (SC_MAXIMIZE) —— 若窗口本该是最大化的,"
        echo "     说明它没有 WS_MAXIMIZE 标志 (FRAME_FIT 撑满但没置标志)。"
        echo "     这种情况点还原会触发 wine calc_winpos 算错 client 矩形,"
        echo "     进而主线程自旋卡死 -> 用 diag-thread-stack.sh --twice 确认。"
    fi
elif [ "$f012" -eq 0 ] && [ "$f120" -eq 0 ] && [ "$f030" -eq 0 ]; then
    echo "  ⚠️  日志里**没有**任何 WM_SYSCOMMAND 事件。"
    echo
    echo "     可能原因:"
    echo "       1) 录制期间你没点按钮 (最常见 —— 重跑一次并真的去点)"
    echo "       2) 程序是自绘标题栏, 三按钮靠 Windows DWM 绘制, wine 画不出来"
    echo "          => 你点的位置根本没有 Windows 意义上的按钮"
    echo "          => 对策: 用 --vdesk 让 wine 自己画真窗框 + 三按钮"
    echo "       3) WINEDEBUG 的 +user32 / +win channel 没生效"
    echo "       4) 点击落到了非 wine 窗口上 (合成器的装饰区)"
    echo
    echo "     建议: 带着 --vdesk 重跑一次, 并在录制期间持续点击。"
else
    echo "  (事件组合异常, 请人工看日志: $trace)"
fi
echo

echo "════════════════════════════════════════════════════════"
echo " 完整日志: $trace"
echo "════════════════════════════════════════════════════════"
echo
echo " 下一步:"
echo "   · 结论是「没落在按钮区」 -> 换小一圈的虚拟桌面重跑, 对比 f012/f120 次数"
echo "   · 还原生效但界面卡死   -> diag-thread-stack.sh --process \"$exe_name\" --twice"
echo "   · 程序根本起不来        -> wine-env-probe.sh / diag-dll-load.sh"

echo
echo "== NEXT =="
echo "下一步 : scripts/patch.sh apply --id vdesk-size --prefix <P>（先 dry-run，再 --yes）"
echo "该读   : references/diagnostics.md §13 窗口 / 三按钮 / 虚拟桌面诊断"
echo "若失败 : 换小一圈的虚拟桌面重跑，对比 f012/f120 命中次数"
echo "禁止   : 把虚拟桌面铺满屏幕 / 未验证就叠加其它补丁"

exit 0
