#!/usr/bin/env bash
# analyze-installer.sh —— 安装前预检：解包安装器、静态分析依赖、出可行性报告
#
# 用法：
#   analyze-installer.sh --file <安装包> [--out <报告路径>] [--keep]
#   analyze-installer.sh --file setup.exe --out report.md
#   analyze-installer.sh --file app.msi --keep      # 保留解包目录供进一步检查
#   analyze-installer.sh --file <包> --facts facts.json          # 只导出机器可读事实
#   analyze-installer.sh --file <包> --plan plan.json --prefix <P> # 事实 + 规则 → 可执行计划
#
# 为什么需要它：
#   专业软件在 Wine 下失败，绝大多数不是因为"装不上"，而是装完后在某一层缺依赖：
#     · 缺 VC++/UCRT 转发器 → 启动即 OOM 或 DLL not found
#     · 依赖 .NET / MFC / Qt → 需要 winetricks 预装
#     · 依赖 IE/MSHTML → 登录/起始页白框
#     · 依赖 D3D/DirectWrite/DComp → 图形层问题
#     · 带加密狗/许可驱动 → 结构上无解
#   这些信息全在安装包的 PE 导入表里。先解包看一眼，能提前避开 80% 的瞎试。
#
# 它做什么：
#   1. 识别安装器类型（MSI / NSIS / Inno / InstallShield / 7z SFX / ISO / 裸 exe）
#   2. 用对应工具解包（msiextract / 7z / innoextract / cabextract，缺哪个降级）
#   3. 找主程序 PE 与若干候选 exe/dll
#   4. 用 objdump 读导入表，把依赖按"风险类别"分组
#   5. 映射到本 skill 的五层关卡，输出 Markdown 报告与建议步骤
#   6. 可选：导出 facts.json（机器可读）与 plan.json（规则引擎合成，交给 apply-plan.sh）
#
# 依赖（缺则自动降级，不中断）：
#   必需：file、objdump（binutils）
#   可选：7z（p7zip-full）、msiextract（msitools）、innoextract、cabextract、python3
#
# 退出码：0 分析完成；1 无法识别/无法解包；2 参数错误
#
# ★ 本脚本只读安装包、只写临时目录与报告，不碰 prefix、不执行安装器。★
# shellcheck shell=bash

set -uo pipefail
# shellcheck source=lib/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

FILE=""
OUT=""
KEEP=0
TMP=""
FACTS=""
PLAN=""
PREFIX=""
APP=""
SLUG=""
CUSTOM_WINE=""

