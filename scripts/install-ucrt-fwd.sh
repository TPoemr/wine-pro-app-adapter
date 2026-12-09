#!/usr/bin/env bash
# install-ucrt-fwd.sh —— 给 wine prefix 补上 UCRT 的 API set 转发器
#
# 用法:
#   install-ucrt-fwd.sh                          # 安装 (默认 $WINEPREFIX 或 ~/.wine)
#   install-ucrt-fwd.sh --prefix /path/to/prefix # 指定 prefix
#   install-ucrt-fwd.sh --dry-run                # 只报告, 不实际写入
#   install-ucrt-fwd.sh --prefix P --dry-run
#
# 参数说明:
#   --prefix <path>   目标 wine prefix (默认取 $WINEPREFIX, 再默认 ~/.wine)
#   --dry-run         只打印将要做什么, 不下载/不写文件/不改注册表
#   -h|--help         显示本注释
#
# 退出码: 0 成功; 1 失败(下载/校验/提取/写注册表任一失败); 2 参数错误
#
# ------------------------------------------------------------------
# 为什么需要 (2026-12-07 实测得出的根因, 保留原文)
# ------------------------------------------------------------------
# wine 的 ntdll **不含** api-ms-win-crt-* / api-ms-win-core-* 的 API set 映射
# (strings ntdll.dll | grep api-ms-win-crt -> 0 次; 运行时全盘搜也是 0 个文件)。
# 这正是 Neutron 要把 ucrtbase 换成精简版的原因:
#     system32/ucrtbase.dll       122 KB  -> 只需要 KERNEL32.dll        (Neutron 换的)
#     system32/ucrtbase_orig.dll  986 KB  -> 需要 25 个 api-ms-win-core-* (微软原版)
#
# 而微软真品的 VC++ 运行库要这些转发器:
#     $ objdump -p system32/msvcp140.dll | grep "DLL Name"
#         DLL Name: VCRUNTIME140.dll
#         DLL Name: api-ms-win-crt-string-l1-1-0.dll
#         DLL Name: api-ms-win-crt-heap-l1-1-0.dll
#         ... (共 12 个 api-ms-win-crt-*) ...
#         DLL Name: KERNEL32.dll
#     $ objdump -p system32/vcruntime140.dll | grep "DLL Name"
#         DLL Name: api-ms-win-crt-runtime-l1-1-0.dll
#         ... (共 5 个) ...
#
# => 转发器缺失 -> vcruntime140.dll 加载失败 -> MSVCP140.dll 加载失败
#    -> 依赖它们的业务 DLL (OStrings.dll / ocUtils.dll / Outl.dll / opencv_*.dll /
#       mfc140u.dll 等) 全级联失败
#    -> 程序反复重试加载 -> 堆以约 850 MiB/秒 线性增长 -> 被 OOM 杀掉
#
# ------------------------------------------------------------------
# 依据: Wine 官方 bug tracker 的已知方案
# ------------------------------------------------------------------
#   Bug 39437 (winehq): 解压到 $WINEPREFIX/drive_c/windows/system32/ (强制覆盖)
#                       并把 msvcp140/vcruntime140/ucrtbase + api-ms-win-crt-* 全设为 native
#   Bug 40905 (winehq): 有效的 override 组合是
#                       api-ms-win-crt-runtime-l1-1-0.dll, api-ms-win-crt-stdio-l1-1-0.dll,
#                       ucrtbase, vcruntime140   全部 [native,builtin]
#   winetricks 的 vcrun2015 verb: 从 vc_redist 的 cab 里 cabextract 出 msvcp140.dll/ucrtbase.dll,
#                       并用 w_override_dlls 设那一长串 override
#
# ------------------------------------------------------------------
# 本脚本做什么
# ------------------------------------------------------------------
#   1. 下载微软官方 vc_redist.x86.exe / x64.exe (2015 版, winetricks 用的同一份,
#      sha256 已校验) —— 它的 a10 cab 里正好是 47 个 DLL:
#      15 个 api-ms-win-crt-* + 25 个 api-ms-win-core-* + 7 个 VC++ DLL
#   2. 装进 system32(64位) / syswow64(32位), 并把 cab 里的下划线文件名
#      api_ms_win_crt_X_l1_1_0.dll 还原成 Windows 风格的 api-ms-win-crt-X-l1-1-0.dll
#   3. 设置 winetricks 官方那串 override (native,builtin) 写入 user.reg
#   4. **不动** ucrtbase.dll (保留 Neutron 的精简版) 与 mfc140u.dll / mfcm140*
#   5. **不跑 wineboot -u** —— 那会 revert Neutron 的 patched natives (dwrite/dcomp/dxcore)
#
# ------------------------------------------------------------------
# ★ 两条绝对不能做的事 (本项目踩出来的) ★
# ------------------------------------------------------------------
#   [1] 不要覆盖 ucrtbase.dll
#       Neutron 特意把 ucrtbase 换成 122 KB 的精简版, 正是为了绕开 wine ntdll
#       缺 API set 映射的问题。装上微软原版 ucrtbase.dll 就会把 Neutron 的
#       绕路方案废掉, 反而需要那 25 个 api-ms-win-core-* 全都可用。
#       同理不要碰 mfc140u.dll —— prefix 里已有 vcredist 装的那份,
#       MFC 版本与目标软件编译时用的不一致反而可能出问题。
#   [2] 不要跑 `wineboot -u`
#       `wineboot -u` 会重新 provision prefix, 把 Neutron 手工 patch 过的
#       native DLL (dwrite / dcomp / dxcore) 全部 revert 回 wine builtin,
#       图形栈直接崩。
#
# ------------------------------------------------------------------
# 关于 set -e
# ------------------------------------------------------------------
# 本脚本**故意不用** `set -e`。本项目踩过这个坑: `set -e` + `pgrep`(无匹配
# 返回 1) / `grep -c`(0 匹配返回 1) / `find`(无结果返回 1) 会让脚本**静默退出**,
# 表现为"什么都没发生也没有报错"。所以用 `set -uo pipefail`, 并把每个可能
# 失败的地方显式写成 `if` 或加 `|| true`。

