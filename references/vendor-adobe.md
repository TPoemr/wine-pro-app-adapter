# 厂商专项参考：Adobe（Photoshop / Creative Cloud）

> 适用范围：Photoshop 各版本（3.0 – CC 2024/2025）、**Audition / Premiere 等同系产品**及 Creative Cloud 桌面端安装器。
> 来源标记约定：【官方】厂商/权威站点；【AppDB】WineHQ AppDB 与 Bugzilla；【社区】论坛/博客/第三方媒体；【本项目实测】本项目实战经验。

---

## 目录

- [1. 官方立场](#1-官方立场)
  - [1.1 是否有 Linux 原生版](#11-是否有-linux-原生版)
  - [1.2 Web 版 Photoshop 的技术要求（2025-03-27）](#12-web-版-photoshop-的技术要求2025-03-27)
  - [1.3 Web 版 ≠ 桌面版](#13-web-版--桌面版)
  - [1.4 Wine 支持承诺](#14-wine-支持承诺)
- [2. AppDB 评级现状](#2-appdb-评级现状)
  - [2.1 Gold](#21-gold)
  - [2.2 Silver](#22-silver)
  - [2.3 Bronze](#23-bronze)
  - [2.4 Garbage（不可用）](#24-garbage不可用)
  - [2.5 功能完整性报告](#25-功能完整性报告)
  - [2.6 CrossOver 交叉验证](#26-crossover-交叉验证)
- [3. 已知 workaround](#3-已知-workaround)
  - [3.1 老版本（CS6 及以前）](#31-老版本cs6-及以前)
  - [3.2 CC 版：Creative Cloud 安装器](#32-cc-版creative-cloud-安装器)
  - [3.3 登录弹窗交给外部浏览器](#33-登录弹窗交给外部浏览器)
  - [3.4 图形与运行库](#34-图形与运行库)
- [4. 典型 bug 与绕过](#4-典型-bug-与绕过)
  - [4.1 症状总览（Wine 侧未单独立 bug 的常见故障）](#41-症状总览wine-侧未单独立-bug-的常见故障)
  - [4.2 开发者 PhialsBasement 的 Wine 补丁（关键突破）](#42-开发者-phialsbasement-的-wine-补丁关键突破)
  - [4.3 登录页 IE 探测失败的通病](#43-登录页-ie-探测失败的通病)
- [5. 本项目实测补充](#5-本项目实测补充)
  - [5.1 登录页白框：Wine MSHTML / Gecko 的通病](#51-登录页白框wine-mshtml--gecko-的通病)
  - [5.2 必须走 Wine 虚拟桌面（按钮画不出来）](#52-必须走-wine-虚拟桌面按钮画不出来)
  - [5.3 虚拟桌面尺寸不要铺满屏幕](#53-虚拟桌面尺寸不要铺满屏幕)
  - [5.4 用 winelib 写小工具关弹窗 / 摆窗口](#54-用-winelib-写小工具关弹窗--摆窗口)
  - [5.5 VC++ / UCRT：vcruntime140 转发器缺失](#55-vc--ucrtvcruntime140-转发器缺失)
  - [5.6 ext4 大小写敏感](#56-ext4-大小写敏感)
- [6. 同系产品（Audition / Premiere / After Effects 等）](#6-同系产品audition--premiere--after-effects-等)
  - [6.1 离线包（ESD / Creative Cloud 离线介质）结构](#61-离线包esd--creative-cloud-离线介质结构)
  - [6.2 ★ 大小写坑：`Application.json` 必须首字母大写](#62--大小写坑applicationjson-必须首字母大写)
  - [6.3 ★ 纠正：32 位引导器**不是** mudhut 路径的前置条件](#63--纠正32-位引导器不是-mudhut-路径的前置条件)
  - [6.4 ★ mudhut 装离线包：2026-12-08 跑通的完整流程](#64--mudhut-装离线包2026-12-08-跑通的完整流程)
  - [6.5 磁盘预算与位置选择（实测修正）](#65-磁盘预算与位置选择实测修正)
  - [6.6 ★ Neutron 生成的 `.desktop`：菜单里没有 / 点了没反应的两个根因](#66--neutron-生成的-desktop菜单里没有--点了没反应的两个根因)
  - [6.7 没有截图工具时怎么验收（本次实际做法）](#67-没有截图工具时怎么验收本次实际做法)
  - [6.8 授权与边界](#68-授权与边界)
  - [6.9 After Effects 实测：2025 离线 / 2027 下载](#69-after-effects-实测2025-离线--2027-下载)
- [7. 资料来源](#7-资料来源)

---

## 1. 官方立场

### 1.1 是否有 Linux 原生版

**没有，而且从来没有。**

- 桌面版 Photoshop **从未有过 Linux 原生版**，官方系统要求只列 **Windows / macOS**。
- 【社区】https://voyager.so/blog/photoshop-for-linux

### 1.2 Web 版 Photoshop 的技术要求（2025-03-27）

官方 Web 版 Photoshop 的技术要求中，操作系统仅列：

- **Windows 10 64-bit 及以上**
- **macOS 10.15 及以上**
- **ChromeOS 102 及以上**

**Linux 不在列表内。**

### 1.3 Web 版 ≠ 桌面版

Web 版是桌面版的**功能子集**：**没有 Actions（动作）、没有脚本**等关键能力。所以不能把"有 Web 版"当成"有 Linux 支持"。

### 1.4 Wine 支持承诺

Adobe **没有任何针对 Wine 的兼容承诺**。Creative Cloud 安装器强依赖 MSHTML / MSXML3 与 IE9 风格行为（见 §4），这是 Adobe 主动设置的技术门槛。

---

## 2. AppDB 评级现状

【AppDB】主条目：https://appdb.winehq.org/appview.php?iAppId=17
超级维护者：**Bartosz Kosiorek**

### 2.1 Gold

| 版本 | 测试用 Wine 版本 | 备注 |
|---|---|---|
| **7.0** | **10.0** | **59 个测试，最稳的经典版** |
| CS2 | 3.9-staging | |
| 5 LE | — | |
| CC 2015 | 4.0 | |
| CC 2017 | 9.19 | |

> **推荐首选 Photoshop 7.0**：Wine 10.0 下 59 个测试记录，是全系列里最稳的一版。

### 2.2 Silver

| 版本 | 测试用 Wine 版本 | 备注 |
|---|---|---|
| 5.0 / 5.5 / 6.0 | — | |
| CC 14.0 | — | |
| CC 2014 | — | |
| **CS6** | **13.0** | **250 票，社区最热** |
| CC 2020 / 2021 / 2022 / 2023 / 2024 | — | |

> **CS6 是社区最热版本**（Wine 13.0，250 票），功能完整性报告最好（见 §2.6）。

### 2.3 Bronze

| 版本 | 测试用 Wine 版本 |
|---|---|
| CC 2018 | 8.19-staging |

### 2.4 Garbage（不可用）

- **Photoshop 3.0**
- **CC 2019**（Wine 10.5）

### 2.5 功能完整性报告

- **CS6**：报告称**绘画 / 图层 / 智能对象 / 滤镜 / PSD 存取 / 字体 / 显卡检测**均正常。这是 CS6 拿到 Silver 且社区最热的直接原因。
- **CC 2015**：报告称 **gdiplus 必需**，关闭时**崩溃**。

### 2.6 CrossOver 交叉验证

【社区】

- **Photoshop CS6**：https://www.codeweavers.com/compatibility/crossover/adobe-photoshop-cs6
  - 评级：**Limited Functionality**
  - 最后测试：**26.3.0 (macOS)**
  - Linux 侧 **20.0.4 – 26.3.0** 多个版本有评级
  - 倡导者包含 **Wine 开发者 Jactry Zeng**
- **Photoshop CC 2019**：https://www.codeweavers.com/compatibility/crossover/adobe-photoshop-cc-2019
  - 评级：**Will Not Install**

**结论**：CrossOver 的正式支持**停留在 CS6 及更老版本**。CC 之后的版本在商业兼容层上同样装不上。

---

## 3. 已知 workaround

### 3.1 老版本（CS6 及以前）

【社区】必需组件：

```bash
export WINEPREFIX="$HOME/.wine-ps-cs6"
wineboot -i

# 老版必需：gdiplus + corefonts
winetricks -q gdiplus corefonts
```

> **gdiplus 是硬依赖**（CC 2015 报告：关闭时直接崩溃）。不要用 builtin gdiplus，去掉它程序就崩。

也可以用 **PlayOnLinux 预设脚本**一键装老版本：

```bash
# 安装 PlayOnLinux 后，在图形界面选择 Photoshop CS6 预设脚本
# 或命令行
playonlinux --run "Photoshop CS6"
```

### 3.2 CC 版：Creative Cloud 安装器

【社区】CC 安装器依赖：

- **MSHTML**（IE 浏览器控件）
- **MSXML3**（XML 解析）
- **IE9 风格行为**

对应 winetricks 组件：

```bash
export WINEPREFIX="$HOME/.wine-ps-cc"
wineboot -i

winetricks -q msxml3 mshtml gdiplus corefonts vcrun2019
```

但仅有 winetricks 组件**通常还不够**——版本探测那一层需要打补丁，见 §4.2。

### 3.3 登录弹窗交给外部浏览器

【社区】**CC / Behance 登录页依赖 IE 控件**，Wine Gecko 渲染 IE 版本探测失败非常常见。

**优先策略：把登录交给外部系统浏览器**，而不是在 Wine 里硬啃 IE 控件：

```bash
# 从 CC 安装器 / 应用里复制登录 URL，用系统浏览器打开
xdg-open "https://accounts.adobe.com/..."
```

这一条与 Autodesk 的登录白框绕法完全同源：这是 **Wine MSHTML / Gecko 对 IE 版本探测的通病**——安装器/应用内嵌网页控件探测到 IE 版本过低就拒绝渲染（白框）或拒绝继续。通用绕法有两条：给 `mshtml` 设合适 override（如 `mshtml=b` 走 Gecko builtin），或用 winetricks 的 IE 伪装类 verb。Autodesk 侧的具体补丁与实测细节见本 skill 的 `vendor-autodesk.md`。

★ **“外部浏览器”不是通用解**：如果登录按钮调自定义协议（如 Autodesk 2026 的 `clic://`），
Linux 浏览器没有 handler，点取消就断；这类必须用应用内嵌 WebView2 完成认证。
2026 的实测与边界见 `vendor-autodesk.md` §5.7。

### 3.4 图形与运行库

```bash
# CC 2015+ 建议
winetricks -q dxvk vcrun2019 dotnet48

# 关闭客户端侧图形（部分 CC 版本启动崩溃时尝试）
# 注意：ClientSideGraphics 是 Wine X11 Driver 的通用键，不是 CATIA 专属 workaround；
# 本条未在本项目 Photoshop 上实测，属可尝试配方，不要当成确定解法。
wine reg add 'HKCU\Software\Wine\X11 Driver' /v ClientSideGraphics /d N /f
```

---

## 4. 典型 bug 与绕过

### 4.1 症状总览（Wine 侧未单独立 bug 的常见故障）

| 症状 | 根因 | 缓解 |
|---|---|---|
| 启动即崩 | gdiplus 缺失或用了 builtin | `winetricks -q gdiplus` |
| CC 安装器白框 / 无内容 | MSHTML / Gecko IE 版本探测失败 | 见 §4.2 补丁，或改用外部浏览器登录 |
| XML 解析报错 | MSXML3 缺失 / 严格解析 | `winetricks -q msxml3` + CDATA 包装补丁 |
| CS6 之外版本装不上 | 安装器技术门槛 | 降级到 CS6 / 7.0 |
| VC++ 运行库报错 | `api-ms-win-crt-*` 转发器缺失 | 见 §5.5（提取 + override）、§5.6（大小写硬链接） |

### 4.2 开发者 PhialsBasement 的 Wine 补丁（关键突破）

【社区】报道：https://www.tomshardware.com/software/linux/developer-patches-wine-to-make-photoshop-2021-and-2025-run-on-linux-adobe-creative-cloud-installers-finally-work-thanks-to-html-javascript-and-xml-fixes

补丁做了三件事：

1. **修正 Wine 的 ID 处理**（Wine 内部生成的标识不符合 Adobe 期望的格式）。
2. **把 XML 包进 CDATA**，绕过 Adobe 侧的严格解析。
3. **强制模拟 IE9 事件处理**，让登录 / 安装流程走通。

效果：**Photoshop 2021 / 2025 可以安装并运行**。

**现状与代价**：

- 补丁曾投向 **Valve Proton**，但被要求**先提交给 WineHQ 上游**。
- 目前**需要自行编译 patched Wine**，没有现成发行版可用。

编译方向（示意）：

```bash
# 在 Wine 源码树打上 PhialsBasement 的补丁后编译
cd wine-source
patch -p1 < photoshop-cc-fix.patch
./configure --enable-win64
make -j"$(nproc)"
sudo make install
```

> 这是"能跑 CC"的唯一已知路径，代价是自己维护一份 Wine 分支。**如果需求只是"能修图"，强烈建议直接用 CS6 或 7.0**，不要为此自编译 Wine。

### 4.3 登录页 IE 探测失败的通病

**现象**：CC / Behance 登录页依赖 IE 控件，Wine Gecko 渲染时 IE 版本探测失败。

**根因**：Wine MSHTML / Gecko 上报的 IE 版本（MSIE 7.0 一类）与页面要求的 IE9+ 不符，页面直接跳兜底页或白框。

**绕过优先级**：

1. **首选**：把登录交给**外部系统浏览器**（`xdg-open`）。
2. 次选：打 PhialsBasement 补丁强制模拟 IE9。
3. 兜底：降级到不需要 CC 登录的老版本（CS6 / 7.0）。

---

## 5. 本项目实测补充

> 以下全部为【本项目实测】，来自本项目在 Linux + Neutron Wine 上适配 Windows 专业软件的实际经验。虽以 AutoCAD / Origin 为主要实验对象，但根因与 Photoshop 完全一致。

### 5.1 登录页白框：Wine MSHTML / Gecko 的通病

**现象**：起始页 / 登录弹窗是**嵌入式 IE 控件**，在 Wine 下显示白框或跳兜底页。

**根因**：Wine Gecko 上报的浏览器版本号是 **MSIE 7.0**。Autodesk 页面一看到就跳"需要 Internet Explorer 11"兜底页。Adobe CC 安装器的 IE9 伪装补丁（§4.2）**根因完全相同**——这说明这是 **Wine MSHTML / Gecko 对 IE 版本探测的通病**，不是某一家厂商独有。

**通用绕法**：

```bash
# 绕法一：命令行直接带文件启动，不创建起始页 / 不弹登录页
wine explorer /desktop=App,1792x1120 "C:\Program Files\App\app.exe" "Z:\path\file.ext"

# 绕法二：把登录 URL 交给系统浏览器
xdg-open "http://127.0.0.1:36677/ui/v1/lgs.html?..."
```

### 5.2 必须走 Wine 虚拟桌面（按钮画不出来）

**现象**：窗口的最小化 / 最大化 / 关闭三按钮完全画不出来、点不到。

**根因**：程序**自绘标题栏**，但三按钮**依赖 Windows DWM 绘制非客户区**；Wine 没有 DWM 合成器，所以画不出来。

**修复**：让 Wine 自己扮演窗口管理器画真窗框：

```bash
wine explorer /desktop=App,1600x1000 app.exe
```

### 5.3 虚拟桌面尺寸不要铺满屏幕

**现象**：虚拟桌面设为 `1920x1200`（在 2560x1600 屏幕上），右边缘贴屏幕边，鼠标落到 Wine 坐标 `x=1919` 时命中测试把按钮判成**标题栏**：

```
WM_SYSCOMMAND f012   ← SC_MOVE + HTCAPTION（只是拖动，错的）
WM_SYSCOMMAND f120   ← SC_RESTORE（我们想要的）
```

结果：要点很多次才碰上一次。

**修复**：缩到比屏幕小一圈，一次命中：

```bash
wine explorer /desktop=App,1792x1120 app.exe   # 或 1600x1000
```

### 5.4 用 winelib 写小工具关弹窗 / 摆窗口

模式思路（早期实验文件名 `acad_window_fix.c`，源码未随 skill 分发，需自行编写；同样适用于 Photoshop 的 CC 弹窗）。

1. `EnumWindows` 找主窗口和 IE 弹窗。
2. 对**弹窗** `PostMessage(hwnd, WM_CLOSE, 0, 0)`。
3. 对**主窗口** `SetWindowPos` 摆到 workarea 的 **90% x 88% 居中**。

```bash
winegcc -o app_window_fix.exe app_window_fix.c -luser32 -lgdi32
mkdir -p "$HOME/.local/lib/<app>"
cp app_window_fix.exe "$HOME/.local/lib/<app>/"
```

### 5.5 VC++ / UCRT：vcruntime140 转发器缺失

**现象**：`vcruntime140` 的 `api-ms-win-crt-*` 转发器缺失，导致 vcruntime140 加载失败，级联到 msvcp140 / mfc140u 全部失败。

**修复**：设 `native,builtin`（**注册表语法**）：

```bash
wine reg add 'HKCU\Software\Wine\DllOverrides' /v vcruntime140 /d 'native,builtin' /f
```

这属于 **VC++ 140 通用问题**，AutoCAD / Adobe 的 `vcrun2019` 依赖同样适用。**"三件套修复"要点**（缺一重现故障）：

1. **提取转发器**：从微软官方 `vc_redist.x86.exe` / `vc_redist.x64.exe` 的 **`a10` cab** 提取 `api-ms-win-crt-*` / `api-ms-win-core-*` 转发器与 VC++ DLL；★ cab 内文件名用下划线（`api_ms_win_crt_X_l1_1_0.dll`），**必须改回连字符名**（`api-ms-win-crt-X-l1-1-0.dll`）；x64 拷进 `drive_c/windows/system32`，x86 拷进 `syswow64`。
2. **大小写硬链接**：用硬链接补大写 DLL 名（见 §5.6），ext4 大小写敏感会让程序按大写名找不到 DLL。
3. **环境变量收敛**：`WINEDLLOVERRIDES` 只保留必要项，且只接受 `n` / `b` / `n,b` 缩写；`native,builtin` 必须写注册表。

★ **不要用环境变量写 `vcruntime140=n`**——强制 native 之后失去 builtin 兜底，只要有一个转发器不到位就直接硬失败，反而死得更早。

> **切记**：不要在**环境变量**里写 `native,builtin`——那是**注册表语法**。环境变量 `WINEDLLOVERRIDES` 只接受 `n` / `b` / `n,b` 这类缩写，多个 DLL 之间用**分号**分隔（逗号是分隔「同一 DLL 的加载顺序」的）。

自动化脚本见本 skill 的 `scripts/install-ucrt-fwd.sh`；Origin 案例的完整实测数据（OOM 根因链、修复前后指标对比）见本 skill 的 `vendor-originlab.md`。

### 5.6 ext4 大小写敏感

**现象**：`VCRUNTIME140.dll` ≠ `vcruntime140.dll`。prefix 内必须保证 DLL **文件名大小写与程序 import 表请求一致**。

**修复**：用**硬链接**补大写名（不占空间、内容永远一致）：

```bash
cd "$WINEPREFIX/drive_c/windows/system32"
ln vcruntime140.dll VCRUNTIME140.dll
ln msvcp140.dll    MSVCP140.dll
```

---

## 6. 同系产品（Audition / Premiere / After Effects 等）

> 【本项目实测】本节来自 2026-12-08 在 Linux 上适配 **Adobe Audition 2025（v25.6, win64）** 离线包的实测。
> 机制与 Photoshop 同源（同一套 Adobe 安装管理器 AAM），因此**通用项可直接复用**，但具体步骤以本节实测为准。

### 6.1 离线包（ESD / Creative Cloud 离线介质）结构

第三方分发的 CC 离线包长这样，`products/` 下每个 SAP 一个目录：

```text
Au2025v25.6(64bit)/
├── Set-up.exe                    # Adobe 安装管理器启动器（32 位 stub）
├── packages/
│   ├── ApplicationInfo.xml       # CC 桌面端包清单
│   ├── AAM/                      # Adobe 安装管理器本体
│   ├── ACC64/ ADC64/             # 32/64 位组件
│   └── ...
└── products/
    ├── AUDT/                     # Audition
    │   ├── Application.json      # ★ 清单（注意大写 A）
    │   └── AdobeAudition25All.zip   # 主程序 payload（约 700 MB）
    ├── VC14win64/                # VC++ 2015-2022 x64 运行时
    └── UNPP/                     # 未授权弹窗屏蔽工具（非官方）
```

★ **不要用包里的 `products/UNPP`**（未授权弹窗屏蔽工具）：它绕过厂商授权措施，不在本 skill 范围。授权正路见 §6.8。

★ 包结构以 `ls` 实测为准：本次（2026-12-08）还带 `resources/`（含 `AdobePIM.dll`）与 `driver.xml`，`packages/` 下 `ACC`/`ADC` 与 `ACC64`/`ADC64` 成对出现。清单大小写坑见 §6.2。

### 6.2 ★ 大小写坑：`Application.json` 必须首字母大写

【本项目实测】Linux 区分大小写，Adobe 打包工具产出的清单文件名是 **`application.json`（小写 a）**，而安装工具按 **`<SAP>/Application.json`（大写 A）** 查找。**不补这个软链，安装工具直接报"不是有效的离线包"**：

```bash
SRC="/path/to/Au2025v25.6(64bit)"
for d in "$SRC"/products/*/; do
  [ -f "$d/application.json" ] && [ ! -e "$d/Application.json" ] \
    && ln -sfn application.json "$d/Application.json"
done
```

★ 本次（2026-12-08）的包**已自带**大写软链，安装的 resolve 阶段直接通过（`resolve: package verified · 1 dep(s) staged`）。换包时先 `ls -l products/*/` 确认，缺了再按上面补。

### 6.3 ★ 纠正：32 位引导器**不是** mudhut 路径的前置条件

【本项目实测】`Set-up.exe` 确实是 **PE32 (i386)**，payload 是 64 位。但**离线安装这条路根本不跑它** —— `mudhut install --help` 原文：

> `download` and `offline` run Adobe's installer engine ... (decrypt; **no Set-up.exe/WAM/CC-desktop**)

所以 32 位能力只在"自己双击 `Set-up.exe`"时才是前置条件。★ **别拿 32 位探针给离线包判死刑。**

★ **2026-12-08 纠正本节旧结论。** 旧版写"发行版 wine-11.23 纯 wow64、32 位静默挂死、装不了"，当天复测（同一台机）：

| 构建 | `i386-unix` | prefix 的 `syswow64` | 32 位实跑 |
|---|---|---|---|
| 发行版 `/usr/bin/wine` `wine-11.23` | **无**（新 WoW64） | 881 个（prefix `au25c`） | ✅ **跑通**（退出码 0） |
| 同一套 Wine，prefix `audition2025-sys` | 无 | **0（无 syswow64）** | ❓ **退出码 3 = 无法判定** |

两条纠偏，都是这次踩出来的：

1. **`probe-32bit.sh` 退出码 3 ≠ 32 位不可用。** 它只说明"这个 prefix 里没有 `syswow64/cmd.exe`"（脚本自己的结论行就写"无法判定"）。换一个初始化完整的 prefix 再测。旧结论很可能就是拿这种 prefix 测出来的。
2. **静态特征一律不作判据**：`i386-windows` 文件数、`syswow64` 条目数、构建名（"纯 64 位 / 定制版 / 系统版"）都骗过人。判据只有实跑。

```bash
scripts/probe-32bit.sh --wine /usr/bin/wine --prefix <syswow64 完整的 prefix>
# 0=可运行  1=明确报错(换构建)  2=挂死(换构建/换机器)  3=无法判定 → 换 prefix 再测，不是"装不了"
```

★ 别靠 PATH 猜用的是哪套 Wine：Neutron 这类外挂盘部署常排在系统 Wine 前面，测的时候用 `--wine` 显式指定。

### 6.4 ★ mudhut 装离线包：2026-12-08 跑通的完整流程

> 上游是三个独立仓库：Neutron <https://github.com/Nico-LaFoucate/Neutron>（`neutron` CLI + Collider）、Mud Hut <https://github.com/Nico-LaFoucate/Mud-Hut>（Rust 写的 Adobe 安装器，独立仓库、独立发版）、neutron-wine <https://github.com/Nico-LaFoucate/neutron-wine>（Wine 补丁集）。`neutron setup` 会把 Mud Hut 一并装好，但两者版本不同步。截至 2026-12 仍为 beta，要求 64 位 Linux / glibc 2.39+ / Wayland；版本与安装行为以 `mudhut --version` 和上游文档为准。

【本项目实测】Neutron 部署自带 `mudhut`（Adobe 包管理器），直接吃 ESD 离线包，**不需要 Adobe 登录流程**。装成 Audition 2025 的命令序列：

```bash
source /run/media/<设备>/winer/neutron-deploy/env.sh    # ★ 外挂盘/自定义 root 部署必须，见 §6.6
SRC="/path/to/Au2025v25.6(64bit)"
PREFIX="$HOME/.local/share/neutron/prefixes/au2025"     # ★ 必须 ext4，见 §6.5

mudhut doctor --prefix "$PREFIX"       # 必须 READY；--prefix 让它按目标盘算余量
mudhut apps --source "$SRC"            # 哪些 SAP 真带 payload（✓ = 有）
mudhut install --method offline --source "$SRC" --prefix "$PREFIX" --dry-run audition
mudhut install --method offline --source "$SRC" --prefix "$PREFIX" audition
mudhut inventory --prefix "$PREFIX"    # 确认装上 + 版本 + 谁装的（只读，app 在跑也能用）
```

`--source` 接受两种形态：`<SAP>/Application.json` + payload zip 的目录，或 `.iso`/`.img`（mudhut 只读挂载）。本次输出（节选）：

```text
[ 30%] resolve: local manifest · AUDT 25.6.0.097 (win64)
  install language: zh_CN (the desktop language)
[100%] resolve: package verified · 1 dep(s) staged
[  5%] prereqs: prefix init + Win11 spoof + VC++ runtime
[ 15%] prereqs: Microsoft VC++ runtimes, UCRT, GDI+ and core fonts
[ 25%] seed: ACC runtime (HDBox/HDPIM + ESD engine)
[ 45%] install: HDPIM decrypt + install (this takes minutes)
[ 95%] verify: checking the decrypted binary
[100%] provision: neutron prefix provision
deferred: ['licensing/activation (inside the Adobe app)']
  installed: <PREFIX>/drive_c/Program Files/Adobe/Adobe Audition 2025/Adobe Audition.exe
```

关键点：

- **`--dry-run` 是零风险校验**：只做 resolve + verify，不动 prefix。包不完整、清单大小写不对都会在这一步暴露。
- ★ **mudhut 的 provision 已经把本 skill 的手工活全干完了**，别再叠加手工脚本（会和它写的 override 打架）：
  - `microsoft`：VC++/UCRT，12 个 override、拷 18 个 DLL，还会 `restored_wine_builtins`（`msvcp140_2.dll` / `vcruntime140_1.dll`）
  - `natives`：d3d8~d3d12/dxgi + NVIDIA（nvapi/nvcuda/nvencode/nvoptix）+ ucrtbase，23 个 override
  - `fonts` / `cjk_fonts` / `font_register`：16 + 20 个 CJK + **308 条字体注册**；`ms_core_fonts` 6/6 齐
  - `gdiplus_cjk_links` / `ui_font_substitutes` / `system_text_settings`（ClearType）/ `theme`（26 键）
  - `webview2`（154.0.4258.62）/ `mono_gecko` / `mshtml_register` —— 这三个正是 §4.3 登录白框的通用绕法，mudhut 直接配好了
  - `dxvk_conf` + `desktop_entries`（含图标、mime `application/x-neutron-sesx`）
  - → **不要**再手工跑 `scripts/install-ucrt-fwd.sh` / `scripts/fix-dll-case.sh`
- `mudhut` 卡在 `prereqs: prefix init` 的排查顺序：① prefix 落在 ntfs3 / 外挂盘（最常见，见 §6.5）；② 忘了 `source env.sh`（缺 `LD_LIBRARY_PATH` 时 32 位 helper 起不来）；③ 运行时带 NTsync 而宿主缺 `/dev/ntsync`。

**三种安装方法**（`mudhut install --method`）：

| 方法 | 适用 | 关键参数 |
|---|---|---|
| `offline` | 本地 ESD/CC 包或 `.iso`，全程无网络 | `--source <目录\|iso>`；ISO 由 `udisksctl` 只读挂载，不需要 root |
| `windows` | 已有 Windows 安装（双系统 C 盘、挂载的 `C:`、拷贝的 `drive_c` 树） | `--source <C:>`；整套搬用 `--suite`；不下载、不重装 |
| `download` | 没有离线介质，直接从 Adobe 服务器取包 | `--version <大版本>`、`--keep-download`；仍走 HDPIM，不需要 CC desktop |

★ **双系统/有 Windows 盘时优先 `windows`**：省流量、免解包，装出来的版本与 Windows 侧一致。迁移后仍要 `mudhut doctor --prefix` 复核，prefix 仍必须 ext4。
★ 三种方法都**不跑 `Set-up.exe`、不装 Creative Cloud desktop**，所以 §6.3 的 32 位结论对三者都成立。

**装完之后：升级、回滚、体检**（beta 期版本漂移快，就地升级比重装便宜）：

```bash
mudhut inventory --prefix "$PREFIX"                   # 已装应用 + 版本 + 来源（只读）
mudhut check-updates --prefix "$PREFIX"               # 只读；--all-prefixes 查全部
mudhut update --prefix "$PREFIX" audition --dry-run   # 就地年度升级；同 prefix 的 Adobe 应用必须先全关
mudhut update --prefix "$PREFIX" audition --to 25.6.0.097 --allow-unverified
mudhut snapshots --prefix "$PREFIX"                   # 升级前的自动快照
mudhut rollback --prefix "$PREFIX" [--app audition]   # 回滚到快照
mudhut repair --prefix "$PREFIX"                      # 0.3.5 之前建的 prefix 补桌面组件
```

- `update` 默认先做 snapshot；只有 `--no-snapshot` 才跳过。回滚只换回被替换的版本，不动账号与授权。
- `--json` 放在子命令前（`mudhut --json inventory ...`），给 Collider/自动化用；排障脚本可用它做结构化判读。
- `mudhut ledger` 看解析到的 Adobe 端点/应用清单；包来源可疑时先查它。

### 6.5 磁盘预算与位置选择（实测修正）

【本项目实测】本次 Audition 25.6 的真实账：

| 项 | 实测 | 说明 |
|---|---|---|
| 装完 prefix 总计 | **3.3 GB** | 其中程序目录 **2.1 GB** |
| 解包临时 | 数百 MB – 2 GB | 装完即释放 |
| **合计建议预留** | **≥ 6 GB** | 旧版本表写的"程序目录 ≈ 7 GB / 合计 ≥ 12 GB"偏大，按实测下调 |

★ **看空间用 `df -T`，不是 `df -h`。** 本机外挂盘有 113 GB 空闲，但类型是 **ntfs3**：Wine 在 ntfs3 挂载点上建不出 `dosdevices` 符号链接，`wineboot` 会失败或空转。**prefix 只能放在 ext4（本次是 `/`）**；安装介质（离线包本体）留在 ntfs3 上没问题。

```bash
df -T / /run/media/*/*                          # 先看类型，再看余量
du -sh ~/.local/share/neutron/prefixes/* 2>/dev/null
mudhut doctor --prefix "$PREFIX"                # 让 mudhut 按目标 prefix 所在盘再核一次
```

### 6.6 ★ Neutron 生成的 `.desktop`：菜单里没有 / 点了没反应的两个根因

> 适用范围：本节两个根因出现在**自定义 root / 外挂盘部署**（`neutron setup` 的 root 不在默认 `~/.local/share/neutron`）时——`env.sh` 会把 `XDG_DATA_HOME` 重定向到该 root。默认家目录部署通常不触发；但仍建议核对 `.desktop` 落点与 `Exec` 里的 `neutron` 路径。

【本项目实测】两个独立根因：

1. **入口落点错。** provision 的 `desktop_entries` 步骤确实成功（`update-desktop-database: ok`、`gtk-update-icon-cache: ok`），但 `env.sh` 把 `XDG_DATA_HOME` 重定向到了外挂盘，于是 `.desktop` 落在 `$NEUTRON_ROOT/xdg/data/applications/`，而 GNOME 菜单读 `~/.local/share/applications` → **菜单里根本没有**。
2. **Exec 假设数据目录就是 `~/.local/share`。** 生成的 Exec 形如 `env PATH=... NEUTRON_WINE_VERSION=... neutron launch <app> --prefix <dir> %f`。桌面会话不会读 `env.sh`，neutron 去 `~/.local/share/neutron` 找运行时 → 什么都没有 → **exit 4**；`Terminal=false` 让这句错误**没人看得见**。缺 `LD_LIBRARY_PATH`（lib32root）还会让 32 位 helper 起不来。

解法：用包装脚本把 env.sh 的环境补齐（日志落盘 + 前台 exec），入口写进家目录：

```bash
# 先只打印解析结果，不启动（排障用）
neutron-app-launcher.sh --root <deploy> --app audition --prefix <prefix> --check

# ~/.local/share/applications/neutron-audition-au2025.desktop
Exec=env NEUTRON_WAYLAND_APP_ID=neutron-audition-au2025 <deploy>/neutron-app-launcher.sh \
     --root <deploy> --app audition --prefix <prefix> %f

cp <deploy>/xdg/data/icons/hicolor/256x256/apps/neutron-audition-au2025.png \
   ~/.local/share/icons/hicolor/256x256/apps/
update-desktop-database ~/.local/share/applications
```

★ **三处统一规则照旧**：`Icon=` / `StartupWMClass=` / `NEUTRON_WAYLAND_APP_ID` 都等于 `.desktop` 文件名（本次 `neutron-audition-au2025`）。生效证据在会话日志：

```text
err:waylanddrv:wayland_init_process_name neutron-appid: using launcher-supplied Wayland app_id "neutron-audition-au2025" (NEUTRON_WAYLAND_APP_ID)
```

★ **图标不显示（应用页 / dock / 桌面都是空白或通用图标）** —— 2026-12-08 实测根因：**用户 `~/.local/share/icons/hicolor/` 缺 `index.theme`，或 index.theme 只列了 `apps`/`mimetypes`**。此时 `gtk-update-icon-cache` 失败（非 0）或只索引部分目录，没被索引的目录 GTK 根本不查 —— 就算 PNG 就在 `256x256/apps/` 里也解析不到（`Icon=` 写的名字没错也会空白）。

解法：**优先直接复制系统完整 hicolor index.theme**，不要手写精简版。精简版会漏掉 `places`/`status`/`actions`/`devices` 等上下文，以及父目录（如 `[64x64]`）的 `Size` 字段；DING 会刷 `Theme directory ... has no size field`，桌面上的主目录/回收站/磁盘图标也会消失。

```bash
cp /usr/share/icons/hicolor/index.theme ~/.local/share/icons/hicolor/index.theme
gtk-update-icon-cache -f -t ~/.local/share/icons/hicolor   # 期望 "Cache file created successfully"
strings ~/.local/share/icons/hicolor/icon-theme.cache | grep -c <图标名>   # 必须 >= 1
python3 -c "import gi;gi.require_version('Gtk','3.0');from gi.repository import Gtk;\
t=Gtk.IconTheme.get_default();t.rescan_if_needed();print(t.has_icon('<图标名>'))"
```

如果必须手写：每个父目录（如 `[64x64]`）也要有 `Size`，并覆盖 `places`/`status`/`actions`/`devices` 等上下文。

★ **DING 日志 `Couldn't parse X.desktop as a desktop file`**：先查 `Exec=` 的目标是否还存在，不要先怀疑图标主题。典型例子：APM/Amber 安装的应用桌面文件是 `Exec=apm run ...`，一旦卸载 `amber-package-manager`，`apm` 消失，DING 就把 `.desktop` 当普通文件，表现就是「桌面图标消失」。重装原生包（如 `pacman -S zed obsidian`）后，用 `/usr/share/applications/` 的官方 `.desktop` 替换桌面副本，重新 `chmod +x`、`gio set ... metadata::trusted true`，再重载 DING：

```bash
gnome-extensions disable ding@rastersoft.com && sleep 1 && gnome-extensions enable ding@rastersoft.com
journalctl --user -b --since '1 minute ago' | grep -i "Couldn't parse"   # 应为空
```

- **桌面快捷方式**：拷到 `~/桌面`（中文 locale 下不是 `~/Desktop`），`chmod +x` + `gio set <file> metadata::trusted true` —— 少了 trusted，GNOME 当不可信文件处理。
- **dock 常驻**：`gsettings get org.gnome.shell favorite-apps` 读出来**追加**再 `set` 回去，别整体覆盖（会丢掉原有收藏）。
- 已经开着的窗口图标不会热更新，重启应用才生效。

### 6.7 没有截图工具时怎么验收（本次实际做法）

【本项目实测】会话日志：`$NEUTRON_ROOT/xdg/data/neutron/logs/<app>-<prefix>-<YYYYMMDD-HHMMSS>.log`（`XDG_DATA_HOME` 未重定向时在 `~/.local/share/neutron/logs/`）。app 在跑时日志会持续增长（本次从 1242 行涨到 1902 行）。

可量化判据（本次实测值）：

| 判据 | 命令 / 关键词 | 本次 |
|---|---|---|
| 依赖加载 | `grep -c import_dll` | **0** |
| 崩溃 | `unhandled exception` / `segfault` | 无 |
| 图形后端 | `Found device:` / `feature level` | DXVK v2.7.1 → `NVIDIA GeForce GTX 1650 (NVIDIA 620.85.2)`，max `12_1`、using `10_0` → **不是 llvmpipe** |
| 窗口真在出帧 | `dcomp:own_copy_read ... first read` | `first read 888x631`（尺寸即窗口大小） |
| app_id 生效 | `launcher-supplied Wayland app_id` | `neutron-audition-au2025` |
| 内存 | `ps -eo rss=,args= \| grep 'Adobe Audition[.]exe'` | 1365 MB → 920 MB 后平稳 |

★ **不要把 `err:` 行数当故障计数。** 本次 1902 行里 272 行是 `err:`（waylanddrv 168 / dcomp 27 / heap 17 / win 14 / server 12 / d3d 10 / keyboard 9 …），其中 Neutron 把自己的 gate 诊断也用 `err:` 级别输出：

```text
err:server:neutron_fd_high neutron-fdhigh: gate NEUTRON_FD_HIGH resolved to 1 (floor 1024)
err:heap:neutron_heap_base_guard neutron-heap-guard: gate NEUTRON_HEAP_BASE_GUARD resolved to 1
```

`err:d3d:wined3d_adapter_gl_init Failed to get a GL context` 在 DXVK prefix 里也是常态（wined3d 拿不到 GL，但 D3D11 走 DXVK）。

真正值得记的 GNOME Wayland 限制（日志原文）：

- `doesn't support optional zwlr_data_control_manager_v1 (clipboard functionality will be limited)` → **剪贴板受限**，跨 app 复制粘贴可能不完整
- `doesn't support xdg_toplevel_icon_manager_v1 (window icons will not be supported)` → 窗口图标不支持（任务栏图标仍靠 `.desktop`）

★ **`pgrep -f` / `grep` 自匹配**：`ps … | grep 'Adobe Audition[.]exe'` 的 `[.]` 是必须的，否则 grep 自己会被匹配，进程数虚报。

★ **截图不是想有就有**：GNOME Shell 的 `org.gnome.Shell.Screenshot` 返回 `GDBus.Error.AccessDenied: Screenshot is not allowed`，本机也没有 grim / gnome-screenshot / spectacle。**这时不要假装看过界面** —— 视觉项（界面语言、标题栏三按钮、是否弹登录/激活页）交给用户确认，agent 只报日志里能量化的部分。

### 6.8 授权与边界

- 第三方分发包常带 `products/UNPP`（未授权弹窗屏蔽工具）。**不使用** —— 它绕过厂商授权措施，不在本 skill 范围。
- 正路：在 App 内用 Adobe 账号登录激活。mudhut 会把这一步显式标成 `deferred: ['licensing/activation (inside the Adobe app)']`，**不是失败**。
- 官方立场不变：Adobe 不为 Wine 提供任何兼容承诺（§1.4），能装上不等于有稳定性保证。

### 6.9 After Effects 实测：2025 离线 / 2027 下载

【本项目实测】2026-12-11，Neutron beta.45 / Mud Hut 0.3.13 / neutron-wine 11.10-240，
Arch 7.3.7 + Wayland + GTX 1650，13 GiB RAM。两个版本都装成，状态均为 `partial`（激活待登录）。
完整记录见 `cases/after-effects-2027.md`、`cases/after-effects-2025.md`。

| 项 | AE 2027 | AE 2025 |
|---|---|---|
| 安装 | `mudhut --method download --version 27`（27.0.0.78，下载 2.86 GiB） | `--method offline --source <ESD 目录>`（25.6.0.101） |
| manifest | 无需处理 | `products/*/application.json` 必须改成 `Application.json`（见 §6.2） |
| prefix | 约 12 GB | 约 11 GB |
| 启动 | `neutron launch` 正常 | `neutron launch` 在窗口创建阶段 `c0000005`，**直接起 wine 稳定** |

**Adobe Clean 字体缺失（两版都有，必须手工补）。** AE 把字体放在 CEP 资产目录：

```text
Program Files/Adobe/Adobe After Effects <版本>/Support Files/
  com.adobe.LABOR.LearningPanel/panel/assets/assets/AdobeClean-*.otf
```

Neutron 的 `seed_adobe_clean` 只扫 `Program Files/Adobe` 下 4 层并跳过 CEP 资产，找不到它，
`neutron doctor` 报 `font-replacements` PROBLEM（16 条替换指向不存在的家族，Photoshop 系会
启动死锁）。修法：把 7 个 OTF 去掉哈希后缀复制到 `windows/Fonts`，再
`neutron fonts repair --prefix <P>`；doctor 变 `fonts: GOOD`、37 个字体文件注册。

**`neutron launch` 的版本差异。** AE 2027 经 `neutron launch` 启动正常；AE 2025 在同一
prefix/运行时下会在主窗口从 SUBSURFACE 提升为 TOPLEVEL 之后抛 `c0000005`
（日志紧邻 `GPU Warning: GPU3 failed`），复现两次，而直接
`wine AfterFX.exe` 稳定。处置：AE 2025 的启动器绕过 launch，直接设
`WINEPREFIX` + `NEUTRON_WAYLAND_APP_ID=neutron-aftereffects-ae2025` 起 neutron-wine；
DPI 仍读 prefix 的 `LogPixels=120`，不受影响。

**内存与登录。** 13 GiB 低于 AE 2025/2027 的最低 16 GiB（推荐 32 GiB），首次启动弹
“系统兼容性报告：memory”，点“继续处理已知问题”。空项目 RSS：2027 约 4.5 GB 持平，
2025 约 4.8→5.3 GB 后持平。登录窗口是应用内嵌浏览器，可直接输入邮箱——与 AutoCAD 2026
的 `clic://` 不同，**不要**把 AE 的登录交给宿主浏览器。

**验收要点。** 自动项在 Wayland 下 A5 必然 skipped，判决为 `partial` 而非 `auto-pass`；
`neutron launch` 会 detach，自动采样要直接起 wine 才能看到 AfterFX。脚本化 M1/M2 可用
`AfterFX.exe -r script.jsx`：建合成/图层并保存 `.aep`，关闭后重开可验证往返。

---

## 7. 资料来源

| 类别 | 内容 | URL |
|---|---|---|
| 【社区】 | Photoshop for Linux：官方系统要求与 Web 版技术要求（2025-03-27，Linux 不在列表） | https://voyager.so/blog/photoshop-for-linux |
| 【AppDB】 | WineHQ AppDB：Adobe Photoshop 主条目（超级维护者 Bartosz Kosiorek） | https://appdb.winehq.org/appview.php?iAppId=17 |
| 【社区】 | Tom's Hardware：PhialsBasement 补丁让 Photoshop 2021/2025 在 Linux 上跑起来 | https://www.tomshardware.com/software/linux/developer-patches-wine-to-make-photoshop-2021-and-2025-run-on-linux-adobe-creative-cloud-installers-finally-work-thanks-to-html-javascript-and-xml-fixes |
| 【社区】 | CrossOver：Photoshop CS6（Limited Functionality，最后测试 26.3.0 macOS） | https://www.codeweavers.com/compatibility/crossover/adobe-photoshop-cs6 |
| 【社区】 | CrossOver：Photoshop CC 2019（Will Not Install） | https://www.codeweavers.com/compatibility/crossover/adobe-photoshop-cc-2019 |
| 【本项目实测·跨软件通用】 | 登录白框 / 虚拟桌面 / 尺寸留余量 / winelib 小工具 / UCRT / 大小写敏感 —— **在 AutoCAD/Origin 上实测，Photoshop 本身未实测**，机制通用但非本产品证据 | 本文档 §5 |
| 【本项目实测】 | Audition 2025 v25.6.0.097 离线包 + `mudhut install --method offline` 装成（2026-12-08）：32 位判读纠正、mudhut 全流程与 provision 清单、磁盘实测、`.desktop`/XDG 陷阱、无截图验收、授权边界 | 本文档 §6.3–§6.8 |