usage() {
    sed -n '2,48p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

cleanup() {
    if [ "$KEEP" -eq 0 ] && [ -n "$TMP" ] && [ -d "$TMP" ]; then
        rm -rf "$TMP"
    elif [ -n "$TMP" ]; then
        printf '  解包目录已保留: %s\n' "$TMP"
    fi
}

while [ $# -gt 0 ]; do
    case "$1" in
        --file)   [ $# -ge 2 ] || { wpa_err "--file 缺少取值"; exit 2; }; FILE="${2:-}"; shift 2 ;;
        --out)    [ $# -ge 2 ] || { wpa_err "--out 缺少取值"; exit 2; }; OUT="${2:-}"; shift 2 ;;
        --facts)  [ $# -ge 2 ] || { wpa_err "--facts 缺少取值"; exit 2; }; FACTS="${2:-}"; shift 2 ;;
        --plan)   [ $# -ge 2 ] || { wpa_err "--plan 缺少取值"; exit 2; }; PLAN="${2:-}"; shift 2 ;;
        --prefix) [ $# -ge 2 ] || { wpa_err "--prefix 缺少取值"; exit 2; }; PREFIX="${2:-}"; shift 2 ;;
        --app)    [ $# -ge 2 ] || { wpa_err "--app 缺少取值"; exit 2; }; APP="${2:-}"; shift 2 ;;
        --slug)   [ $# -ge 2 ] || { wpa_err "--slug 缺少取值"; exit 2; }; SLUG="${2:-}"; shift 2 ;;
        --custom-wine) [ $# -ge 2 ] || { wpa_err "--custom-wine 缺少取值"; exit 2; }; CUSTOM_WINE="${2:-}"; shift 2 ;;
        --keep) KEEP=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf '未知参数: %s\n' "$1" >&2; usage >&2; exit 2 ;;
    esac
done

if [ -z "$FILE" ]; then
    printf '缺少 --file <安装包>\n' >&2; usage >&2; exit 2
fi
if [ ! -f "$FILE" ] && [ ! -d "$FILE" ]; then
    printf '文件不存在: %s\n' "$FILE" >&2; exit 1
fi

command -v objdump >/dev/null 2>&1 || { printf '缺少 objdump（装 binutils）\n' >&2; exit 1; }
command -v file    >/dev/null 2>&1 || { printf '缺少 file 命令\n' >&2; exit 1; }

FILE_ABS="$(readlink -f "$FILE")"
BASE="$(basename "$FILE_ABS")"
SIZE="$(du -sh "$FILE_ABS" 2>/dev/null | cut -f1)"
# 目录型离线包没有单一 sha256；单文件才有
if [ -f "$FILE_ABS" ]; then
    SHA="$(sha256sum "$FILE_ABS" 2>/dev/null | cut -d' ' -f1 | cut -c1-16)"
else
    SHA="（目录型包，无单一哈希）"
fi
TMP="$(mktemp -d "${TMPDIR:-/tmp}/wine-preflight.XXXXXX")"
EXTRACT="$TMP/extract"
mkdir -p "$EXTRACT"

[ -z "$OUT" ] && OUT="$PWD/preflight-${BASE}.md"

printf '════════════════════════════════════════════\n'
printf ' 安装包预检: %s\n' "$BASE"
printf '════════════════════════════════════════════\n'

# ---------------------------------------------------------------- 1. 识别类型
# 判据优先级：目录型离线包 > magic > 扩展名 > 内容特征
TYPE="unknown"; TYPE_DESC=""; EXTRACTOR=""
ODIS=0; ODIS_PRODUCT=""; ODIS_BUILD=""; ODIS_CER=0; ODIS_DDA=0; ODIS_DIR=""
MAGIC="$(file -b "$FILE_ABS" 2>/dev/null || echo '')"

# ★ 目录型离线包（Adobe ESD / Creative Cloud 离线介质、Autodesk ODIS 等）★
#   这类"安装包"是**一个目录**而不是单个文件，必须在单文件逻辑之前识别，
#   否则会被当成未知类型、给出错误的风险预判。
if [ -d "$FILE_ABS" ]; then
    TYPE="offline-dir"; TYPE_DESC="目录型离线安装包（Adobe ESD / CC 离线介质一类）"; EXTRACTOR=""
    # 识别具体产品与版本
    _apps=""
    if [ -d "$FILE_ABS/products" ]; then
        for d in "$FILE_ABS"/products/*/; do
            [ -d "$d" ] || continue
            _sap=$(basename "$d")
            _ver=$(grep -o '"CodexVersion"[[:space:]]*:[[:space:]]*"[^"]*"' "$d"/[Aa]pplication.json 2>/dev/null \
                   | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
            _nm=$(grep -o '"Name"[[:space:]]*:[[:space:]]*"[^"]*"' "$d"/[Aa]pplication.json 2>/dev/null \
                  | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
            _pf=$(grep -o '"Platform"[[:space:]]*:[[:space:]]*"[^"]*"' "$d"/[Aa]pplication.json 2>/dev/null \
                  | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
            _apps="$_apps$_sap:$_nm$_ver/$_pf "
        done
    fi
    OFFLINE_APPS="$_apps"
fi

case "$MAGIC" in
    *"MSI"*|*"Windows Installer"*) TYPE="msi"; TYPE_DESC="Windows Installer (MSI)"; EXTRACTOR="msi" ;;
    *"Nullsoft"*|*"NSIS"*)         TYPE="nsis"; TYPE_DESC="NSIS 自解压安装器"; EXTRACTOR="7z" ;;
    *"Inno Setup"*)                TYPE="inno"; TYPE_DESC="Inno Setup 安装器"; EXTRACTOR="inno" ;;
    *"InstallShield"*)             TYPE="is";   TYPE_DESC="InstallShield 安装器"; EXTRACTOR="7z" ;;
    *"7-zip"*|*"self-extracting"*) TYPE="7zsfx"; TYPE_DESC="7-Zip 自解压"; EXTRACTOR="7z" ;;
    *"ISO 9660"*|*"UDF"*)          TYPE="iso";  TYPE_DESC="光盘镜像"; EXTRACTOR="7z" ;;
    *"PE32"*)                      TYPE="pe";   TYPE_DESC="Windows PE 可执行文件"; EXTRACTOR="7z" ;;
esac

# 扩展名兜底
if [ "$TYPE" = "unknown" ]; then
    case "${BASE##*.}" in
        msi) TYPE="msi"; TYPE_DESC="Windows Installer (MSI)"; EXTRACTOR="msi" ;;
        msix|appx) TYPE="msix"; TYPE_DESC="MSIX/APPX 包"; EXTRACTOR="7z" ;;
        iso) TYPE="iso"; TYPE_DESC="光盘镜像"; EXTRACTOR="7z" ;;
        exe) TYPE="pe";  TYPE_DESC="Windows 可执行文件"; EXTRACTOR="7z" ;;
    esac
fi

# Autodesk ODIS：setup.xml + Setup.exe/ODIS/，与 Adobe products/ 结构不同。
# 既支持直接传 Setup 目录，也支持只传 Setup.exe（向父目录找 bundle）。
if [ -d "$FILE_ABS" ]; then
    ODIS_DIR="$FILE_ABS"
elif [ -f "$FILE_ABS" ] && [ "$(basename "$FILE_ABS")" = "Setup.exe" ]; then
    ODIS_DIR="$(dirname "$FILE_ABS")"
fi
if [ -n "$ODIS_DIR" ] && [ -f "$ODIS_DIR/setup.xml" ] \
   && { [ -f "$ODIS_DIR/Setup.exe" ] || [ -d "$ODIS_DIR/ODIS" ]; }; then
    TYPE="autodesk-odis"; TYPE_DESC="Autodesk ODIS 离线安装包"; EXTRACTOR=""
    ODIS=1
    ODIS_PRODUCT="$(sed -n 's:.*<DisplayName>\(.*\)</DisplayName>.*:\1:p' "$ODIS_DIR/setup.xml" 2>/dev/null | head -1)"
    ODIS_BUILD="$(sed -n 's:.*<BuildNumber>\(.*\)</BuildNumber>.*:\1:p' "$ODIS_DIR/setup.xml" 2>/dev/null | head -1)"
    SIZE="$(du -sh "$ODIS_DIR" 2>/dev/null | cut -f1)"
    [ -n "$ODIS_PRODUCT" ] && OFFLINE_APPS="$ODIS_PRODUCT"
    if [ -f "$ODIS_DIR/x64/acadprivate/pkg.acadprivate.xml" ] \
       && grep -q 'pkg.cer.xml' "$ODIS_DIR/x64/acadprivate/pkg.acadprivate.xml" 2>/dev/null; then
        ODIS_CER=1
    fi
    if [ -f "$ODIS_DIR/ODIS/AdODIS-installer.exe" ] \
       || [ -f "$ODIS_DIR/ODIS/DownloadManager.exe" ]; then
        ODIS_DDA=1
    fi
fi

printf '  类型      : %s (%s)\n' "$TYPE_DESC" "$TYPE"
printf '  大小      : %s\n' "$SIZE"
printf '  sha256[:16]: %s\n' "$SHA"
printf '  magic     : %s\n' "${MAGIC:0:80}"

# 目录型离线包：打印产品清单 + 高价值警告
if [ "$TYPE" = "autodesk-odis" ]; then
    printf '  Autodesk  : %s\n' "${ODIS_PRODUCT:-（未解析到 DisplayName）}"
    printf '  Build     : %s\n' "${ODIS_BUILD:-（未解析到 BuildNumber）}"
    printf '  CER 依赖  : %s\n' "$([ "$ODIS_CER" -eq 1 ] && echo '有（pkg.cer.xml）' || echo '无')"
    printf '  ODIS/DDA  : %s\n' "$([ "$ODIS_DDA" -eq 1 ] && echo '有（AdODIS/DownloadManager）' || echo '无')"
    printf '\n'
    printf '  ★ Autodesk ODIS 专项:\n'
    printf '    1) CER Service 在 Wine 下安装服务失败（MSI 1627）会让 ODIS 整体回滚。\n'
    printf '       复制介质到可写目录，删除 x64/acadprivate/pkg.acadprivate.xml 里的\n'
    printf '       pkg.cer.xml 依赖；这是已知 workaround，不是官方支持。\n'
    printf '    2) 已安装的 ODIS Installer 可能去下载 DDA-Core，DownloadManager 卡在\n'
    printf '       "Preparing..."。用 Setup.exe 引导出的临时 DDA Installer，或等它的\n'
    printf '       DDA 子进程结束；不要直接调 AdODIS/V1/Installer.exe -i install。\n'
    printf '    3) 2026 的许可 HTTP 端口实测为 37757（动态；从 AdskLicensingService.log 读）。\n'
    printf '       认证页的登录按钮走 clic://，宿主浏览器接不了，必须用内嵌 WebView2。\n'
    printf '       详见 references/vendor-autodesk.md 与 references/cases/autocad-2026.md。\n'
    printf '\n'
elif [ "$TYPE" = "offline-dir" ]; then
    printf '  包含产品  : %s\n' "${OFFLINE_APPS:-（未在 products/ 下找到清单）}"
    printf '\n'
    printf '  ★ 两条必查项:\n'
    printf '    1) 清单文件名大小写: Linux 区分大小写, 多数工具按 <SAP>/Application.json 查找,\n'
    printf '       而包内通常是 application.json —— 不补软链会被判为"不是有效离线包":\n'
    printf '         for d in "%s"/products/*/; do [ -f "$d/application.json" ] && \\\n' "$FILE_ABS"
    printf '           [ ! -e "$d/Application.json" ] && ln -sfn application.json "$d/Application.json"; done\n'
    printf '    2) 安装器位数: Set-up.exe / 安装管理器通常是 32 位 stub。payload 是 64 位不代表装得上:\n'
    printf '       32 位引导器要有可用的 32 位执行能力(wow64), 而"文件齐全"不等于"能跑"。\n'
    printf '       装之前先实测, 别等安装器零日志卡住:\n'
    printf '         scripts/probe-32bit.sh --wine <wine> --prefix <已初始化的 prefix>\n'
    printf '       退出码 0=可运行 1=报错 2=挂死 3=无法判定 —— 非 0 就别在这台机上硬装。\n'
    printf '       详见 references/methodology.md §1.3 与 references/vendor-adobe.md §6.3\n'
    printf '\n'
fi

# ---------------------------------------------------------------- 2. 解包
# 工具可用性
have_7z=0;      command -v 7z >/dev/null 2>&1 && have_7z=1
have_msi=0;     command -v msiextract >/dev/null 2>&1 && have_msi=1
have_inno=0;    command -v innoextract >/dev/null 2>&1 && have_inno=1
have_cab=0;     command -v cabextract >/dev/null 2>&1 && have_cab=1
have_bsdtar=0;  command -v bsdtar >/dev/null 2>&1 && have_bsdtar=1

EXTRACTED=0
NOTES=""

# 缺工具时给出可执行的安装命令（比只说"解包失败"有用）
missing_hint() {
    local need=""
    case "$TYPE" in
        msi)  need="msitools（提供 msiextract）";;
        inno) need="innoextract";;
        *)    need="p7zip-full（提供 7z）";;
    esac
    printf '\n  ⚠️  缺少解包工具：%s\n' "$need"
    printf '     Debian/Ubuntu: sudo apt install msitools innoextract p7zip-full\n'
    printf '     Fedora:        sudo dnf install msitools innoextract p7zip\n'
    printf '     （不装也能继续：会退化为分析安装器自身的导入表）\n'
}