set -uo pipefail

# ------------------------------------------------------------------
# 参数解析
# ------------------------------------------------------------------
prefix="${WINEPREFIX:-$HOME/.wine}"
dry=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --prefix)  prefix="${2:-}"; shift 2 2>/dev/null || shift ;;
        --dry-run) dry=1; shift ;;
        -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "未知参数: $1" >&2; echo "用 --help 看用法" >&2; exit 2 ;;
    esac
done

if [ -z "$prefix" ]; then
    echo "❌ prefix 为空" >&2
    exit 2
fi

cache="${UCRT_CACHE_DIR:-$HOME/.cache/wine-ucrt-fwd}"
if [ $dry -eq 0 ]; then
    mkdir -p "$cache" 2>/dev/null || true
fi

# 微软官方 vc_redist 2015 版 (winetricks vcrun2015 verb 用的同一份)
X86_URL="https://download.microsoft.com/download/6/D/F/6DF3FF94-F7F9-4F0B-838C-A328D1A7D0EE/vc_redist.x86.exe"
X86_SHA="dafb8b5f4b46bfaf7faa1d0ad05211f5c9855f0005cd603f8b5037b6a708d6b6"
X64_URL="https://download.microsoft.com/download/6/D/F/6DF3FF94-F7F9-4F0B-838C-A328D1A7D0EE/vc_redist.x64.exe"
X64_SHA="d7257265dbc0635c96dd67ddf938a09abe0866cb2d4fa05f8b758c8644e724e4"

echo "════════════════════════════════════════════════════════"
echo " 给 wine prefix 安装 UCRT API set 转发器"
echo "════════════════════════════════════════════════════════"
echo "  prefix : $prefix"
echo "  缓存   : $cache"
[ $dry -eq 1 ] && echo "  模式   : [dry-run] 只报告, 不做任何修改"
echo

if [ ! -d "$prefix" ]; then
    echo "  ❌ prefix 目录不存在: $prefix" >&2
    exit 1
fi

# prefix 必须已初始化 (有 system32 才能装)。--dry-run 也要拦 ——
# 否则 dry-run 会一路打印"将安装到 system32"然后以 0 退出, 掩盖 prefix 根本不可用。
if [ ! -d "$prefix/drive_c/windows/system32" ]; then
    echo "  ❌ prefix 未初始化: 缺 $prefix/drive_c/windows/system32" >&2
    echo "     这不是一个可用的 wine prefix (或路径写错了)。" >&2
    exit 1
