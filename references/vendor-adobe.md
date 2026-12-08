# 厂商专项参考：Adobe（Photoshop / Creative Cloud）

> 适用范围：Photoshop 各版本（3.0 – CC 2024/2025）、**Audition / Premiere 等同系产品**及 Creative Cloud 桌面端安装器。
> 来源标记约定：【官方】厂商/权威站点；【AppDB】WineHQ AppDB 与 Bugzilla；【社区】论坛/博客/第三方媒体；【本项目实测】本项目实战经验。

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

### 6.2 ★ 大小写坑：`Application.json` 必须首字母大写

【本项目实测】Linux 区分大小写，Adobe 打包工具产出的清单文件名是 **`application.json`（小写 a）**，而安装工具按 **`<SAP>/Application.json`（大写 A）** 查找。**不补这个软链，安装工具直接报"不是有效的离线包"**：

```bash
SRC="/path/to/Au2025v25.6(64bit)"
for d in "$SRC"/products/*/; do
  [ -f "$d/application.json" ] && [ ! -e "$d/Application.json" ] \
    && ln -sfn application.json "$d/Application.json"
done
```

### 6.3 ★ 32 位安装器 vs 宿主 Wine 的 32 位能力（本次最大的坑）

【本项目实测】`Set-up.exe` 是 **PE32 (i386)** —— `file Set-up.exe` 输出 `PE32 executable ... Intel i386`。CC 安装器本体同样走 32 位路径。**payload 本身是 64 位，只有引导器是 32 位**，所以"能跑 64 位"完全不代表"装得上"。

★ **别再用"纯 64 位构建"这个说法下结论。** 2026-12-08 实测（同一台机）：

| 构建 | `i386-unix` | `wow64.dll` | prefix 的 `syswow64` | 32 位实跑 |
|---|---|---|---|---|
| Neutron `wine-11.10 TkG Staging NTsync` | 有 | 有 | 951 个 | ❌ 起不来（wineserver 也挂） |
| 发行版 `/usr/bin/wine` `wine-11.23` | **无**（纯 wow64） | 有 | 881 个 | ❌ 静默挂死（wineserver 正常） |

两套都装不了，但**病因不同**（一个 A 类、一个 B 类，见 `methodology.md` §1.3.2）。所以判据只有一个：

```bash
# 装任何 CC 离线包之前，先对目标 prefix 所在的那套 Wine 做实测
scripts/probe-32bit.sh --wine /usr/bin/wine --prefix ~/.wine
# 0=可运行(继续)  1=明确报错(换构建)  2=挂死(换构建/换机器)  3=缺 prefix(先按 §1.4 克隆)
```

退出码非 0 时**不要在 Adobe 包上浪费时间**——症状会是 `Set-up.exe` 零日志卡住，或 `mudhut` 卡在 `prereqs: prefix init`，两者都不给任何错误信息。

★ 别依赖 PATH：Neutron 这类外部盘部署的 Wine 常排在系统 Wine 前面，导致"以为在用系统 Wine，实际用的是另一套"。

### 6.4 用 mudhut / neutron 装离线包（Neutron 环境）

【本项目实测】Neutron 部署自带 `mudhut`（Adobe 包管理器），能直接吃 ESD 离线包，**不需要跑 Adobe 登录流程**——这是离线包相对在线安装的最大优势：

```bash
source /run/media/<设备>/winer/neutron-deploy/env.sh   # 关键：注入 LD_LIBRARY_PATH(lib32root)
SRC="/path/to/Au2025v25.6(64bit)"
PREFIX="$HOME/.local/share/wine/prefixes/audition2025"  # ★ 必须在家目录(ext4)

# 先看包里有什么（能识别出哪些 SAP 真的带了 payload）
mudhut apps --source "$SRC"

# 安装（offline = 完全本地，不联网）
mudhut install --method offline --source "$SRC" \
  --prefix "$PREFIX" audition
```

★ **`--prefix` 绝对不要指向 `$NEUTRON_ROOT/prefixes/...`**：Neutron 部署常在外置盘上，而 **Wine 无法在 NTFS 挂载点初始化 prefix**（建不出 `dosdevices` 符号链接）。指过去就会卡在 `prereqs: prefix init`，且不报错。详见 §6.5。

★ `env.sh` 必须 source：它设置 `LD_LIBRARY_PATH=$NEUTRON_ROOT/lib32root/usr/lib32`，这是宿主缺失的 32 位图形库副本。不 source 的话 32 位程序同样起不来。

★ `mudhut doctor` 会明确报 lib32 缺哪些库（`libwayland-client` / `libX11` / `libfreetype` 等），先跑它。

★ `mudhut` 卡在 `prereqs: prefix init` 时的排查顺序：① prefix 是否落在 NTFS/外部盘（最常见）；② `probe-32bit.sh` 是否非 0；③ 运行时是否带 NTsync 而宿主缺 `/dev/ntsync`。三条都不成立再怀疑包本身。

### 6.5 磁盘预算与位置选择

【本项目实测】Audition 25.6 全量安装的磁盘账要一起算，别只记"7 GB"：

| 项 | 典型占用 | 说明 |
|---|---|---|
| prefix（新建 win64） | 1.3 – 1.5 GB | 含 system32 + syswow64；纯 64 位初始化约 190 MB（**不完整，装不了 32 位引导器**） |
| 安装后的程序目录 | ≈ 7 GB | `drive_c/Program Files/Adobe/Adobe Audition 2025` |
| 解包临时空间 | ≈ 2 GB | `AdobeAudition25All.zip` 解压后 2.09 GB |
| 已有 prefix（若共用磁盘） | 视机器而定 | 本例 `origin2025b` 占 6.7 GB，容易把余量吃光 |
| **合计建议预留** | **≥ 12 GB** | 再留 2–3 GB 给 wineserver 日志/临时文件 |

先查：

```bash
df -h "$HOME"                       # prefix 和安装目标都要落在同一块有余量的 ext4 上
du -sh ~/.local/share/wine/prefixes/* ~/.local/share/neutron/prefixes/* 2>/dev/null
```

★ **prefix 必须在 ext4 等本地 Linux 文件系统上**：NTFS（`ntfs3`）挂载点建不出 `dosdevices` 符号链接，`wineboot` 会失败或空转。安装介质（离线包本体）可以留在大容量 NTFS 卷上，只把 prefix 放家目录。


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