try_extract() {
    local tool="$1"; shift
    case "$tool" in
        msi)
            if [ $have_msi -eq 1 ]; then
                msiextract -C "$EXTRACT" "$FILE_ABS" >/dev/null 2>&1 && return 0
            fi
            if [ $have_7z -eq 1 ]; then
                7z x -y -o"$EXTRACT" "$FILE_ABS" >/dev/null 2>&1 && return 0
            fi
            ;;
        inno)
            if [ $have_inno -eq 1 ]; then
                innoextract -s -d "$EXTRACT" "$FILE_ABS" >/dev/null 2>&1 && return 0
            fi
            if [ $have_7z -eq 1 ]; then
                7z x -y -o"$EXTRACT" "$FILE_ABS" >/dev/null 2>&1 && return 0
            fi
            ;;
        7z)
            if [ $have_7z -eq 1 ]; then
                7z x -y -o"$EXTRACT" "$FILE_ABS" >/dev/null 2>&1 && return 0
            fi
            # libarchive 兜底：bsdtar 能处理不少 7z/cab/zip/iso
            if [ $have_bsdtar -eq 1 ]; then
                bsdtar -xf "$FILE_ABS" -C "$EXTRACT" >/dev/null 2>&1 && return 0
            fi
            ;;
    esac
    return 1
}