fi

# ------------------------------------------------------------------
# 1. 下载 + 校验
# ------------------------------------------------------------------
fetch() {
    local url="$1" sha="$2" out="$3"
    if [ -f "$out" ] && [ "$(sha256sum "$out" | cut -d' ' -f1)" = "$sha" ]; then
        echo "  ✅ $(basename "$out") 已缓存且校验通过"
        return 0
    fi
    echo "  ↓ 下载 $(basename "$out") ..."
    # ★ P2 修复：无网络时不能无限挂起——连接 15s / 总时长 120s 上限 ★
    if ! curl -fsSL --connect-timeout 15 --max-time 120 -o "$out" "$url"; then
        echo "  ❌ 下载失败: $url"
        return 1
    fi
    local got
    got=$(sha256sum "$out" | cut -d' ' -f1)
    if [ "$got" != "$sha" ]; then
        echo "  ❌ sha256 不匹配 (期望 $sha, 实得 $got)"
        return 1
    fi
    echo "  ✅ $(basename "$out") 下载完成且 sha256 匹配"
    return 0
}

echo "=== 1. 下载微软官方 vc_redist (sha256 校验) ==="
if [ $dry -eq 1 ]; then
    echo "  [dry-run] 将下载:"
    echo "    $X86_URL"
    echo "    $X64_URL"
else
    fetch "$X86_URL" "$X86_SHA" "$cache/vc_redist.x86.exe" || exit 1
    fetch "$X64_URL" "$X64_SHA" "$cache/vc_redist.x64.exe" || exit 1
fi
echo

# ------------------------------------------------------------------
# 2. 提取内层 cab (a10)
# ------------------------------------------------------------------
extract_a10() {
    local exe="$1" out="$2"
    rm -rf "$out" 2>/dev/null || true
    mkdir -p "$out" || return 1
    cabextract -F 'a10' -d "$out" "$exe" >/dev/null 2>&1
    if [ ! -f "$out/a10" ]; then
        echo "  ❌ $exe 里找不到 a10 cab (cabextract 装了吗?)"
        return 1
    fi
    rm -rf "$out/files" 2>/dev/null || true
    mkdir -p "$out/files" || return 1
    cabextract -d "$out/files" "$out/a10" >/dev/null 2>&1
    echo "  ✅ $(basename "$exe") -> a10 -> $(ls "$out/files" 2>/dev/null | wc -l) 个文件"
    return 0
}

echo "=== 2. 提取 DLL ==="
if [ $dry -eq 1 ]; then
    echo "  [dry-run] 将用 cabextract 提取 a10 cab"
else
    extract_a10 "$cache/vc_redist.x86.exe" "$cache/x86" || exit 1
    extract_a10 "$cache/vc_redist.x64.exe" "$cache/x64" || exit 1
fi
echo

