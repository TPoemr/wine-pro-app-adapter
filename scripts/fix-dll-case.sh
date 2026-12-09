#!/usr/bin/env bash
# fix-dll-case.sh —— 修复 wine prefix 里 DLL 的大小写缺失 (建大写名硬链接)
#
# 用法:
#   fix-dll-case.sh                          # 只报告 (默认)
#   fix-dll-case.sh --apply                  # 建硬链接
#   fix-dll-case.sh --prefix /path/to/prefix # 指定 prefix
#   fix-dll-case.sh --extra foo.dll:FOO.dll --extra bar.dll:BAR.dll
#   fix-dll-case.sh --apply --extra a.dll:A.dll --prefix P
#
# 参数说明:
#   --prefix <path>   目标 wine prefix (默认取 $WINEPREFIX, 再默认 ~/.wine)
#   --apply           真正创建硬链接 (不带就是只报告, 不改任何东西)
#   --extra <小写:大写>  追加自定义映射, 可重复多次。
#                       例: --extra qt5core.dll:QT5CORE.dll
#                       注意: 映射格式是 "源文件名:目标文件名", 源必须真实存在,
#                       目标是不存在、需要创建的那个大写名。
#   -h|--help         显示本注释
#
# 退出码: 0 正常; 2 参数错误
#
# ------------------------------------------------------------------
# 为什么需要 (实测根因, 保留原文)
# ------------------------------------------------------------------
# 很多专业 Windows 软件的 DLL 导入表用的是**大写**的 VC++ 运行库名:
#     msvcp140.dll  ->  import "VCRUNTIME140.dll", "VCRUNTIME140_1.dll"
# 而 prefix 在 ext4 上(**大小写敏感**), Neutron provision / vcredist 放进去的
# 文件全是小写:
#     system32/msvcp140.dll, system32/vcruntime140.dll, ...
# => wine 按精确大小写找不到, 日志里刷屏:
#     err:module:import_dll Library VCRUNTIME140.dll
#                          (which is needed by L"C:\\windows\\system32\\MSVCP140.dll") not found
#     (实测一次启动出现 4123 次)
# => MSVCP140.dll 加载失败, 于是所有依赖它的业务 DLL
#    (OStrings.dll / ocUtils.dll / Outl.dll / opencv_*.dll / mfc140u.dll 之类)
#    全部级联失败。
#    程序反复重试加载, 每次在 wine 的 loader 里分配大量内存,
#    堆以约 850 MiB/秒 线性增长, 十几秒后被 OOM killer 杀掉。
#
# 为什么有些软件没这问题:
#   它们的依赖链里没有对大写 VC++ 名的引用(或自带了一套大小写匹配的 DLL)。
#
# ------------------------------------------------------------------
# 做法
# ------------------------------------------------------------------
# 在 system32 / syswow64 里为每个小写文件建一个**大写名的硬链接**:
# 硬链接不占额外空间, 且两个名字指向同一个 inode, 内容永远一致。
#
# 为什么用硬链接而不是复制 / 符号链接:
#   · 复制: 占双倍空间, 且日后更新 DLL 时两个名字会不同步 -> 更难查的 bug
#   · 符号链接: wine 内部解析路径时偶发把它当普通文件处理出问题
#   · 硬链接: 同一 inode, 零额外空间, 永远一致, 最稳
#
# ------------------------------------------------------------------
# 关于 set -e
# ------------------------------------------------------------------
# 本脚本**故意不用** `set -e`。本项目踩过这个坑: `set -e` + `pgrep`(无匹配
# 返回 1) / `grep -c`(0 匹配返回 1) 会让脚本**静默退出**, 表现为"什么都没
# 发生"。所以用 `set -uo pipefail`, 每个可能失败的命令都写成 `if` 或加
# `|| true`。

set -uo pipefail

# ------------------------------------------------------------------
# 参数解析
# ------------------------------------------------------------------
prefix="${WINEPREFIX:-$HOME/.wine}"
apply=0
EXTRA_PAIRS=()