printf '\n  → 解包中'
if [ "$TYPE" = "offline-dir" ] || [ "$TYPE" = "autodesk-odis" ]; then
    # 目录型离线包不需要解包：payload 本来就是目录里的文件
    printf ' … 跳过（目录型包无需解包）\n'
    # ★ 目录型/ODIS 包的 payload 就在包里：把 EXTRACT 指向包目录，后面的主程序
    #   发现与导入表分析才能复用同一套逻辑。注意 cleanup 只删 $TMP，不会碰用户介质。
    EXTRACT="${ODIS_DIR:-$FILE_ABS}"
    EXTRACTED=1
elif try_extract "$EXTRACTOR"; then
    EXTRACTED=1
    printf ' … 成功\n'
else
    printf ' … 失败\n'
    # MSI 兜底：直接把文件当 cab 试
    if [ "$TYPE" = "msi" ] && [ $have_cab -eq 1 ]; then
        if cabextract -q -d "$EXTRACT" "$FILE_ABS" >/dev/null 2>&1; then
            EXTRACTED=1
            NOTES="$NOTES\n- msiextract 不可用，用 cabextract 解出了内嵌 cab（可能不完整）"
            printf '  → cabextract 兜底成功\n'
        fi
    fi
    if [ $EXTRACTED -eq 0 ] && [ "$TYPE" != "pe" ]; then
        NOTES="$NOTES\n- **解包失败**：缺工具或包被加密/分卷（见终端提示的安装命令）"
        missing_hint
    fi
fi

# 统计解包结果
N_FILES=0; N_PE=0
if [ $EXTRACTED -eq 1 ]; then
    N_FILES=$(find "$EXTRACT" -type f 2>/dev/null | wc -l)
    N_PE=$(find "$EXTRACT" -type f \( -iname '*.exe' -o -iname '*.dll' -o -iname '*.sys' \) 2>/dev/null | wc -l)
    printf '  包内文件  : %s 个（其中 exe/dll/sys: %s）\n' "$N_FILES" "$N_PE"
fi

# ---------------------------------------------------------------- 3. 找主程序
MAIN_PE=""
SELF_PE=0   # 标记：直接把安装包本身当 PE 分析（解包失败或裸 exe）
if [ $EXTRACTED -eq 1 ] && [ "$N_PE" -gt 0 ]; then
    # 优先级：与安装包同名的 exe > 体积最大的 exe > 体积最大的 dll
    stem="${BASE%.*}"
    MAIN_PE="$(find "$EXTRACT" -type f -iname "${stem}.exe" 2>/dev/null | head -1)"
    if [ -z "$MAIN_PE" ]; then
        MAIN_PE="$(find "$EXTRACT" -type f -iname '*.exe' -printf '%s %p\n' 2>/dev/null \
                   | sort -rn | head -1 | cut -d' ' -f2-)"
    fi
    # 排除明显是安装器/卸载器的
    case "$(basename "$MAIN_PE" 2>/dev/null | tr 'A-Z' 'a-z')" in
        setup.exe|install.exe|unins*.exe) MAIN_PE="" ;;
    esac
fi

# ★ 解包失败、或包本身就是裸 PE 时，退化为"分析安装器自身" ★
#   即使拿不到内部文件，安装器自身的导入表仍能告诉我们：
#   它需要哪个 VC++ 运行库、是否 .NET、是否带加密狗驱动。
if [ $EXTRACTED -eq 0 ] && [ "$TYPE" = "pe" ]; then
    MAIN_PE="$FILE_ABS"
    SELF_PE=1
    NOTES="$NOTES\n- 未解包（安装器可能加密/分卷），已退化为**分析安装器自身**的导入表"
fi