# ------------------------------------------------------------------
# 3. 安装
# ------------------------------------------------------------------
# cab 里的名字: api_ms_win_crt_runtime_l1_1_0.dll
# Windows 里的名字: api-ms-win-crt-runtime-l1-1-0.dll
# 规则: api_ms_win_(crt|core)_X  ->  api-ms-win-(crt|core)-X   (X 里的 _ 换成 -)
install_dlls() {
    local src="$1" dst="$2" label="$3"
    local n=0 skipped=0
    if [ ! -d "$src" ]; then
        echo "  ⚠️  $label: 源目录不存在 ($src)"
        return 0
    fi
    if [ ! -d "$dst" ]; then
        echo "  ⚠️  $label: 目标目录不存在 ($dst), 跳过"
        return 0
    fi
    for f in "$src"/*; do
        [ -f "$f" ] || continue
        local bn new
        bn=$(basename "$f")
        if [ "${bn#api_ms_win_crt_}" != "$bn" ] || [ "${bn#api_ms_win_core_}" != "$bn" ]; then
            new=$(echo "$bn" | sed -E 's/^api_ms_win_(crt|core)_(.*)$/api-ms-win-\1-\2/' | tr '_' '-')
        else
            new="$bn"
        fi
        # ★ 绝对不能覆盖的文件 ★
        #   ucrtbase.dll  -> Neutron 特意换的 122 KB 精简版, 覆盖会废掉绕路方案
        #   mfc140*/mfcm140* -> prefix 里已有 vcredist 装的那份, 版本不一致反而出问题
        case "$new" in
            ucrtbase.dll|ucrtbase_orig.dll|mfc140*|mfcm140*)
                echo "    ⏭  跳过 $new (必须保留 prefix 里已有的版本)"
                skipped=$((skipped+1))
                continue
                ;;
        esac
        if [ $dry -eq 1 ]; then
            echo "    (dry) $label/$new"
        else
            if cp -f "$f" "$dst/$new" 2>/dev/null; then
                n=$((n+1))
                # 记录实际安装的文件名，供 vendor-originlab §6.3 精确回滚
                [ -n "${MANIFEST:-}" ] && printf '%s\n' "$new" >> "$MANIFEST" 2>/dev/null || true
            else
                echo "    ❌ 写入失败: $label/$new"
            fi
        fi
    done
    if [ $dry -eq 0 ]; then
        echo "  ✅ $label: 安装 $n 个 DLL, 跳过 $skipped 个"
    fi
    return 0
}

echo "=== 3. 安装 DLL ==="
if [ $dry -eq 1 ]; then
    echo "  [dry-run] 不实际写入"