while [ "$#" -gt 0 ]; do
    case "$1" in
        --prefix) prefix="${2:-}"; shift 2 2>/dev/null || shift ;;
        --apply)  apply=1; shift ;;
        --extra)
            if [ -z "${2:-}" ]; then
                echo "❌ --extra 需要参数, 格式 小写:大写" >&2
                exit 2
            fi
            # ★ 只接受纯文件名，拒绝 / 与 .. 防止在 prefix 外建硬链接 ★
            case "$2" in
                *:*)
                    case "${2%%:*}${2##*:}" in
                        */*|*..*|*' '*|'')
                            echo "❌ --extra 只接受纯文件名（禁止 / 与 ..）: '$2'" >&2
                            exit 2 ;;
                    esac
                    EXTRA_PAIRS+=("$2")
                    ;;
                *)   echo "❌ --extra 格式错误: '$2' (应为 小写名:大写名)" >&2; exit 2 ;;
            esac
            shift 2
            ;;
        -h|--help) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "未知参数: $1" >&2; echo "用 --help 看用法" >&2; exit 2 ;;
    esac
done

# ------------------------------------------------------------------
# 预置映射: VC++ 140 系列 (14 个)
# ------------------------------------------------------------------
# 小写名 : 大写名
PAIRS=(
    "vcruntime140.dll:VCRUNTIME140.dll"
    "vcruntime140_1.dll:VCRUNTIME140_1.dll"
    "vcruntime140_threads.dll:VCRUNTIME140_THREADS.dll"
    "vcruntime140_clr0400.dll:VCRUNTIME140_CLR0400.dll"
    "msvcp140.dll:MSVCP140.dll"
    "msvcp140_1.dll:MSVCP140_1.dll"
    "msvcp140_2.dll:MSVCP140_2.dll"
    "msvcp140_atomic_wait.dll:MSVCP140_ATOMIC_WAIT.dll"
    "msvcp140_codecvt_ids.dll:MSVCP140_CODECVT_IDS.dll"
    "msvcp140_clr0400.dll:MSVCP140_CLR0400.dll"
    "concrt140.dll:CONCRT140.dll"
    "vcomp140.dll:VCOMP140.dll"
    "vccorlib140.dll:VCCORLIB140.dll"
    "vcamp140.dll:VCAMP140.dll"
)

# 追加用户自定义映射
for p in "${EXTRA_PAIRS[@]}"; do
    PAIRS+=("$p")
done

echo "=== prefix 的 DLL 大小写检查 ==="
echo "  prefix : $prefix"
if [ "$apply" -eq 1 ]; then
    echo "  模式   : --apply (会真正创建硬链接)"
else
    echo "  模式   : 只报告 (加 --apply 才真正创建)"
fi
if [ "${#EXTRA_PAIRS[@]}" -gt 0 ]; then
    echo "  追加映射 (${#EXTRA_PAIRS[@]} 个):"
    for p in "${EXTRA_PAIRS[@]}"; do echo "    $p"; done
fi
echo "  映射总数: ${#PAIRS[@]}"
echo

if [ ! -d "$prefix" ]; then
    echo "  ❌ prefix 目录不存在: $prefix" >&2
    exit 1
fi

total_need=0
total_fix=0
total_skip=0
total_missing=0
total_fail=0

for scope in system32 syswow64; do
    d="$prefix/drive_c/windows/$scope"
    echo "--- $scope"
    if [ ! -d "$d" ]; then
        echo "  (目录不存在, 跳过)"
        continue
    fi
    for pair in "${PAIRS[@]}"; do
        src="${pair%%:*}"
        dst="${pair##*:}"
        if [ ! -f "$d/$src" ]; then
            total_missing=$((total_missing+1))
            continue                       # 源文件本来就没有, 跳过
        fi
        if [ -e "$d/$dst" ]; then
            total_skip=$((total_skip+1))
            continue
        fi
        if [ "$apply" -eq 1 ]; then
            # 用 if 而不是 `ln && echo` —— 后者在 ln 失败时返回非零,
            # 配合 set -e 会让脚本静默退出。
            if ln "$d/$src" "$d/$dst" 2>/dev/null; then
                echo "  ✅ $dst  ->  $src"
                total_fix=$((total_fix+1))
            else
                echo "  ❌ $dst (硬链接失败; 跨文件系统? 用 cp 代替)"
                total_fail=$((total_fail+1))
            fi
        else
            echo "  · 需要 $dst  ->  $src"
            total_need=$((total_need+1))
        fi
    done
done

echo
echo "=== 汇总 ==="
if [ "$apply" -eq 1 ]; then
    echo "  已建硬链接   : $total_fix 个"
    echo "  已存在跳过   : $total_skip 个"
    echo "  源文件不存在 : $total_missing 个 (这些映射在当前 prefix 里不适用)"
    [ "$total_fail" -gt 0 ] && echo "  失败         : $total_fail 个 ⚠️"
    echo
    if [ "$total_fix" -gt 0 ]; then
        echo "下一步: 确认这些 DLL 走 native 而不是 builtin。"
        echo "  · env 的 WINEDLLOVERRIDES 模式是**单字符**(n / b / n,b),"
        echo "    逗号分隔加载顺序, 分号分隔不同 DLL, 空值表示禁用。"
        echo "    \"native,builtin\" 这种全单词写法只在**注册表**的 DllOverrides 里有效。"
        echo "  · 推荐用 install-ucrt-fwd.sh 把 override 写进 user.reg。"
        echo "  · 实测在 env 里塞 vcruntime140=n / msvcp140=n 会让程序更早死。"
        echo
        echo "验证:"
        echo "  diag-dll-load.sh --prefix \"$prefix\" --exe <你的exe>"
    fi
else
    echo "  需要创建硬链接 : $total_need 个"
    echo "  已存在         : $total_skip 个"
    echo "  源文件不存在   : $total_missing 个 (这些映射在当前 prefix 里不适用)"
    echo
    if [ "$total_need" -gt 0 ]; then
        echo "执行下面这条来创建:"
        echo "  $0 --prefix \"$prefix\" --apply"
    else
        echo "✅ 无需修复 (或 prefix 里根本没有这些 DLL)。"
    fi
fi
echo

echo
echo "== NEXT =="
echo "下一步 : scripts/verify-app.sh --prefix \"$prefix\" --exe <exe> --run-dir <run-dir>"
echo "该读   : references/acceptance.md §自动项"
echo "若失败 : scripts/diag-dll-load.sh 重新统计 import_dll；确认不是缺 DLL 而是大小写"
echo "禁止   : 不按日志批量改权限 / 重命名应用文件"

exit 0