# ---------------------------------------------------------------- 4. 分析依赖
# 收集所有 PE 的导入表，聚合 DLL 名（小写去重）
IMPORTS_FILE="$TMP/imports.txt"
: > "$IMPORTS_FILE"
ANALYZED=0
if [ $EXTRACTED -eq 1 ] && [ "$N_PE" -gt 0 ]; then
    # 只分析前 60 个最大的 PE，避免几万个文件跑太久
    find "$EXTRACT" -type f \( -iname '*.exe' -o -iname '*.dll' \) -printf '%s %p\n' 2>/dev/null \
        | sort -rn | head -60 | cut -d' ' -f2- | while IFS= read -r pe; do
            objdump -p "$pe" 2>/dev/null | sed -n 's/^\s*DLL Name:\s*//p'
        done | tr 'A-Z' 'a-z' | sed 's/\.dll$//' | sort -u > "$IMPORTS_FILE"
    ANALYZED=$(wc -l < "$IMPORTS_FILE")
elif [ "$SELF_PE" -eq 1 ] && [ -f "$FILE_ABS" ]; then
    # 退化路径：只分析安装器自身
    objdump -p "$FILE_ABS" 2>/dev/null | sed -n 's/^\s*DLL Name:\s*//p' \
        | tr 'A-Z' 'a-z' | sed 's/\.dll$//' | sort -u > "$IMPORTS_FILE"
    ANALYZED=$(wc -l < "$IMPORTS_FILE")
fi

# 架构判定
ARCH="未知"
if [ -n "$MAIN_PE" ] && [ -f "$MAIN_PE" ]; then
    case "$(file -b "$MAIN_PE" 2>/dev/null)" in
        *PE32+*) ARCH="64 位 (PE32+)" ;;
        *PE32*)  ARCH="32 位 (PE32)" ;;
    esac
fi

# .NET 检测：CLR 运行库头 + mscoree 导入
IS_DOTNET=0
if grep -qx 'mscoree' "$IMPORTS_FILE" 2>/dev/null; then IS_DOTNET=1; fi
if [ -n "$MAIN_PE" ] && [ -f "$MAIN_PE" ]; then
    if strings "$MAIN_PE" 2>/dev/null | grep -qE 'mscoree\.dll|\.NET Framework|BSJB'; then IS_DOTNET=1; fi
fi

# 依赖分类
classify() {
    # $1 = 类别名, $2 = 正则
    local name="$1" re="$2" hits
    hits="$(grep -E "$re" "$IMPORTS_FILE" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
    [ -n "$hits" ] && printf '%s|%s\n' "$name" "$hits"
}

CLASSIFIED="$TMP/classified.txt"
: > "$CLASSIFIED"
{
    classify "VC++ 运行库"      '^(vcruntime140|msvcp140|concrt140|vcomp140|vccorlib140|vcamp140|mfc140|mfc140u|atl140)'
    classify "UCRT 转发器"      '^api-ms-win-(crt|core)'
    classify "MFC / ATL"        '^(mfc|atl)[0-9]'
    classify "IE / MSHTML 控件" '^(mshtml|urlmon|jscript|vbscript|mshta|shdocvw|ieframe)'
    classify "DirectX / D3D"    '^(d3d9|d3d10|d3d11|d3d12|dxgi|ddraw|d3dcompiler|d2d1)'
    classify "DirectWrite/DComp" '^(dwrite|dcomp|dwmapi)'
    classify "OpenGL"           '^(opengl32|glu32|glew32)'
    classify "GDI / 图像"       '^(msimg32|gdiplus|gdi32|comctl32|comdlg32)'
    classify "音频"             '^(xaudio|x3daudio|dsound|dmusic|fmod)'
    classify "加密狗 / 许可驱动" '^(hasp|hardlock|sentinel|rockey|wibu|codemeter|aladdin)'
    classify "Qt 框架"          '^(qt[0-9]|qt5|qt6)'
    classify "Java 运行时"      '^(jvm|jawt|java)'
    classify "Python 运行时"    '^(python[0-9]+|python3)'
    classify "MSI / 安装引擎"   '^(msiexec|msi)$'
} >> "$CLASSIFIED" 2>/dev/null

# ---------------------------------------------------------------- 5. 风险预判
# 把分类结果映射到五层关卡；每条给"风险等级 + 建议动作"
RISK_FILE="$TMP/risk.txt"
: > "$RISK_FILE"

add_risk() {
    printf '%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" >> "$RISK_FILE"
}

if grep -q '^UCRT 转发器|' "$CLASSIFIED" 2>/dev/null; then
    add_risk "高" "第 1 层：UCRT 转发器" \
        "导入表直接引用了 api-ms-win-crt-*/api-ms-win-core-*" \
        "装完后先跑 scripts/install-ucrt-fwd.sh --prefix <P>，再跑 fix-dll-case.sh --apply"
fi
if grep -q '^VC++ 运行库|' "$CLASSIFIED" 2>/dev/null; then
    add_risk "高" "第 1 层：VC++ 运行库" \
        "依赖 vcruntime140/msvcp140 系列" \
        "确认 prefix 里有微软真品运行库；ext4 上必须补大写名硬链接（fix-dll-case.sh）"
fi
if grep -q '^MFC / ATL|' "$CLASSIFIED" 2>/dev/null; then
    add_risk "中" "第 1 层：MFC/ATL" \
        "依赖 MFC 运行库（mfc140u 等）" \
        "MFC 缺失会级联失败；用 winetricks vcrun2022 或从 vc_redist 提取"