else
    # ★ 备份所有将被 cp -f 覆盖的同名 DLL（不止 api-ms-win-*）★
    # 覆盖清单含 api-ms-win-crt/core + 7 个 VC++ DLL；只备份前者会导致
    # msvcp140/vcruntime140 等被旧版静默降级且无法回滚。
    bak="$HOME/.local/state/wine-ucrt-fwd/backup-$(basename "$prefix")-$(date +%m%d-%H%M%S)"
    if mkdir -p "$bak" 2>/dev/null; then
        for scope in system32 syswow64; do
            d="$prefix/drive_c/windows/$scope"
            [ -d "$d" ] || continue
            for f in "$d"/*.dll; do
                [ -f "$f" ] || continue
                bn=$(basename "$f")
                case "$bn" in
                    api-ms-win-crt-*|api-ms-win-core-*|msvcp140*|vcruntime140*|concrt140*|vcomp140*|vcamp140*|vccorlib140*|atl140*)
                        cp -a "$f" "$bak/$scope-$bn" 2>/dev/null || true
                        ;;
                esac
            done
        done
        echo "  已备份现有 DLL（含 VC++ 运行库）到 $bak"
    else
        echo "  ⚠️  备份目录创建失败, 继续 (无备份)"
    fi
fi

if [ $dry -eq 1 ]; then
    echo "  [dry-run] 将从 x64 cab 装到 system32, 从 x86 cab 装到 syswow64"
    echo "  [dry-run] 规则: api_ms_win_crt_X_l1_1_0.dll -> api-ms-win-crt-X-l1-1-0.dll"
    echo "  [dry-run] 跳过: ucrtbase.dll / mfc140* / mfcm140*"
else
    # 安装清单：记录本次实际写入的文件名（去重），供回滚精确删除，不用通配符
    MANIFEST="$HOME/.local/state/wine-ucrt-fwd/installed-api-ms-win.txt"
    mkdir -p "$(dirname "$MANIFEST")" 2>/dev/null || true
    : > "$MANIFEST" 2>/dev/null || MANIFEST=""
    if [ -n "$MANIFEST" ]; then
        echo "  安装清单: $MANIFEST"
        echo "  回滚时按此清单逐个删，勿用通配符（会误删 Wine 自带同名 DLL）"
    fi
    install_dlls "$cache/x64/files" "$prefix/drive_c/windows/system32" "system32(64位)"
    install_dlls "$cache/x86/files" "$prefix/drive_c/windows/syswow64" "syswow64(32位)"
    if [ -n "$MANIFEST" ]; then
        sort -u "$MANIFEST" -o "$MANIFEST" 2>/dev/null || true
    fi
fi
echo

# ------------------------------------------------------------------
# 4. 设置 override
# ------------------------------------------------------------------
# winetricks vcrun2015 verb 的官方组合 + vcrun2022 补充的 _1/_2/atomic_wait/codecvt
OVERRIDES="api-ms-win-crt-private-l1-1-0 api-ms-win-crt-conio-l1-1-0 api-ms-win-crt-convert-l1-1-0 api-ms-win-crt-environment-l1-1-0 api-ms-win-crt-filesystem-l1-1-0 api-ms-win-crt-heap-l1-1-0 api-ms-win-crt-locale-l1-1-0 api-ms-win-crt-math-l1-1-0 api-ms-win-crt-multibyte-l1-1-0 api-ms-win-crt-process-l1-1-0 api-ms-win-crt-runtime-l1-1-0 api-ms-win-crt-stdio-l1-1-0 api-ms-win-crt-string-l1-1-0 api-ms-win-crt-utility-l1-1-0 api-ms-win-crt-time-l1-1-0 atl140 concrt140 msvcp140 msvcp140_1 msvcp140_2 msvcp140_atomic_wait msvcp140_codecvt_ids ucrtbase vcamp140 vcomp140 vccorlib140 vcruntime140 vcruntime140_1"

echo "=== 4. 设置 DLL override (native,builtin) ==="
if [ $dry -eq 1 ]; then
    echo "  [dry-run] 将写入 user.reg 的 [Software\\Wine\\DllOverrides]:"
    for name in $OVERRIDES; do echo "    \"$name\"=\"native,builtin\""; done
    echo "  [dry-run] 同时会删掉所有 \"*前缀\" 条目 (它们匹配不到任何 DLL, 只会误导)"
else
    if ! command -v python3 >/dev/null 2>&1; then
        echo "  ❌ 需要 python3 来安全地改 user.reg" >&2
        exit 1
    fi
    if python3 - "$prefix/user.reg" "$OVERRIDES" <<'PYEOF'
import re, sys, os, shutil, tempfile, time
p, ov = sys.argv[1], sys.argv[2]
try:
    t = open(p, encoding='utf-8', errors='replace').read()
except FileNotFoundError:
    print("  ❌ 找不到 %s" % p)
    sys.exit(1)
# ★ 先备份再改：就地 open(p,'w') 在中断/磁盘满时会截断注册表 ★
try:
    shutil.copy2(p, p + '.bak-ucrt-' + time.strftime('%Y%m%d-%H%M%S'))
except OSError as e:
    print("  ❌ 备份 %s 失败，拒绝继续: %s" % (p, e))
    sys.exit(1)
names = ov.split()
# 删掉所有 * 前缀条目(它们匹配不到任何 DLL, 只会误导), 换成显式的
t = re.sub(r'"\*[A-Za-z0-9_]+"="[^"]*"\n', '', t)
# ★ 空值条目("xxx"="")在 wine 里等于"移除该 override" -> 走默认(builtin 优先)。
#   vcruntime140 的空值条目是 Neutron 自带的, 但那条链是断的:
#       vcruntime140_1 (native,builtin) -> vcruntime140 (空值 -> builtin)
#       -> neutron 定制 wine 的 builtin VC++ 加载链不成立 -> 整条链失败
#   改成 native,builtin 让 wine 去 prefix 找微软真品(依赖 api-ms-win-crt-*, 已装)。
for name in names:
    t = t.replace('"%s"=""' % name, '"%s"="native,builtin"' % name)
extra = "\n".join('"%s"="native,builtin"' % n for n in names)
m = re.search(r'\[Software\\\\Wine\\\\DllOverrides\]', t)
if m:
    i = t.index('"', m.end())
    t = t[:i] + extra + "\n" + t[i:]
else:
    t += '\n[Software\\\\Wine\\\\DllOverrides]\n' + extra + '\n'
# ★ 原子写：先写同目录临时文件，fsync 后 os.replace，避免中途截断 ★
d = os.path.dirname(p) or '.'
fd, tmp = tempfile.mkstemp(prefix='.user.reg.ucrt-', dir=d)
try:
    with os.fdopen(fd, 'w', encoding='utf-8', errors='replace') as fh:
        fh.write(t)
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(tmp, p)
except OSError as e:
    try: os.unlink(tmp)
    except OSError: pass
    print("  ❌ 原子写 %s 失败（原文件未动）: %s" % (p, e))
    sys.exit(1)
print("  ✅ 已写入 %d 条显式 override, 并把空值条目改成 native,builtin（已备份+原子写）" % len(names))
PYEOF
    then
        :
    else
        echo "  ❌ 写 user.reg 失败" >&2
        exit 1
    fi
fi
echo

# ------------------------------------------------------------------
# 5. 校验
# ------------------------------------------------------------------
echo "=== 5. 校验 ==="
if [ $dry -eq 0 ]; then
    s32="$prefix/drive_c/windows/system32"
    sw64="$prefix/drive_c/windows/syswow64"
    s32c=$(find "$s32" -maxdepth 1 -name 'api-ms-win-crt-*' 2>/dev/null | wc -l)
    s32k=$(find "$s32" -maxdepth 1 -name 'api-ms-win-core-*' 2>/dev/null | wc -l)
    swc=$(find "$sw64" -maxdepth 1 -name 'api-ms-win-crt-*' 2>/dev/null | wc -l)
    swk=$(find "$sw64" -maxdepth 1 -name 'api-ms-win-core-*' 2>/dev/null | wc -l)
    echo "  system32 : api-ms-win-crt $s32c 个, api-ms-win-core $s32k 个"
    echo "  syswow64 : api-ms-win-crt $swc 个, api-ms-win-core $swk 个"
    echo
    # 确认 ucrtbase 没被换掉
    if [ -f "$s32/ucrtbase.dll" ]; then
        # ★ P2 修复：stat -c 是 GNU 专属，BSD/macOS 用 -f %z ★
        ucsz=$(stat -c %s "$s32/ucrtbase.dll" 2>/dev/null \
               || stat -f %z "$s32/ucrtbase.dll" 2>/dev/null || echo 0)
        if [ "$ucsz" -gt 500000 ]; then
            echo "  ⚠️  ucrtbase.dll 有 $ucsz 字节 (像是微软原版)。"
            echo "      Neutron 的精简版约 122 KB。若这确实是原版, Neutron 的绕路方案失效。"
            echo "      建议从备份恢复: $bak"
        else
            echo "  ✅ ucrtbase.dll $ucsz 字节 (精简版, 未被覆盖)"
        fi
    fi
    echo
    echo "=== 6. 启动验证 ==="
    echo "  用你的启动器直接启动目标软件, 然后看是否还有 import_dll 报错:"
    echo "    diag-dll-load.sh --prefix \"$prefix\" --exe <你的exe>"
    echo
    echo "  ★ 注意: 启动器的 WINEDLLOVERRIDES 不要在 env 里重复设 VC++ 的 override ★"
    echo "    原因 1: env 里每个 DLL 的取值是 n / b / n,b —— n=只用 native, b=只用"
    echo "            builtin, n,b=逗号分隔的**加载顺序**(先 native 再 builtin)。"
    echo "            写 \"nb\" 是**非法**的; 不同 DLL 用分号分隔, 空值表示禁用该 override。"
    echo "            \"native,builtin\" 这种写法只在**注册表**的 DllOverrides 里有效。"
    echo "    原因 2: 实测 env 里带 vcruntime140=n / msvcp140=n 会让程序**更早死**。"
    echo "    => VC++ 的 override 全交给 user.reg, env 里只留 mscoree=n,mshtml=b。"
    echo
    echo "  ★ 不要跑 wineboot -u ★ —— 会 revert Neutron patched natives (dwrite/dcomp/dxcore)"
else
    echo "  [dry-run] 未做任何修改"
    echo
    echo "  去掉 --dry-run 真正执行:"
    echo "    $0 --prefix \"$prefix\""
fi
echo

echo
echo "== NEXT =="
echo "下一步 : scripts/verify-app.sh --prefix \"$prefix\" --exe <exe> --run-dir <run-dir>"
echo "该读   : references/patching.md §3 安全流程"
echo "若失败 : 先看本次安装日志与 ucrtbase 备份；必要时用 snapshot-prefix.sh 回滚"
echo "禁止   : 定制 prefix 上 wineboot -u / 未验证就叠加 fix-dll-case"

exit 0
