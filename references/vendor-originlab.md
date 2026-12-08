# 厂商专项参考：OriginLab Origin 2025b —— 完整适配案例

> **本文档定位**：OriginLab Origin 2025b 的**厂商专属**参考与本项目完整实战记录，同时是适配其它 Windows 专业软件的模板。
> 跨软件通用的安装与适配方法见本 skill 的 `methodology.md`；故障诊断流程见本 skill 的 `diagnostics.md`。

> **本文件是本 skill 的主案例，也是适配其它 Windows 专业软件的模板。**
> 适用范围：OriginLab Origin 2025b（64-bit，Windows 版）在 Linux + Neutron Wine 上的完整适配。
> 来源标记约定：【官方】厂商/权威站点；【AppDB】WineHQ AppDB 与 Bugzilla；【社区】论坛/第三方；【本项目实测】本项目实战经验（**本文件 §5 为完整章节**）。

---

## 目录

- [1. 官方立场](#1-官方立场)
  - [1.1 是否有 Linux 原生版](#11-是否有-linux-原生版)
  - [1.2 产品路线](#12-产品路线)
  - [1.3 Wine 支持承诺](#13-wine-支持承诺)
  - [1.4 本项目的定位](#14-本项目的定位)
- [2. AppDB 评级现状](#2-appdb-评级现状)
  - [2.1 说明](#21-说明)
  - [2.2 本项目的实际结论（替代评级）](#22-本项目的实际结论替代评级)
  - [2.3 与 AppDB 相关 bug 的对应关系](#23-与-appdb-相关-bug-的对应关系)
- [3. 已知 workaround（通用项）](#3-已知-workaround通用项)
  - [3.1 基础 prefix 搭建](#31-基础-prefix-搭建)
  - [3.2 .NET 与浏览器控件](#32-net-与浏览器控件)
  - [3.3 VC++ 运行库](#33-vc-运行库)
  - [3.4 虚拟桌面](#34-虚拟桌面)
  - [3.5 内嵌浏览器 / 登录](#35-内嵌浏览器--登录)
- [4. 典型 bug 与绕过](#4-典型-bug-与绕过)
  - [4.1 Bug 39437 / Bug 40905 — VC++ / UCRT 运行库](#41-bug-39437--bug-40905--vc--ucrt-运行库)
  - [4.2 Bug 13891 — 外部链接 / 浏览器拉起](#42-bug-13891--外部链接--浏览器拉起)
  - [4.3 内嵌 IE 控件版本探测（无独立 bug 号）](#43-内嵌-ie-控件版本探测无独立-bug-号)
- [5. 本项目实测补充（完整章节）](#5-本项目实测补充完整章节)
  - [5.1 OOM 根因链（核心发现）](#51-oom-根因链核心发现)
  - [5.2 修复三件套](#52-修复三件套)
  - [5.3 关键坑（务必避免）](#53-关键坑务必避免)
  - [5.4 图形栈](#54-图形栈)
  - [5.5 Wayland 与图标](#55-wayland-与图标)
  - [5.6 稳定性包装](#56-稳定性包装)
  - [5.7 启动器调试模式](#57-启动器调试模式)
  - [5.8 诊断工具链](#58-诊断工具链)
  - [5.9 窗口三按钮画不出来（跨软件通用）](#59-窗口三按钮画不出来跨软件通用)
  - [5.10 虚拟桌面尺寸不要铺满屏幕（跨软件通用）](#510-虚拟桌面尺寸不要铺满屏幕跨软件通用)
  - [5.11 登录页 / 内嵌网页白框（跨软件通用）](#511-登录页--内嵌网页白框跨软件通用)
  - [5.12 用 winelib 写小工具关弹窗 / 摆窗口](#512-用-winelib-写小工具关弹窗--摆窗口)
  - [5.13 完整路径速查表](#513-完整路径速查表)
  - [5.14 作为其它软件适配模板的提炼](#514-作为其它软件适配模板的提炼)
- [6. 回滚与卸载](#6-回滚与卸载)
  - [6.1 改动前必做：备份 prefix 关键文件](#61-改动前必做备份-prefix-关键文件)
  - [6.2 回滚 DLL override](#62-回滚-dll-override)
  - [6.3 回滚 UCRT 转发器](#63-回滚-ucrt-转发器)
  - [6.4 回滚大小写硬链接](#64-回滚大小写硬链接)
  - [6.5 彻底重置（★ 破坏性操作）](#65-彻底重置-破坏性操作)
  - [6.6 卸载软件](#66-卸载软件)
- [7. 资料来源](#7-资料来源)

---

## 1. 官方立场

### 1.1 是否有 Linux 原生版

**没有。** OriginLab Origin 是 **Windows 专属**应用，官方不提供 Linux 原生安装包，也没有 macOS 版本。Origin 的官方系统要求只列 Windows。

> 本项目未逐条核对 OriginLab 官网当前页面措辞，落地前建议按【官方】https://www.originlab.com/ 的 System Requirements 复核一次。

### 1.2 产品路线

- 当前主线为 **Origin 2025 / 2025b** 系列（64-bit）。
- 授权体系：**FlexNet / OriginLab 许可服务器 + 序列号激活**，部分场景用 dongle。
- 无跨平台重写计划。

### 1.3 Wine 支持承诺

OriginLab **没有任何针对 Wine 的兼容承诺**。Origin 依赖大量 Windows 专属技术栈（.NET、VC++ 140、MSHTML 内嵌浏览器、OpenGL 3D 视图），在 Wine 上运行属于"自行探索"范畴。

### 1.4 本项目的定位

本项目（https://github.com/TPoemr/origin-for-linux ）的目标是**在 Linux 上把 Origin 2025b 跑到可日常使用**。由于官方完全不支持，本项目自行完成了从 OOM 根因定位到图形栈、Wayland、稳定性包装的全套工作。**本文件即该过程的完整记录。**

---

## 2. AppDB 评级现状

### 2.1 说明

**本项目未核实 OriginLab Origin 在 WineHQ AppDB 上的逐版本评级**，因此**不编造评级表**。落地前请自行查询：

- 【AppDB】WineHQ AppDB 搜索入口：https://appdb.winehq.org/
- 【AppDB】WineHQ Bugzilla（Origin 相关 bug 检索）：https://bugs.winehq.org/

> **本项目实测表明**：AppDB 评级对 Origin 2025b 的参考价值有限。该版本的真实拦路虎不是"某个功能不能用"，而是**运行库级联失败导致的 OOM**（见 §5.1），这类问题在 AppDB 上通常只会被记成一句"crashes on startup / won't run"，没有可操作信息。

### 2.2 本项目的实际结论（替代评级）

【本项目实测】在修复完成后：

| 指标 | 修复前 | 修复后 |
|---|---|---|
| `import_dll` 错误数 | **13175** | **0** |
| 成功加载模块数 | **40** | **116** |
| 内存峰值 RSS | **10.4 GiB** | **533 MiB** |

即：**从"完全跑不起来"到"稳定可用"**，中间只隔一套 VC++ / UCRT 修复（见 §5.2）。

### 2.3 与 AppDB 相关 bug 的对应关系

| Bug | 主题 | 与本案例的关系 |
|---|---|---|
| 【AppDB】Bug 39437 | VC++ 运行库 / api-ms-win-crt 支持 | §5.2 修复方案的依据之一 |
| 【AppDB】Bug 40905 | api-ms-win-crt-* / UCRT 转发 | §5.2 修复方案的依据之二 |
| 【AppDB】Bug 13891 | `start.exe http://` URL 不工作 | 与内嵌浏览器登录同类问题 |

- Bug 39437：https://bugs.winehq.org/show_bug.cgi?id=39437
- Bug 40905：https://bugs.winehq.org/show_bug.cgi?id=40905
- Bug 13891：https://bugs.winehq.org/show_bug.cgi?id=13891

> **winetricks 的 `vcrun2015` verb 就是同一实现**——本项目的"修复三件套"与 winetricks 走的是同一条路，只是本项目把它做成了可重复、可校验的脚本。

---

## 3. 已知 workaround（通用项）

### 3.1 基础 prefix 搭建

```bash
export WINEPREFIX="$HOME/.local/share/neutron/prefixes/origin2025b"
wineboot -i
```

### 3.2 .NET 与浏览器控件

Origin 依赖 .NET 与 MSHTML 内嵌浏览器：

```bash
# mscoree 必须用原生（Neutron 把微软真品 .NET 4.8 装进了 prefix）
# mshtml 用 builtin（Gecko）
export WINEDLLOVERRIDES="mscoree=n,mshtml=b"
```

> **注意**：`mscoree` **必须**设 `n`。因为 .NET 4.8 是 Neutron 装进 prefix 的**微软真品**，如果让 Wine 的 builtin mscoree 接管，真品 .NET 反而跑不起来。

### 3.3 VC++ 运行库

见 §5.2 的"修复三件套"。**不要**只跑 `winetricks vcrun2019` 就以为完事——本案例中需要的是完整的 47 个 DLL + 大小写修复 + 环境变量收敛，缺一重现故障。

### 3.4 虚拟桌面

```bash
wine explorer /desktop=Origin,1792x1120 "C:\Program Files\OriginLab\Origin2025b\Origin.exe"
```

尺寸选择理由见 §5.10。

### 3.5 内嵌浏览器 / 登录

【AppDB】Bug 13891 类问题：Wine 内 `start.exe http://` 不工作。

**通用策略：把任何登录 / 外部链接交给系统浏览器。**

```bash
xdg-open "https://..."
```

---

## 4. 典型 bug 与绕过

### 4.1 Bug 39437 / Bug 40905 — VC++ / UCRT 运行库

- 【AppDB】https://bugs.winehq.org/show_bug.cgi?id=39437
- 【AppDB】https://bugs.winehq.org/show_bug.cgi?id=40905

**症状**：`vcruntime140.dll` / `msvcp140.dll` 加载失败，`import_dll` 错误成片出现。

**根因**：Wine 的 `ntdll` 不含 `api-ms-win-crt-*` / `api-ms-win-core-*` 的 API set 映射。

**绕过**：见 §5.2 修复三件套。

### 4.2 Bug 13891 — 外部链接 / 浏览器拉起

- 【AppDB】https://bugs.winehq.org/show_bug.cgi?id=13891

**绕过**：`xdg-open` 交给系统浏览器。

### 4.3 内嵌 IE 控件版本探测（无独立 bug 号）

**症状**：起始页 / 登录弹窗白框，或跳"需要 Internet Explorer 11"兜底页。

**根因**：Wine Gecko 上报 **MSIE 7.0**，页面看到就跳兜底页。这是 **Wine MSHTML / Gecko 对 IE 版本探测的通病**（Adobe CC 的 IE9 伪装补丁、Autodesk 登录白框根因相同）。

**绕过**：命令行直接带数据文件启动，不创建起始页；或把 URL 交给系统浏览器。

---

## 5. 本项目实测补充（完整章节）

> **本章全部为【本项目实测】**，是本项目在 Linux + Neutron Wine 上适配 Origin 2025b 的完整实战记录。
> 项目仓库：https://github.com/TPoemr/origin-for-linux

### 5.1 OOM 根因链（核心发现）

这是本案例最重要的一条：**Origin 启动后内存以约 850 MiB/秒 的速度暴涨，直到被 OOM killer 杀掉**。根因是一条完整的级联失败链。

#### 5.1.1 链条逐级展开

**第 1 环：Wine ntdll 缺少 API set 映射**

```bash
strings ntdll.dll | grep api-ms-win-crt
# 输出：0 次匹配
```

Wine 的 `ntdll` **不含** `api-ms-win-crt-*` / `api-ms-win-core-*` 的 API set 映射。

**第 2 环：Neutron 的 ucrtbase 是精简版**

- Neutron 把 `ucrtbase` 换成了 **122 KB 精简版**，该精简版**只需要 `KERNEL32.dll`**。
- **微软原版 `ucrtbase.dll` 是 986 KB，需要 25 个 `api-ms-win-core-*`**。

也就是说：Neutron 的精简 ucrtbase 自己能跑，但它**不提供**原版 UCRT 期望的那套 API set 转发能力。

**第 3 环：微软真品 msvcp140.dll 依赖不全**

- 微软真品 **`msvcp140.dll`** 需要 **`VCRUNTIME140.dll` + 12 个 `api-ms-win-crt-*`**。
- **`vcruntime140.dll`** 本身需要 **5 个 `api-ms-win-crt-*`**。

**第 4 环：转发器缺失 → 级联失败**

```
api-ms-win-crt-* 转发器缺失
        ↓
vcruntime140 加载失败
        ↓
MSVCP140 加载失败
        ↓
OStrings / ocUtils / Outl / opencv_* / mfc140u 全部级联失败
        ↓
Origin 反复重试加载
        ↓
堆以约 850 MiB/秒 增长
        ↓
被 OOM killer 杀掉
```

关键点：**这不是"崩溃"，而是"疯狂重试"**。Origin 加载失败后不断重试，每次重试都在堆上留下内存，所以表现为"内存线性暴涨直到被杀"，而不是"立刻段错误退出"。

#### 5.1.2 修复前后指标对比

| 指标 | 修复前 | 修复后 |
|---|---|---|
| `import_dll` 错误数 | **13175** | **0** |
| 成功加载模块数 | **40** | **116** |
| 内存峰值 RSS | **10.4 GiB** | **533 MiB** |

#### 5.1.3 如何自行确认这条链

```bash
# 1) 确认 Wine ntdll 无 api-ms-win-crt
strings "$(dirname "$(readlink -f "$(which wine)")")/../lib/wine/x86_64-windows/ntdll.dll" \
  | grep -c api-ms-win-crt
# 期望：0

# 2) 看 import_dll 错误数量
WINEDEBUG=+loaddll wine Origin.exe 2>&1 | grep -c import_dll

# 3) 看内存增长曲线
WINEDEBUG=-all /usr/bin/time -v wine Origin.exe 2>&1 | grep -i "maximum resident"
```

---

### 5.2 修复三件套

**三个独立检查点，缺一重现故障。** 必须全部完成。

#### 5.2.1 第一件：提取并安装 47 个 DLL

从**微软官方 `vc_redist.x86.exe` / `vc_redist.x64.exe`** 的 **`a10` cab** 中提取 **47 个 DLL**：

- **15 个** `api-ms-win-crt-*`
- **25 个** `api-ms-win-core-*`
- **7 个** VC++ DLL

装进 `system32`（x64）与 `syswow64`（x86）。

**关键步骤：cab 内的下划线名必须还原成连字符名**

cab 里的文件名是：

```
api_ms_win_crt_X_l1_1_0.dll
```

必须改回：

```
api-ms-win-crt-X-l1-1-0.dll
```

（Windows 的 API set 命名用连字符，但 cab 打包时把 `-` 换成了 `_`。）

可执行流程：

```bash
# 1) 拿微软官方 redist
#    https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist
mkdir -p /tmp/vcfix && cd /tmp/vcfix
# 假设已下载 vc_redist.x64.exe 与 vc_redist.x86.exe

# 2) 用 7z 剥出 cab
7z x vc_redist.x64.exe -o x64_raw
7z x vc_redist.x86.exe -o x86_raw

# 3) 在展开结果里找 a10 cab
find . -name 'a10*' -o -name '*.cab'

# 4) 解 cab
7z x x64_raw/a10 -o x64_dll
7z x x86_raw/a10 -o x86_dll

# 5) 下划线名 → 连字符名
cd x64_dll
for f in api_ms_win_crt_*_l1_1_0.dll; do
  new="${f//_/-}"
  # api-ms-win-crt-X-l1-1-0.dll 形式
  new="$(echo "$f" | sed -E 's/^api_ms_win_crt_(.+)_l1_1_0\.dll$/api-ms-win-crt-\1-l1-1-0.dll/')"
  [ "$f" != "$new" ] && mv -v "$f" "$new"
done
```

**6) 拷贝进 prefix**

```bash
PFX="$HOME/.local/share/neutron/prefixes/origin2025b"
cp x64_dll/*.dll "$PFX/drive_c/windows/system32/"
cp x86_dll/*.dll "$PFX/drive_c/windows/syswow64/"
```

**7) 在 `user.reg` 设 `native,builtin`**（**注册表语法**）

```bash
wine reg add 'HKCU\Software\Wine\DllOverrides' /v vcruntime140 /d 'native,builtin' /f
wine reg add 'HKCU\Software\Wine\DllOverrides' /v msvcp140    /d 'native,builtin' /f
wine reg add 'HKCU\Software\Wine\DllOverrides' /v ucrtbase    /d 'native,builtin' /f
wine reg add 'HKCU\Software\Wine\DllOverrides' /v mfc140u     /d 'native,builtin' /f
# api-ms-win-* 系列按需逐个加 native,builtin
```

也可以直接编辑 `prefix/user.reg`（路径见 §5.13）。

#### 5.2.2 第二件：大小写硬链接（`fix-vcxx-case.sh`）

用**硬链接**补 **14 个大写 DLL 名**：

```bash
#!/usr/bin/env bash
# fix-vcxx-case.sh —— ext4 大小写敏感导致 DLL 找不到的修复
# ★ 用 set -uo pipefail，不要加 -e：
#   set -e 下 pgrep / grep 等"探测类"命令在无匹配时返回 1，会让脚本静默退出，
#   表现为"应用打不开且无任何日志"，极难定位。给探测类命令加 `|| true` 保护，
#   或用 if 显式判断（`[ -f x ] && [ ! -e y ]` 在条件不成立时整条返回 1，是 set -e 下的自杀模式）。
set -uo pipefail

PFX="${WINEPREFIX:-$HOME/.local/share/neutron/prefixes/origin2025b}"

for dir in "$PFX/drive_c/windows/system32" "$PFX/drive_c/windows/syswow64"; do
  # ★ cd 失败不能继续（目录不存在时后面全错），用 if 显式处理
  if ! cd "$dir"; then
    echo "跳过不存在的目录: $dir" >&2
    continue
  fi
  for lower in vcruntime140 msvcp140 msvcp140_1 msvcp140_2 vcruntime140_1 \
               vcruntime140_threads concrt140 mfc140u mfc140 mfc140chs \
               ucrtbase msvcr100 msvcp100 mfc100u; do
    up="$(echo "$lower" | tr '[:lower:]' '[:upper:]').dll"
    src="$lower.dll"
    # ★ 用 if 而不是 `[ -f ] && [ ! -e ]`：
    #   后者在条件不成立时整条语句返回 1，是 set -e 下的自杀模式
    if [ -f "$src" ] && [ ! -e "$up" ]; then
      ln -v "$src" "$up"
    fi
  done
done
```

> **为什么用硬链接而不是复制**：不占额外空间，且**内容永远一致**——不会出现"小写版更新了、大写版还是旧的"这种诡异状态。

#### 5.2.3 第三件：环境变量收敛

**环境变量只留这一条**：

```bash
export WINEDLLOVERRIDES="mscoree=n,mshtml=b"
```

- `mscoree=n`：**必须 n**。.NET 4.8 是 Neutron 装进 prefix 的**微软真品**，builtin mscoree 接管会让真品 .NET 跑不起来。
- `mshtml=b`：内嵌浏览器用 Gecko。

#### 5.2.4 依据

- 【AppDB】Wine Bug 39437：https://bugs.winehq.org/show_bug.cgi?id=39437
- 【AppDB】Wine Bug 40905：https://bugs.winehq.org/show_bug.cgi?id=40905
- **winetricks 的 `vcrun2015` verb 就是同一实现**——本项目把它做成了可重复、可校验的脚本。

---

### 5.3 关键坑（务必避免）

#### 5.3.1 不要在环境变量里写 `native,builtin`

**`native,builtin` 是注册表语法，不是环境变量语法。**

```bash
# ✗ 错误：环境变量里这样写无效
export WINEDLLOVERRIDES="vcruntime140=native,builtin"

# ✓ 正确：环境变量只接受 n / b / n,b 缩写
export WINEDLLOVERRIDES="mscoree=n,mshtml=b"

# ✓ 正确：native,builtin 写进注册表
wine reg add 'HKCU\Software\Wine\DllOverrides' /v vcruntime140 /d 'native,builtin' /f
```

#### 5.3.2 env 里带 `vcruntime140=n` 会让 Origin 死得更早

【本项目实测】在环境变量里写 `vcruntime140=n`：

- 模块数掉到 **34**（比不修的 40 还少）
- Origin 死得**更早**

原因：强制 native 之后，Wine 不再提供 builtin 兜底，一旦那 5 个 `api-ms-win-crt-*` 转发器有一个不到位，直接硬失败，连"重试"的机会都没有。

#### 5.3.3 不要跑 `wineboot -u`

```bash
# ✗ 绝对不要
wineboot -u
```

**`wineboot -u` 会 revert 掉 Neutron 的 patched natives：`dwrite` / `dcomp` / `dxcore`。**

这意味着修好之后再跑一次 `wineboot -u`，图形栈直接退回原状，之前的工作白费。

> 延伸：**任何"更新 prefix"的操作都要先确认 Neutron 补丁还在。**

---

### 5.4 图形栈

#### 5.4.1 不要设 `MESA_LOADER_DRIVER_OVERRIDE`

【本项目实测】试过用 `MESA_LOADER_DRIVER_OVERRIDE` 强制指定驱动，全部失败：

| 尝试的驱动 | 失败原因 |
|---|---|
| `radeon` | **太老，已从 mesa 26 移除** |
| `iris` | 是**现代 gallium 驱动，不支持 AMD Cezanne/Vega**；PCI ID `0x1638` 报 `Driver does not support` |

**正确做法：让 mesa 自己选 `radeonsi`。**

```bash
# ✗ 不要设
# export MESA_LOADER_DRIVER_OVERRIDE=radeon
# export MESA_LOADER_DRIVER_OVERRIDE=iris

# ✓ 什么都不设，让 mesa 自动选 radeonsi
unset MESA_LOADER_DRIVER_OVERRIDE

# 验证实际选中的驱动
glxinfo -B
# 或
glxinfo | grep -i "OpenGL renderer"
```

#### 5.4.2 Origin 的 3D 走自带 ANGLE，不经过 DXVK

Origin 的 3D 视图走**自带 ANGLE**（OpenGL ES → Vulkan），**不经过 DXVK**。

所以：

- **不要**为了 3D 去装 dxvk——它不在这条链路上。
- 排查 3D 问题要往 **Vulkan / ANGLE** 方向看，不是 DXVK。

```bash
# 确认 Vulkan 正常
vulkaninfo --summary
```

#### 5.4.3 明确不要软件渲染

【本项目实测】**llvmpipe 跑 3D 慢到不可用。** 遇到 3D 性能问题不要退到软件渲染，要去查 GPU 驱动是否正常。

```bash
# 确认不是 llvmpipe
glxinfo | grep -i "OpenGL renderer"
# 期望：AMD / NVIDIA / Intel 的真驱动名，不是 "llvmpipe"
```

---

### 5.5 Wayland 与图标

#### 5.5.1 Wayland 会话下清掉 DISPLAY

```bash
if [ -n "${WAYLAND_DISPLAY:-}" ]; then
  unset DISPLAY          # 只留 WAYLAND_DISPLAY
fi
```

同时留 `DISPLAY` 和 `WAYLAND_DISPLAY` 会让 Wine 走错后端。

#### 5.5.2 `NEUTRON_WAYLAND_APP_ID` 三者必须一致

**`NEUTRON_WAYLAND_APP_ID` 必须与 `.desktop` 文件的 `Icon=` 和 `StartupWMClass=` 三者一致（等于 desktop 文件名）。**

不一致的症状：窗口图标不显示、任务栏图标与窗口无法关联、启动器里出现重复条目。

```ini
# ~/.local/share/applications/origin.desktop
[Desktop Entry]
Type=Application
Name=Origin 2025b
Exec=/home/user/.local/bin/origin-launch
Icon=origin                      # ← 与文件名、APP_ID 一致
StartupWMClass=origin            # ← 与文件名、APP_ID 一致
Terminal=false
Categories=Science;DataVisualization;
```

```bash
# 文件名必须等于 APP_ID
export NEUTRON_WAYLAND_APP_ID=origin
# desktop 文件名：origin.desktop
```

#### 5.5.3 改完必须刷新缓存

```bash
gtk-update-icon-cache -f ~/.local/share/icons/hicolor
update-desktop-database ~/.local/share/applications
```

**漏掉这一步，图标改动不会生效**——这是最常见的"我改了为什么没变化"原因。

---

### 5.6 稳定性包装

#### 5.6.1 `wine-nobus` 包装

**根因**：`mountmgr` 与宿主 `udisks2` 的 **D-Bus 锁反转死锁**。

`wine-nobus` 包装器的作用是让 Wine 不去碰宿主的 udisks2 D-Bus，从而避开死锁。

```bash
# 使用方式：在启动命令外包一层
wine-nobus wine "C:\Program Files\OriginLab\Origin2025b\Origin.exe"
```

#### 5.6.2 systemd scope 内存上限

```bash
systemd-run --user --scope \
  -p MemoryMax=5G \
  -p MemorySwapMax=0 \
  wine-nobus wine explorer /desktop=Origin,1792x1120 \
  "C:\Program Files\OriginLab\Origin2025b\Origin.exe"
```

- `MemoryMax=5G`：内存上限
- `MemorySwapMax=0`：**禁止 swap**，避免 OOM 之前先疯狂换页把整机拖死

#### 5.6.3 判定 systemd 是否可用（关键陷阱）

**必须用探测命令，不能用应用退出码判断。**

```bash
# ✓ 正确：用探测命令
if systemd-run --user --scope --quiet true; then
  MEM_LIMIT_ARGS=(-p MemoryMax=5G -p MemorySwapMax=0)
else
  MEM_LIMIT_ARGS=()
fi
```

```bash
# ✗ 错误：用应用退出码判断
wine Origin.exe
if [ $? -ne 0 ]; then
  echo "systemd 不可用，去掉内存限制重跑"   # ← 大坑
fi
```

**为什么错**：**OOM 被杀的退出码也是非 0**。用退出码判断会把"被 OOM 杀"误判成"systemd 不可用"，于是**去掉内存保护重跑**——结果就是又跑一遍 850 MiB/秒 的内存暴涨，把整机拖垮。

---

### 5.7 启动器调试模式

启动器脚本应支持以下环境变量开关：

| 变量 | 作用 |
|---|---|
| `--check` | **环境自检**（命令行参数） |
| `ORIGIN_NO_VDESK=1` | **回退直接启动**，不使用虚拟桌面 |
| `ORIGIN_DESKTOP=1792x1120` | **改虚拟桌面尺寸** |
| `ORIGIN_NO_MEM_LIMIT=1` | **关闭内存上限** |

用法示例：

```bash
# 环境自检
origin-launch --check

# 不用虚拟桌面（排查窗口问题时用）
ORIGIN_NO_VDESK=1 origin-launch

# 换虚拟桌面尺寸
ORIGIN_DESKTOP=1600x1000 origin-launch

# 关内存上限（确认问题是否与内存限制相关）
ORIGIN_NO_MEM_LIMIT=1 origin-launch
```

> **排查顺序建议**：先 `--check` 确认环境；再 `ORIGIN_NO_MEM_LIMIT=1` 排除内存限制干扰；窗口异常再试 `ORIGIN_NO_VDESK=1` / 改 `ORIGIN_DESKTOP`。

---

### 5.8 诊断工具链

本项目沉淀的诊断能力已抽象为 `scripts/` 下的通用脚本（早期 Origin 专属版本 `origin-*.sh` 未随 skill 分发，以下为 equivalents）：

| 通用脚本 | 用途 | 对应早期脚本 |
|---|---|---|
| `diag-dll-load.sh` | 模块数 / `import_dll` 错误 / 重复加载 / RSS | `origin-verify.sh`、`origin-dll-trace.sh` |
| `diag-window-click.sh` | 抓点击事件，判 f120/f012 | `origin-diag-restore.sh` |
| `diag-thread-stack.sh` | `/proc` 线程快照 | `origin-diag-stack.sh` |
| （无脚本，见 §10 locale） | locale 修复（需关闭 Origin 时跑） | `origin-lang.sh --fix` |

#### 5.8.1 各脚本的用法

```bash
S=$HOME/.local/share/neutron/prefixes/origin2025b   # 你的 prefix 路径

# 1) 核心校验：模块数 / import_dll 错误 / RSS
scripts/diag-dll-load.sh --prefix "$S/drive_c/Program Files/Origin Labs/Origin2025b/Origin.exe"
# 期望：模块数 ≥ 100 / import_dll 错误 0 / RSS 平稳

# 2) 按钮点不到 / 窗口异常：抓点击事件（f120=SC_RESTORE vs f012=SC_MOVE+HTCAPTION）
scripts/diag-window-click.sh --prefix "$S" --exe "Origin.exe" --vdesk Origin,1792x1120

# 3) 卡死 / 死锁：抓线程栈
scripts/diag-thread-stack.sh --process Origin64.exe --twice

# 4) 中文乱码 / locale：见 diagnostics.md §10，关闭 Origin 后重启 wineserver
```

#### 5.8.2 关键判定值

| 指标 | 健康值 | 异常值 |
|---|---|---|
| 模块数 | **116** | 40（未修）/ 34（env 里写了 vcruntime140=n） |
| `import_dll` 错误 | **0** | 13175（未修） |
| RSS 峰值 | **约 533 MiB** | 10.4 GiB（未修，被 OOM 杀） |

---

### 5.9 窗口三按钮画不出来（跨软件通用）

【本项目实测】

**现象**：最小化 / 最大化 / 关闭三个按钮完全画不出来、点不到。

**根因**：程序**自绘标题栏**，但三按钮**依赖 Windows DWM 绘制非客户区**；Wine 没有 DWM 合成器，所以画不出来。

**修复**：虚拟桌面让 Wine 自己扮演窗口管理器、去画真窗框：

```bash
wine explorer /desktop=Origin,1792x1120 "C:\Program Files\OriginLab\Origin2025b\Origin.exe"
```

---

### 5.10 虚拟桌面尺寸不要铺满屏幕（跨软件通用）

【本项目实测】

**现象**：虚拟桌面设为 `1920x1200`，在 **2560x1600** 屏幕上右边缘正好贴边。鼠标落到 Wine 坐标 `x=1919` 时，命中测试把按钮判成**标题栏**，日志出现：

```
WM_SYSCOMMAND f012    ← SC_MOVE + HTCAPTION（只是拖动，错的）
WM_SYSCOMMAND f120    ← SC_RESTORE（我们想要的）
```

结果：**要点很多次才碰上一次**。

**修复**：缩到比屏幕小一圈即可一次命中：

```bash
export ORIGIN_DESKTOP=1792x1120     # 或 1600x1000
wine explorer /desktop=Origin,1792x1120 Origin.exe
```

**通用规则**：虚拟桌面尺寸永远留出余量，**不要等于屏幕分辨率，也不要贴着屏幕边缘**。

用 `diag-window-click.sh`（`WINEDEBUG=+win,+user32`，见 §5.8）可以确认命中的到底是 `f120` 还是 `f012`。

---

### 5.11 登录页 / 内嵌网页白框（跨软件通用）

【本项目实测】

**现象**：起始页 / 登录弹窗是**嵌入式 IE 控件**，显示白框或跳兜底页。

**根因**：Wine Gecko 上报的浏览器版本号是 **MSIE 7.0**。页面一看到就跳"需要 Internet Explorer 11"兜底页。

**绕法一**：命令行直接带数据文件启动，**不创建起始页**。

```bash
wine explorer /desktop=Origin,1792x1120 \
  "C:\Program Files\OriginLab\Origin2025b\Origin.exe" \
  "Z:\home\user\data\test.opju"
```

**绕法二**：把本地许可 / 登录 URL 交给**系统浏览器**：

```bash
xdg-open "http://127.0.0.1:36677/ui/v1/lgs.html?..."
```

**同类问题**：Adobe CC 安装器的 IE9 伪装补丁根因完全相同——这是 **Wine MSHTML / Gecko 对 IE 版本探测的通病**。

---

### 5.12 用 winelib 写小工具关弹窗 / 摆窗口

【本项目实测】模式思路（早期实验文件名 `acad_window_fix.c`，源码未随 skill 分发，需按下述思路自行编写；Origin 同样适用）。

思路：

1. `EnumWindows` 遍历窗口，找到主窗口和 IE 弹窗。
2. 对**弹窗** `PostMessage(hwnd, WM_CLOSE, 0, 0)`。
3. 对**主窗口** `SetWindowPos` 摆到 workarea 的 **90% x 88% 居中**。

```bash
# 编译
winegcc -o origin_window_fix.exe origin_window_fix.c -luser32 -lgdi32

# 产物放约定目录
mkdir -p "$HOME/.local/lib/origin"
cp origin_window_fix.exe "$HOME/.local/lib/origin/"
```

---

### 5.13 完整路径速查表

| 用途 | 路径 |
|---|---|
| **prefix** | `~/.local/share/neutron/prefixes/origin2025b` |
| **程序目录** | `<prefix>/drive_c/Program Files/OriginLab/Origin2025b` |
| **日志目录** | `~/.local/state/neutron-origin/` |
| **注册表（用户）** | `<prefix>/user.reg` |
| **注册表（系统）** | `<prefix>/system.reg` |
| **winelib 产物** | `~/.local/lib/origin/` |
| **desktop 文件** | `~/.local/share/applications/origin.desktop` |
| **图标缓存** | `~/.local/share/icons/hicolor` |
| **项目仓库** | https://github.com/TPoemr/origin-for-linux |

常用命令：

```bash
# 看 prefix 结构
ls ~/.local/share/neutron/prefixes/origin2025b/drive_c

# 查 DLL override（注册表）
grep -A2 'DllOverrides' ~/.local/share/neutron/prefixes/origin2025b/user.reg

# 看日志
ls -lt ~/.local/state/neutron-origin/ | head
```

---

### 5.14 作为其它软件适配模板的提炼

把本案例抽象成可复用的六步：

| 步骤 | 本案例对应 | 通用化 |
|---|---|---|
| 1. 定位真实症状 | 内存暴涨 850 MiB/秒 → OOM | 别停在"崩溃"，追到具体指标 |
| 2. 沿依赖链下钻 | ntdll → ucrtbase → vcruntime140 → msvcp140 → 业务 DLL | 用 `import_dll` / `+loaddll` 逐级定位 |
| 3. 补齐运行库 | 47 个 DLL + 大小写 + env 收敛（**三件套，缺一重现**） | VC++ 140 是所有现代 Windows 软件的共同坑 |
| 4. 图形栈交给 mesa | 不设 `MESA_LOADER_DRIVER_OVERRIDE`，让 mesa 选 radeonsi | 不要乱覆盖驱动选择 |
| 5. 桌面集成 | Wayland 清 DISPLAY + APP_ID 三者一致 + 刷缓存 | 图标 / 任务栏问题多半是这三处 |
| 6. 稳定性兜底 | wine-nobus + systemd scope 内存上限 | **探测命令判定，不要用退出码** |

**最容易复用的三条**：

1. **VC++ 140 修复三件套**（§5.2）——AutoCAD / Adobe / CATIA 都吃这一套。
2. **虚拟桌面 + 尺寸留余量**（§5.9 / §5.10）——自绘标题栏的软件通杀。
3. **ext4 大小写硬链接**（§5.2.2）——从 Windows 搬目录必查。

---

## 6. 回滚与卸载

本节是 §5 修复动作的**逆操作**。适配过程中任何一步做错（装错 DLL、override 设反、图形栈被 revert）都按本节回退。

### 6.1 改动前必做：备份 prefix 关键文件

★ **在做 §5.2 的任何改动之前，先备份。** `user.reg` 是**所有 DLL override、注册表修改的载体**——回滚 override 基本等价于回滚 `user.reg` 的 `[Software\\Wine\\DllOverrides]` 段。

```bash
PFX="$HOME/.local/share/neutron/prefixes/origin2025b"

# ★ user.reg 最关键：所有 DllOverrides / Direct3D / 软件自己的注册表项都在这里
cp "$PFX/user.reg" "$PFX/user.reg.bak-$(date +%Y%m%d-%H%M%S)"

# 建议同时备份 system.reg（系统级键，含 #arch 架构标记）
cp "$PFX/system.reg" "$PFX/system.reg.bak-$(date +%Y%m%d-%H%M%S)"

# 列出已有备份，确认写进去了
ls -lt "$PFX"/*.reg.bak-* | head
```

★ **`system32` / `syswow64` 下的 DLL 是硬链接或拷贝，不是 `user.reg` 的一部分**——备份 `user.reg` 不会备份这些文件，回滚它们要单独处理（见 §6.3 / §6.4）。

★ 顺带记下当前 override，改完能对照：

```bash
WINEPREFIX="$PFX" wine reg query 'HKCU\Software\Wine\DllOverrides' \
  > "$HOME/origin-overrides-$(date +%Y%m%d-%H%M%S).txt"
```

### 6.2 回滚 DLL override

两种方式，按影响范围选：

**方式 A：只回滚单个 DLL（最小影响，推荐）**

```bash
PFX="$HOME/.local/share/neutron/prefixes/origin2025b"

# 删掉该项 = 恢复 Wine 默认加载顺序
WINEPREFIX="$PFX" wine reg delete 'HKCU\Software\Wine\DllOverrides' /v vcruntime140 /f
WINEPREFIX="$PFX" wine reg delete 'HKCU\Software\Wine\DllOverrides' /v msvcp140    /f
WINEPREFIX="$PFX" wine reg delete 'HKCU\Software\Wine\DllOverrides' /v ucrtbase    /f
WINEPREFIX="$PFX" wine reg delete 'HKCU\Software\Wine\DllOverrides' /v mfc140u     /f

# 验证已移除（应不再列出这些值）
WINEPREFIX="$PFX" wine reg query 'HKCU\Software\Wine\DllOverrides'
```

**方式 B：整体恢复默认（急救，会清掉所有自定义 override）**

```bash
# winetricks alldlls=default = 清空 HKCU\Software\Wine\DllOverrides 下全部自定义项
WINEPREFIX="$PFX" winetricks -q alldlls=default
# ★ 注意：alldlls=default 只动注册表，清不掉环境变量 WINEDLLOVERRIDES（如 mscoree=n）。
#   若症状仍在，必须同时清理环境变量：
unset WINEDLLOVERRIDES
# 验证两处都已清空
WINEPREFIX="$PFX" wine reg query 'HKCU\Software\Wine\DllOverrides'
env | grep WINEDLLOVERRIDES || echo '环境变量已清空'
```

★ 方式 B 是**破坏性**的：它会连 Origin 正常运行所必需的 `mscoree=n` 之类一起清掉，之后要按 §5.2.3 重新收敛环境变量。

**方式 C：从备份直接恢复 `user.reg` 的 DllOverrides 段**

```bash
# 从备份里看 DllOverrides 段长什么样
grep -A20 'Software\\\\Wine\\\\DllOverrides' "$PFX/user.reg.bak-20251208-101500"

# 整份恢复（★ 会连带丢掉备份之后写入的所有注册表改动，包括软件许可项）
WINEPREFIX="$PFX" wineserver -k
cp "$PFX/user.reg.bak-20251208-101500" "$PFX/user.reg"
```

### 6.3 回滚 UCRT 转发器

§5.2.1 装进 prefix 的 47 个 DLL 都在 `system32`（x64）与 `syswow64`（x86）里，按**前缀模式**删除：

```bash
PFX="$HOME/.local/share/neutron/prefixes/origin2025b"

# ★ 先 dry-run 看清楚要删什么，确认无误再真删
ls -1 "$PFX/drive_c/windows/system32"/api-ms-win-crt-*  2>/dev/null
ls -1 "$PFX/drive_c/windows/system32"/api-ms-win-core-* 2>/dev/null
ls -1 "$PFX/drive_c/windows/syswow64"/api-ms-win-crt-*  2>/dev/null
ls -1 "$PFX/drive_c/windows/syswow64"/api-ms-win-core-* 2>/dev/null

# 删除（两个目录都要删，x64 与 x86 各一份）
# ★ 不要用通配符直接 rm：Wine 自带的同名 api-ms-win-* 也会被匹配删除。
#   先按 §5.2.1 安装的 47 个文件名建白名单清单，人工核对后再逐个删。
for dir in system32 syswow64; do
  d="$PFX/drive_c/windows/$dir"
  # 白名单来源：§5.2.1 解出的 15 个 crt + 25 个 core + 7 个 VC++ DLL
  for name in $(cat "$HOME/.local/state/wine-ucrt-fwd/installed-api-ms-win.txt" 2>/dev/null); do
    [ -f "$d/$name" ] && rm -v "$d/$name"
  done
done
# 若没有安装清单，退回手动：ls 出来逐个确认，绝不带通配符 rm

# ★ 同时从 DllOverrides 移除对应项，否则 Wine 会去找已删除的 native DLL
for dll in vcruntime140 msvcp140 ucrtbase mfc140u; do
  WINEPREFIX="$PFX" wine reg delete 'HKCU\Software\Wine\DllOverrides' /v "$dll" /f || true
done
# api-ms-win-* 系列如果逐个加过 native,builtin，也一并删掉
WINEPREFIX="$PFX" wine reg query 'HKCU\Software\Wine\DllOverrides' \
  | grep -oE 'api-ms-win-[a-z0-9-]+' | sort -u \
  | while read -r dll; do
      WINEPREFIX="$PFX" wine reg delete 'HKCU\Software\Wine\DllOverrides' /v "$dll" /f || true
    done
```

★ **删完之后 Origin 大概率会重新出现 850 MiB/秒 的 OOM 症状**——这是预期行为，说明回滚确实生效了。

★ 只删 `api-ms-win-*` **不要**误删 `ucrtbase.dll` / `msvcp140.dll` 本身，除非你确定它们是 §5.2.1 装进去的微软真品而非 Wine/Neutron 自带版本。判据：`ls -l` 看硬链接数与来源，或先 `cp` 备份到 prefix 外再删。

### 6.4 回滚大小写硬链接

§5.2.2 用硬链接补的 **14 个大写名**，删除时**只删大写名，小写原文件不受影响**（硬链接共享 inode，删掉一个名字不影响另一个名字）。

14 个大写名清单（对应 §5.2.2 的 `lower` 列表转大写 + `.dll`）：

```
VCRUNTIME140.dll          MSVCP140.dll        MSVCP140_1.dll
MSVCP140_2.dll            VCRUNTIME140_1.dll  VCRUNTIME140_THREADS.dll
CONCRT140.dll             MFC140U.dll         MFC140.dll
MFC140CHS.dll             UCRTBASE.dll        MSVCR100.dll
MSVCP100.dll              MFC100U.dll
```

```bash
PFX="$HOME/.local/share/neutron/prefixes/origin2025b"

for dir in "$PFX/drive_c/windows/system32" "$PFX/drive_c/windows/syswow64"; do
  cd "$dir" || continue
  for up in VCRUNTIME140.dll MSVCP140.dll MSVCP140_1.dll MSVCP140_2.dll \
            VCRUNTIME140_1.dll VCRUNTIME140_THREADS.dll CONCRT140.dll \
            MFC140U.dll MFC140.dll MFC140CHS.dll UCRTBASE.dll \
            MSVCR100.dll MSVCP100.dll MFC100U.dll; do
    if [ -e "$up" ]; then
      rm -v "$up"
    fi
  done
done
```

★ **确认小写原文件还在**（这是硬链接回滚的关键验证）：

```bash
ls -l "$PFX/drive_c/windows/system32"/{vcruntime140,msvcp140,ucrtbase,mfc140u}.dll
# 期望：四个小写文件都存在
```

★ **注意**：如果某个大写名是**独立拷贝**而不是硬链接（早期手动 `cp` 造成的），删除也不影响小写文件——但反过来，如果小写名才是后来补的，删之前先 `ls -i` 对比 inode 确认谁是真身：

```bash
ls -i vcruntime140.dll VCRUNTIME140.dll    # inode 相同 = 硬链接，删任一个都安全
```

### 6.5 彻底重置（★ 破坏性操作）

★ ★ **警告：在 Neutron 这类带 patched natives 的定制 Wine 上，`wineboot -u` 会 revert 掉 patched natives（`dwrite` / `dcomp` / `dxcore`），把已经调好的图形栈退回原状，之前的所有适配工作全部白费。** 症状往往表现为"突然又黑屏/又卡"，很难联想到是 `wineboot -u` 干的（详见 §5.3.3）。

```bash
PFX="$HOME/.local/share/neutron/prefixes/origin2025b"

# ✗ 在 Neutron prefix 上绝对不要跑
# WINEPREFIX="$PFX" wineboot -u
```

**定制 Wine 上的正确做法：重建 prefix（推荐）**

```bash
# 1) ★ 停掉 wineserver，否则备份到的可能是内存里的旧状态
WINEPREFIX="$PFX" wineserver -k
sleep 2

# 2) 备份关键注册表与软件数据（★ 许可信息常在 user.reg / AppData 里，丢了要重新激活）
cp "$PFX/user.reg"   "$HOME/origin-user.reg.$(date +%Y%m%d-%H%M%S).bak"
cp "$PFX/system.reg" "$HOME/origin-system.reg.$(date +%Y%m%d-%H%M%S).bak"
tar czf "$HOME/origin-appdata.$(date +%Y%m%d-%H%M%S).tar.gz" \
  -C "$PFX/drive_c" "users/$(whoami)/AppData/Roaming" 2>/dev/null || true

# 3) 记录当前 override 与已装运行库，重建后照抄
WINEPREFIX="$PFX" wine reg query 'HKCU\Software\Wine\DllOverrides' > "$HOME/origin-overrides.txt" || true
WINEPREFIX="$PFX" wine reg query 'HKCU\Software\Wine\Direct3D'     > "$HOME/origin-d3d.txt"      || true

# 4) ★ 用新目录重建，不要立刻删旧的（万一新 prefix 也失败，还能回退）
export NEW="$HOME/.local/share/neutron/prefixes/origin2025b-new"
export WINEPREFIX="$NEW"
export WINEARCH=win64            # ★ 创建前确认好架构，之后不可改
wineboot -u                      # ★ 全新 prefix 上跑 wineboot -u 是安全的（还没有 patched natives 可 revert）

# 5) 按 §3 / §5.2 重新搭一遍：运行库 → UCRT 三件套 → 大小写硬链接 → env 收敛

# 6) 装回 Origin（用同一个安装包），迁回 AppData 与软件自己的注册表项

# 7) ★ 验证新 prefix 确实好了，再切换；旧 prefix 改名保留作回退
mv "$PFX" "$PFX-old-$(date +%Y%m%d)"
mv "$NEW" "$PFX"
```

**标准 Wine 上的做法**：`wineboot -u` 可以用，但仍建议先备份 `user.reg`（见 §6.1）。

### 6.6 卸载软件

**方式 A：只删程序目录（保留 prefix 与配置）**

```bash
PFX="$HOME/.local/share/neutron/prefixes/origin2025b"

# Origin 装在 drive_c/Program Files/OriginLab/ 下
rm -rf "$PFX/drive_c/Program Files/OriginLab/"

# 顺带清理残留的桌面集成与配置（按需）
rm -f  "$HOME/.local/share/applications/origin.desktop"
rm -rf "$HOME/.local/lib/origin/"
rm -rf "$HOME/.local/state/neutron-origin/"
```

★ 卸载后 prefix 里还留着 Origin 写进 `user.reg` 的注册表项与 `AppData` 数据。要彻底清干净，用方式 B。

**方式 B：直接删整个 prefix 目录（最彻底）**

```bash
PFX="$HOME/.local/share/neutron/prefixes/origin2025b"

# 1) ★ 先停 wineserver，否则进程还在写文件，删不干净
WINEPREFIX="$PFX" wineserver -k
sleep 2

# 2) 确认没有残留进程占用
pgrep -af 'origin|wine' | grep -F "$PFX" || true

# 3) ★ 删之前最后确认路径没写错（★ 删错了不可恢复）
echo "$PFX"
ls "$PFX/drive_c"        # 确认这确实是 prefix 而不是别的东西

# 4) 删除
rm -rf "$PFX"

# 5) 清理残留的 wineserver socket（★ 只删没有 socket 文件的目录）
ls -d /tmp/.wine-*/server-* 2>/dev/null | while read -r d; do
  [ -e "$d/socket" ] || rm -rf "$d"
done
```

★ **prefix 是完全隔离的**：它是一个自包含目录（`drive_c` + `user.reg` + `system.reg` + `dosdevices`），**删掉整个 prefix 目录不会影响宿主系统**——不会动你的 `~/.config`、不会动其它 prefix、不会动系统包。Wine 的所有状态都在 prefix 里，宿主侧只有 Wine 自身的安装（`/usr/lib/wine`、`~/.local/bin` 之类）不受影响。

★ **唯一要注意的是宿主侧为该 prefix 建的配套文件**，这些要手动清：

```bash
rm -f  "$HOME/.local/share/applications/origin.desktop"     # desktop 文件
rm -rf "$HOME/.local/lib/origin/"                            # winelib 产物
rm -rf "$HOME/.local/state/neutron-origin/"                  # 日志目录
rm -f  "$HOME/bin/origin.sh"                                 # 启动脚本
# 图标缓存需要刷新
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
```

---

## 7. 资料来源

| 类别 | 内容 | URL |
|---|---|---|
| 【官方】 | OriginLab 官网（系统要求 / 产品线，落地前建议复核） | https://www.originlab.com/ |
| 【AppDB】 | WineHQ AppDB 检索入口（Origin 评级请自行查询） | https://appdb.winehq.org/ |
| 【AppDB】 | Wine Bug 39437：VC++ 运行库 / api-ms-win-crt 支持 | https://bugs.winehq.org/show_bug.cgi?id=39437 |
| 【AppDB】 | Wine Bug 40905：api-ms-win-crt-* / UCRT 转发 | https://bugs.winehq.org/show_bug.cgi?id=40905 |
| 【AppDB】 | Wine Bug 13891：`start.exe http://` URL 不工作 | https://bugs.winehq.org/show_bug.cgi?id=13891 |
| 【官方】 | Microsoft：最新支持的 VC++ redistributable（vc_redist.x86/x64.exe 来源） | https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist |
| 【社区】 | winetricks `vcrun2015` verb（与本项目修复三件套同一实现） | https://github.com/Winetricks/winetricks |
| 【本项目实测】 | Origin 2025b 完整适配案例：OOM 根因链 / 修复三件套 / 图形栈 / Wayland / 稳定性 / 诊断工具链 | 本文档 §5 |
| 【本项目实测】 | 项目仓库 | https://github.com/TPoemr/origin-for-linux |