fi
if [ "$IS_DOTNET" -eq 1 ]; then
    add_risk "高" "第 1 层：.NET" \
        "检测到 mscoree 导入或 CLR 头 → 需要 .NET Framework" \
        "winetricks dotnet48（安装时关闭所有 Wine 进程）；WINEDLLOVERRIDES 里 mscoree=n"
fi
if grep -q '^IE / MSHTML 控件|' "$CLASSIFIED" 2>/dev/null; then
    add_risk "中" "第 3/4 层：内嵌网页" \
        "依赖 MSHTML/urlmon → 起始页、登录页、许可页可能白框" \
        "优先命令行直接打开文档绕过起始页；登录 URL 交给系统浏览器；mshtml=b 走 Gecko"
fi
if grep -q '^DirectX / D3D|' "$CLASSIFIED" 2>/dev/null; then
    add_risk "中" "第 2 层：Direct3D" \
        "依赖 d3d11/dxgi 等" \
        "确认 Vulkan 可用（vulkaninfo）；必要时装 dxvk；专业 CAD 可能自带 ANGLE 而不走 DXVK"
fi
if grep -q '^DirectWrite/DComp|' "$CLASSIFIED" 2>/dev/null; then
    add_risk "中" "第 2 层：DWrite/DComp" \
        "依赖 dwrite/dcomp/dwmapi → 文字渲染与合成器相关" \
        "定制 Wine（Neutron）的 patched natives 不能丢：禁止 wineboot -u"
fi
if grep -q '^加密狗 / 许可驱动|' "$CLASSIFIED" 2>/dev/null; then
    add_risk "极高" "第 5 层：硬件许可" \
        "导入表含加密狗/许可驱动（hasp/sentinel/rockey 等）" \
        "结构上通常无解：Wine 无内核驱动加载能力。优先考虑厂商的网络许可或虚拟机方案"
fi
if grep -q '^Qt 框架|' "$CLASSIFIED" 2>/dev/null; then
    add_risk "低" "第 1 层：Qt" \
        "自带 Qt 运行库" \
        "Qt 一般自带 DLL，风险低；注意高 DPI 与字体渲染"
fi
if grep -q '^Java 运行时|' "$CLASSIFIED" 2>/dev/null; then
    add_risk "中" "第 1 层：Java" \
        "依赖 JVM" \
        "在 prefix 内装 Windows 版 JRE；Linux JRE 不能直接被 Wine 程序加载"
fi
if grep -q '^音频|' "$CLASSIFIED" 2>/dev/null; then
    add_risk "低" "第 2 层：音频" \
        "依赖 XAudio/DirectSound/DirectMusic" \
        "DirectMusic 在 Wine 下 very incomplete；无声可接受则忽略"
fi

# Autodesk ODIS：两个已知安装器阻断项
if [ "$ODIS" -eq 1 ]; then
    if [ "$ODIS_CER" -eq 1 ]; then
        add_risk "高" "安装器：CER Service（1627）" \
            "x64/acadprivate/pkg.acadprivate.xml 引用 pkg.cer.xml；Wine 下 CER 服务安装失败会让 ODIS 整体回滚" \
            "复制介质到可写目录，删除 pkg.cer.xml 依赖；见 references/vendor-autodesk.md 与 references/cases/autocad-2026.md"
    fi
    if [ "$ODIS_DDA" -eq 1 ]; then
        add_risk "中" "安装器：DDA 下载" \
            "已安装的 ODIS Installer 可能下载 DDA-Core，DownloadManager 卡在 Preparing" \
            "用 Setup.exe 引导出的临时 DDA Installer，或等 DDA 子进程结束；不要直接调 AdODIS/V1/Installer.exe -i install"
    fi
fi

# 架构风险
if [ "$ARCH" = "32 位 (PE32)" ] && [ "$ODIS" -eq 0 ]; then
    add_risk "中" "第 1 层：架构" \
        "主程序是 32 位" \
        "用 win32 prefix 更稳；win64 prefix 下靠 WoW64，偶发访问违例"
fi

# 无 PE 可分析
if [ "$ANALYZED" -eq 0 ]; then
    if [ $EXTRACTED -eq 0 ] && [ "$SELF_PE" -eq 0 ]; then
        add_risk "未知" "无法分析" \
            "安装包未成功解包，且不是可分析的 PE" \
            "装 7z/msitools/innoextract 后重跑；或先把安装器跑起来看它报什么错"
    else
        add_risk "未知" "无有效导入表" \
            "PE 导入表为空或读取失败" \
            "可能被打包/加壳；直接运行安装器观察报错"
    fi
fi

# ---------------------------------------------------------------- 6. 生成报告
{
    printf '# 安装包预检报告：%s\n\n' "$BASE"
    printf '> 由 `analyze-installer.sh` 生成。本报告只做静态分析，**未执行安装器、未修改任何 prefix**。\n'
    printf '> 生成时间：%s\n\n' "$(date '+%F %T')"

    printf '## 1. 基本信息\n\n'
    printf '| 项 | 值 |\n|---|---|\n'
    printf '| 文件 | `%s` |\n' "$FILE_ABS"
    printf '| 大小 | %s |\n' "$SIZE"
    printf '| 类型 | %s |\n' "$TYPE_DESC"
    printf '| sha256 前 16 位 | `%s` |\n' "$SHA"
    printf '| 主程序架构 | %s |\n' "$ARCH"
    printf '| 解包 | %s |\n' "$([ $EXTRACTED -eq 1 ] && echo "成功（$N_FILES 个文件，$N_PE 个 PE）" || echo '失败')"
    printf '| 分析 PE 数 | %s |\n' "$ANALYZED"
    printf '| .NET | %s |\n' "$([ "$IS_DOTNET" -eq 1 ] && echo '**是**' || echo '否')"
    printf '\n'

    if [ "$ODIS" -eq 1 ]; then
        printf '### Autodesk ODIS 专项\n\n'
        printf '| 项 | 值 |\n|---|---|\n'
        printf '| 产品 | %s |\n' "${ODIS_PRODUCT:-（未解析）}"
        printf '| Build | %s |\n' "${ODIS_BUILD:-（未解析）}"
        printf '| CER 依赖 | %s |\n' "$([ "$ODIS_CER" -eq 1 ] && echo '**有**（pkg.cer.xml）' || echo '无')"
        printf '| ODIS/DDA | %s |\n' "$([ "$ODIS_DDA" -eq 1 ] && echo '**有**（AdODIS/DownloadManager）' || echo '无')"
        printf '\n'
        printf '已知阻断：CER Service 1627 → ODIS 整体回滚；已安装 ODIS 下载 DDA-Core → 卡在 Preparing。\n'
        printf '处理顺序与完整命令见 `vendor-autodesk.md` 2026 段与 `docs/autocad-2026.md`。\n\n'
    fi

    if [ -n "$MAIN_PE" ]; then
        if [ "$SELF_PE" -eq 1 ]; then
            printf '**分析对象**：安装器自身 `%s`（%s）——未能解包到内部文件\n\n' "$BASE" "$SIZE"
        else
            printf '**主程序候选**：`%s`（%s）\n\n' "${MAIN_PE#$EXTRACT/}" "$(du -h "$MAIN_PE" 2>/dev/null | cut -f1)"
        fi
    fi

    if [ $EXTRACTED -eq 1 ] && [ "$N_FILES" -gt 0 ]; then
        printf '### 解包目录概览（前 20 项）\n\n```\n'
        find "$EXTRACT" -maxdepth 2 -mindepth 1 2>/dev/null | sed "s|$EXTRACT/||" | sort | head -20
        printf '```\n\n'
    fi

    printf '## 2. 依赖分类\n\n'
    if [ -s "$CLASSIFIED" ]; then
        printf '| 类别 | 依赖的 DLL |\n|---|---|\n'
        while IFS='|' read -r cat hits; do
            printf '| %s | `%s` |\n' "$cat" "$(printf '%s' "$hits" | sed 's/ /`, `/g')"
        done < "$CLASSIFIED"
    else
        printf '_未提取到可分类的依赖。_\n'
    fi
    printf '\n'

    printf '## 3. 风险预判（映射到五层关卡）\n\n'
    if [ -s "$RISK_FILE" ]; then
        printf '| 等级 | 层 | 依据 | 建议动作 |\n|---|---|---|---|\n'
        sort -t'|' -k1,1 "$RISK_FILE" | while IFS='|' read -r lvl layer why act; do
            printf '| **%s** | %s | %s | %s |\n' "$lvl" "$layer" "$why" "$act"
        done
    else
        printf '_未发现已知风险特征——但这不等于一定能跑，仍需实际验证。_\n'
    fi
    printf '\n'

    printf '## 4. 建议的安装顺序\n\n'
    printf '1. **建独立 prefix**（不要复用已有 prefix）\n'
    printf '   ```bash\n   export WINEPREFIX=~/.local/share/wine/prefixes/<新名>\n   export WINEARCH=%s\n   wineboot -u   # 仅标准 Wine；定制 Wine 禁止\n   ```\n' \
        "$([ "$ARCH" = "32 位 (PE32)" ] && echo win32 || echo win64)"
    printf '2. **预装运行库**（按上面风险表）\n'
    printf '3. **装完立刻补转发器与大小写**（若风险表提示）\n'
    printf '   ```bash\n   scripts/install-ucrt-fwd.sh --prefix "$WINEPREFIX"\n   scripts/fix-dll-case.sh --prefix "$WINEPREFIX" --apply\n   ```\n'
    printf '4. **首启动加日志**\n'
    printf '   ```bash\n   WINEDEBUG=+loaddll wine <主程序>.exe > /tmp/first-run.log 2>&1\n   grep -c import_dll /tmp/first-run.log   # 期望 0\n   ```\n'
    printf '5. **按 SKILL.md 阶段 5 验收清单逐项打勾**\n\n'

    if [ -n "$NOTES" ]; then
        printf '## 5. 分析备注\n\n'
        printf '%b\n\n' "$NOTES"
    fi

    printf '%s\n\n' '---'
    printf '## 附：原始导入表（去重，前 80 个）\n\n```\n'
    head -80 "$IMPORTS_FILE" 2>/dev/null
    printf '```\n'
} > "$OUT"
write_rc=$?
# ★ P2 修复：报告写入失败必须报错退出，不能吞掉错误还打印"报告: ..."假成功
if [ "$write_rc" -ne 0 ] || [ ! -s "$OUT" ]; then
    printf '  ❌ 报告写入失败或为空: %s（退出码 %s）\n' "$OUT" "$write_rc" >&2
    cleanup
    exit 1
fi

printf '\n  报告: %s\n' "$OUT"
printf '  风险项: %s 条\n' "$(wc -l < "$RISK_FILE" 2>/dev/null || echo 0)"

# ---------------------------------------------------------------- 7. facts / plan
# facts.json：把这次静态分析的结果固化成机器可读格式，plan-engine.py 靠它做规则匹配。
ARCH_NORM="unknown"
case "$ARCH" in
    *"32 位"*) ARCH_NORM="x86" ;;
    *"64 位"*) ARCH_NORM="x64" ;;
esac
MAIN_PE_REL="${MAIN_PE#$EXTRACT/}"

write_facts() {
    local out="$1"
    python3 - "$out" "$FILE_ABS" "$BASE" "$TYPE" "$TYPE_DESC" "$SIZE" "$SHA" "$ARCH_NORM" \
        "$MAIN_PE_REL" "$SELF_PE" "$EXTRACTED" "$N_FILES" "$N_PE" "$ANALYZED" "$IS_DOTNET" \
        "$IMPORTS_FILE" "$CLASSIFIED" "$NOTES" "$APP" \
        "$ODIS" "$ODIS_PRODUCT" "$ODIS_BUILD" "$ODIS_CER" "$ODIS_DDA" <<'PY' || return 1
import json, os, sys
(out, path, base, typ, type_desc, size, sha, arch, main_pe, self_pe, extracted,
 n_files, n_pe, analyzed, dotnet, imports_file, classified_file, notes, app,
 odis, odis_product, odis_build, odis_cer, odis_dda) = sys.argv[1:25]

def read_lines(p):
    if not p or not os.path.isfile(p):
        return []
    with open(p, encoding="utf-8", errors="replace") as fh:
        return [ln.strip() for ln in fh if ln.strip()]

classified = {}
for line in read_lines(classified_file):
    if "|" in line:
        cat, hits = line.split("|", 1)
        classified[cat] = hits.split()

notes_list = [n.strip("- ").strip() for n in (notes or "").split("\\n") if n.strip()]

data = {
    "schema": 1,
    "app": app,
    "installer": {
        "path": path, "base": base, "type": typ,
        "type_desc": type_desc, "size": size, "sha256_16": sha,
    },
    "arch": arch,
    "main_pe": main_pe,
    "self_pe": self_pe == "1",
    "extracted": extracted == "1",
    "files": int(n_files or 0),
    "pe_files": int(n_pe or 0),
    "imports_analyzed": int(analyzed or 0),
    "dotnet": dotnet == "1",
    "odis": {
        "detected": odis == "1",
        "product": odis_product,
        "build": odis_build,
        "cer_dependency": odis_cer == "1",
        "dda_downloader": odis_dda == "1",
    },
    "imports": read_lines(imports_file)[:2000],
    "classified": classified,
    "notes": notes_list,
}
tmp = out + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, out)
PY
}

FACTS_OUT="$FACTS"
[ -n "$PLAN" ] && [ -z "$FACTS_OUT" ] && FACTS_OUT="$TMP/facts.json"

if [ -n "$FACTS_OUT" ]; then
    command -v python3 >/dev/null 2>&1 || { wpa_err "--facts/--plan 需要 python3"; cleanup; exit 2; }
    if write_facts "$FACTS_OUT"; then
        printf '  事实: %s\n' "$FACTS_OUT"
    else
        wpa_err "facts 写入失败: $FACTS_OUT"
        cleanup
        exit 1
    fi
fi

if [ -n "$PLAN" ]; then
    CUSTOM=0
    if [ "$CUSTOM_WINE" = "1" ]; then
        CUSTOM=1
    elif [ "$CUSTOM_WINE" != "0" ] && [ -n "$PREFIX" ] && wpa_is_neutron_prefix "$PREFIX"; then
        CUSTOM=1
    fi
    NEUTRON=0
    [ -n "$PREFIX" ] && wpa_is_neutron_prefix "$PREFIX" && NEUTRON=1
    if python3 "$WPA_ROOT/scripts/lib/plan-engine.py" \
            --facts "$FACTS_OUT" --out "$PLAN" \
            --app "$APP" --slug "${SLUG:-$(wpa_slug "$APP")}" \
            --installer "$FILE_ABS" --prefix "$PREFIX" \
            --custom-wine "$CUSTOM" --neutron-prefix "$NEUTRON"; then
        printf '  计划: %s\n' "$PLAN"
    else
        wpa_err "plan 生成失败"
        cleanup
        exit 1
    fi
fi

printf '\n════════════════════════════════════════════\n'

if [ -n "$PLAN" ]; then
    wpa_next \
        "scripts/apply-plan.sh --plan \"$PLAN\" --prefix \"${PREFIX:-<prefix>}\" --dry-run" \
        "references/preflight.md、references/patching.md" \
        "apply 退出码 3=计划含 blocker → 停手" \
        "不看 dry-run 直接 --apply"
else
    wpa_next \
        "scripts/plan.sh --run-dir <run-dir> --app \"${APP:-<软件名>}\" --installer \"$FILE_ABS\" --prefix \"${PREFIX:-<prefix>}\"（把预检、案例、资料合成 plan.json）" \
        "references/preflight.md（报告解读）" \
        "预检只做静态分析：报告里没有风险 ≠ 一定能跑，仍要过闸门与验收" \
        "把预检当成安装许可 / 跳过闸门直接开装"
fi

cleanup
exit 0
