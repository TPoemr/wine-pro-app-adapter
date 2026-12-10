# 厂商专项参考：Autodesk（AutoCAD 家族）

> 适用范围：AutoCAD 全系及垂直产品（AutoCAD LT、Mechanical、Electrical、Civil 3D、Inventor 等）。
> 来源标记约定：【官方】厂商/博物馆/权威站点；【AppDB】WineHQ AppDB 与 Bugzilla；【社区】论坛/博客/第三方；【本项目实测】本项目在 Linux + Wine 上跑通的实战经验。

---

## 1. 官方立场

### 1.1 是否有 Linux 原生版

**没有。** Autodesk 官方支持文章《Linux 上的 AutoCAD 和单一专业化产品》明确表态：

> AutoCAD 不可用作原生 Linux 应用程序；在 Linux 上使用 Wine 或其他 Windows 兼容层时不支持 AutoCAD。

【官方】https://www.autodesk.com.cn/support/technical/article/caas/sfdcarticles/sfdcarticles/ESP/AutoCAD-and-verticals-on-Linux.html

这意味着：

- 没有任何 AutoCAD 版本提供 Linux 原生安装包。
- 在 Wine / Proton / CrossOver 等兼容层上运行 AutoCAD **不在 Autodesk 的支持范围内**，出问题不能提官方支持工单。
- 官方要求的平台只有 Windows 与 macOS。

### 1.2 历史路线

- AutoCAD **R13（1994）** 是最后一版可以在 UNIX / MS-DOS 上运行的版本。此后 AutoCAD 彻底转向 Windows。
  - 【官方】Computer History Museum：https://www.computerhistory.org/revolution/artifact/216/598
  - 【社区】AUGI 论坛存档：https://forums.augi.com/archive/index.php/t-64394.html
- 所以"UNIX 上跑 AutoCAD"是 1994 年以前的历史，不能用来论证今天有 Linux 版。

### 1.3 产品路线

- 现行产品线为 AutoCAD 2024 / 2025 / 2026 + AutoCAD LT 2024 / 2025 / 2026。
- 授权体系转向 **Autodesk Identity / Autodesk Licensing Service（AdskLicensingService）+ ODIS 安装器**，登录与许可强依赖联网与 MSIX/APPX 打包技术——这恰恰是 Wine 最难模拟的部分（见 §4）。
- 没有针对 Wine 的兼容承诺，也没有跨平台重写计划。

---

## 2. AppDB 评级现状

【AppDB】主条目：https://appdb.winehq.org/objectManager.php?sClass=application&iId=86
超级维护者：**Bartosz Kosiorek**

### 2.1 Gold

| 版本 | 测试用 Wine 版本 |
|---|---|
| R14 MDT | 4.13-staging |
| 2000 | 1.7.43 |
| 2002 | 1.9.11 |
| 2004 | 5.9 |
| 2005 | 9.2 |
| 2006 | 1.4.1 |
| AutoCAD LT 98 | 1.4.1 |

结论：**2006 及更早的版本是 Wine 上的甜点区**，装完基本可用。

### 2.2 Silver

| 版本 | 测试用 Wine 版本 |
|---|---|
| R13 | 1.1.32 |
| 2000i | 1.3.24 |
| 2014 SP1 | 11.2-staging |
| AutoCAD LT 97 | 1.1.9 |

### 2.3 Bronze

| 版本 | 测试用 Wine 版本 | 备注 |
|---|---|---|
| 2026 | 11.17 | "费很大功夫才跑起来，仍在稳定化" |

### 2.4 Garbage（不可用）

- **2007–2012 全系**
- **2015**
- **2018–2022**
- **2024**
- **AutoCAD LT 2020**

### 2.5 无独立评级条目

- **2025**（无独立评级条目，相关问题见 §4 的 Bug 57745 / 58554）

### 2.6 CrossOver 交叉验证

【社区】https://www.codeweavers.com/compatibility/crossover/autocad （App Id **2310**）

- 主条目评级：**Will Not Install**
- 最后测试版本：22.1.1（Mac），标注 **Outdated Rating**
- 子条目只覆盖 **2000–2009**，条目更新停留在 **2012-12-07**
- 结论：**CrossOver 对现代 AutoCAD 没有实质支持**。商业兼容层在这里帮不上忙。

---

## 3. 已知 workaround

### 3.1 老版本（2006 及更早）基础组件

【社区】典型 winetricks 组合：

```bash
# 建独立 prefix
export WINEPREFIX="$HOME/.wine-autocad2004"
wineboot -i

# 老版必需组件
winetricks -q corefonts gdiplus gecko tahoma
```

注册阶段把 `shlwapi.dll` 覆盖设为 **Native (Windows)**：

```bash
# 方式一：winecfg 图形界面 → Libraries → 新增 shlwapi → 选 Native (Windows)
# 方式二：注册表直接写
wine reg add 'HKCU\Software\Wine\DllOverrides' /v shlwapi /d native /f
```

### 3.2 R14 序列号输入不全

【社区】R14 的序列号输入框在 Wine 下会被截断，必须把 winecfg 的 DPI 分辨率从 **96 改成 108** 才能输完整：

```bash
# 图形界面：winecfg → Graphics → Screen resolution 96 → 108
# 命令行等价：改注册表 LogPixels
wine reg add 'HKCU\Control Panel\Desktop' /v LogPixels /t REG_DWORD /d 108 /f
```

### 3.3 2004 的关键前提：虚拟桌面

【AppDB】https://appdb.winehq.org/objectManager.php?sClass=version&iId=2459

2004 条目明确写出：**必须设 Windows XP + 勾选 "Emulate virtual desktop"**，才能解决拖拽卡顿 / 开窗缓慢。这是该版本拿到 **Gold** 的前提条件。

```bash
# winecfg → Applications → Windows Version = Windows XP
# winecfg → Graphics → 勾选 "Emulate a virtual desktop"，设尺寸
# 命令行启动时临时指定：
wine explorer /desktop=AutoCAD2004,1600x1000 "C:\Program Files\AutoCAD 2004\acad.exe"
```

### 3.4 新版本（2014+）运行库与图形后端

【社区】

```bash
export WINEPREFIX="$HOME/.wine-autocad2025"
wineboot -i
winetricks -q dotnet48 vcrun2019 dxvk
```

关闭硬件加速以缓解启动崩溃。**注册表分支名随版本变化，先用 `wine reg query 'HKCU\Software\Autodesk\AutoCAD'` 列出实际分支再替换下面的占位值**——常见对应关系：R23.1 = AutoCAD 2020/2021，R24.x = 2022/2023/2024，R25.0 = 2025。不要照抄示例键名。

```bash
# 先查实际分支
wine reg query 'HKCU\Software\Autodesk\AutoCAD'
# 再用查到的分支名替换 R23.1（示例为 AutoCAD 2020 的键）
wine reg add 'HKCU\Software\Autodesk\AutoCAD\R23.1\ACAD-5001:409' \
  /v UseHardwareAcceleration /t REG_DWORD /d 0 /f
```

Mesa / OpenGL 侧可调项：

```bash
# 声明更高的 GL 版本，绕过部分版本检查
export MESA_GL_VERSION_OVERRIDE=4.6
# 开 GL 多线程优化
export __GL_THREADED_OPTIMIZATIONS=1
```

> 注意：这两个变量是"骗过版本检查 + 改善性能"的通用手段，具体取值要按显卡实际能力调整，乱设可能让程序直接拒绝启动。

---

## 4. 典型 bug 与绕过

### 4.1 Bug 57745 — 2025 官方 ODIS 安装器卡在 3%

【AppDB】https://bugs.winehq.org/show_bug.cgi?id=57745

现象（Wine 10.0）：

1. 安装器先遇 **7z 自解压失败**（对应 **Bug 57744**）。
2. 绕过 7z 问题后，安装进度卡在 **3%**。
3. `Install.log` 中出现大量 **MSIX / APPX** 相关错误。
4. 当前状态：**UNCONFIRMED**（尚未被 Wine 开发者确认）。

含义：Autodesk 新版 ODIS 安装器依赖 MSIX/APPX 打包栈，Wine 这块支持很弱，**基本不要指望用官方安装器装 2025**。可行方向是用已装好的 Windows 环境提取安装后的目录再拷进 prefix（俗称"绿色化"），但这属于绕过授权技术措施，**不在本 skill 推荐范围，仅作问题背景说明**。

### 4.2 Bug 58554 — RpcSs 启动失败 / AdskLicensingService 1053

【AppDB】https://bugs.winehq.org/show_bug.cgi?id=58554

现象（Wine 10.11 / 10.12）：

```
err:ole:start_rpcss Failed to start RpcSs service
```

随后 Autodesk CER / AdskLicensingService 启动失败，错误码 **1053**（服务未及时响应）。

结果：该 bug 最终被**报告者以自身配置问题关闭，状态 INVALID**。所以遇到同类报错时，先怀疑自己的 prefix 配置（服务启动顺序、注册表残留、旧版 AdskLicensing 残留进程），而不是直接认定是 Wine 的锅。

排查命令：

```bash
# 清理残留许可进程
pkill -f AdskLicensingService
pkill -f Adskservice

# 确认 RpcSs 是否能起来
wine sc query RpcSs
wine sc start RpcSs
```

### 4.3 Bug 17743 — 浮动工具栏错位

【AppDB】Bug 17743：浮动工具栏位置错乱。
常见缓解手段是启用虚拟桌面（见 §3.3 与 §5.1），让 Wine 自己管理窗口位置。

### 4.4 Bug 25120 — .NET 1.x 安装失败

【AppDB】Bug 25120：老版本 AutoCAD 自带 .NET 1.x 运行时安装失败。
老版（2005/2006 一类）装 .NET 1.x 时可能卡住，通常需要跳过该组件或使用原生安装包离线装。

---

## 5. 本项目实测补充

> 以下全部为【本项目实测】，来自本项目在 Linux + Neutron Wine 上适配 AutoCAD 2025 的实际过程。

### 5.1 AutoCAD 2025 必须走 Wine 虚拟桌面

**环境**：Neutron Wine 11.10-240。

**现象**：不用虚拟桌面时，AutoCAD 主窗口的最大化 / 最小化 / 关闭三个按钮完全画不出来，点不到。

**根因**：AutoCAD **自绘标题栏**（自己画客户区），但**最小化 / 最大化 / 关闭这三个按钮依赖 Windows DWM 绘制非客户区**。Wine 没有 DWM 合成器，所以这一层画不出来。

**修复**：用虚拟桌面，让 Wine 自己扮演窗口管理器、去画真窗框：

```bash
wine explorer /desktop=AutoCAD2025,1600x1000 acad.exe
```

这与 AppDB 2004 条目"虚拟桌面解决界面 / 性能问题"一脉相承（见 §3.3）——**虚拟桌面在 AutoCAD 上是跨版本的通用解药**。

★ **2026 例外**：AutoCAD 2026 + Neutron 11.10-240 + Wayland 实测**直接启动已有完整三按钮**，
不需要 vdesk；2025/旧定制 Wine 仍需。先看实际窗口，再决定是否套 vdesk，不要无条件套用。

### 5.2 虚拟桌面尺寸不要铺满屏幕

**现象**：虚拟桌面设为 `1920x1200`（在 2560x1600 屏幕上），右边缘正好贴屏幕边，鼠标落到 Wine 坐标 `x=1919` 时，命中测试把按钮判成**标题栏**，日志里出现：

```
WM_SYSCOMMAND f012
```

`f012` = `SC_MOVE` + `HTCAPTION`，也就是"拖动窗口"，而不是我们想要的：

```
WM_SYSCOMMAND f120
```

`f120` = `SC_RESTORE`（还原 / 最大化）。

结果：要点很多次才碰上一次按钮。

**修复**：把虚拟桌面缩到**比屏幕小一圈**即可一次命中：

```bash
# 推荐 1792x1120 或 1600x1000
wine explorer /desktop=AutoCAD2025,1792x1120 acad.exe
```

**通用规则**：虚拟桌面尺寸永远留出余量，不要等于屏幕分辨率，也不要贴着屏幕边缘。

### 5.3 登录页 / 起始页白框

**现象**：起始页 / 登录弹窗是一个**嵌入式 IE 控件**，显示成白框或直接跳到兜底页。

**根因**：Wine Gecko 上报的浏览器版本号是 **MSIE 7.0**，Autodesk 页面一看到就跳"需要 Internet Explorer 11"兜底页。

**绕法一**：命令行直接带 `.dwg` 文件启动，**不创建起始页**：

```bash
wine explorer /desktop=AutoCAD2025,1792x1120 \
  "C:\Program Files\Autodesk\AutoCAD 2025\acad.exe" \
  "Z:\home\user\drawings\test.dwg"
```

**绕法二**：把本地许可 URL 交给**系统浏览器**去登录：

```
http://127.0.0.1:36677/ui/v1/lgs.html?...
```

在系统浏览器（Chrome / Firefox）里打开这个地址完成登录。

**同类问题**：Adobe CC 安装器的 IE9 伪装补丁是同一根因——这是 **Wine MSHTML / Gecko 对 IE 版本探测的通病**，不是 Autodesk 独有。Adobe 侧的具体补丁与实测细节见本 skill 的 `vendor-adobe.md`。

### 5.4 用 winelib 写小工具关弹窗 / 摆窗口

模式思路（早期实验文件名 `acad_window_fix.c`，源码未随 skill 分发，需按下述思路自行编写）。

思路：

1. `EnumWindows` 遍历窗口，找到 AutoCAD 主窗口和 IE 弹窗。
2. 对**弹窗** `PostMessage(hwnd, WM_CLOSE, 0, 0)`。
3. 对**主窗口**用 `SetWindowPos` 摆到 workarea 的 **90% x 88% 居中**。

编译与安装：

```bash
# 编译
winegcc -o acad_window_fix.exe acad_window_fix.c -luser32 -lgdi32

# 产物放约定目录
mkdir -p "$HOME/.local/lib/autocad"
cp acad_window_fix.exe "$HOME/.local/lib/autocad/"
```

这套"winelib 小工具"模式同样适用于其它需要"关掉讨厌弹窗 + 摆正主窗口"的 Windows 专业软件。

### 5.5 VC++ / UCRT 转发器缺失

**现象**：`vcruntime140` 加载失败，因为 `api-ms-win-crt-*` 转发器缺失。

**修复**：设 `native,builtin`（**注册表语法，不是环境变量语法**）：

```bash
wine reg add 'HKCU\Software\Wine\DllOverrides' /v vcruntime140 /d 'native,builtin' /f
```

这属于 **VC++ 140 的通用问题**，同样适用于 AutoCAD / Adobe 的 `vcrun2019` 依赖。**"三件套修复"要点**（缺一重现故障）：

1. **提取转发器**：从微软官方 `vc_redist.x86.exe` / `vc_redist.x64.exe` 的 **`a10` cab** 提取 `api-ms-win-crt-*` / `api-ms-win-core-*` 转发器与 VC++ DLL；★ cab 内文件名用下划线（`api_ms_win_crt_X_l1_1_0.dll`），**必须改回连字符名**（`api-ms-win-crt-X-l1-1-0.dll`）；x64 拷进 `drive_c/windows/system32`，x86 拷进 `syswow64`。
2. **大小写硬链接**：用硬链接补大写 DLL 名（见 §5.6），ext4 大小写敏感会让程序按大写名找不到 DLL。
3. **环境变量收敛**：`WINEDLLOVERRIDES` 只保留必要项，且只接受 `n` / `b` / `n,b` 缩写；`native,builtin` 必须写注册表。

★ **不要用环境变量写 `vcruntime140=n`**——强制 native 之后失去 builtin 兜底，只要有一个转发器不到位就直接硬失败，反而死得更早。

自动化脚本见本 skill 的 `scripts/install-ucrt-fwd.sh`；Origin 案例的完整实测数据（OOM 根因链、修复前后指标对比）见本 skill 的 `vendor-originlab.md`。

### 5.6 ext4 大小写敏感导致 DLL 找不到

**现象**：Linux 的 ext4 **默认大小写敏感**，`VCRUNTIME140.dll` ≠ `vcruntime140.dll`。prefix 内如果只有小写名的文件，程序 import 表请求大写名时就会加载失败。

**修复**：用**硬链接**补大写名（不占额外空间，内容永远一致）：

```bash
cd "$WINEPREFIX/drive_c/windows/system32"
ln vcruntime140.dll VCRUNTIME140.dll
ln msvcp140.dll    MSVCP140.dll
# ... 其余按 import 表实际请求的名字补
```

用硬链接而不是复制的原因：**不占空间，且不会出现大小写两份内容不一致**。

---

### 5.7 AutoCAD 2026：ODIS / CER / DDA / WebView2

【本项目实测】2026（ODIS 25.1.60.0，简体中文）在 Neutron 11.10-240 上装成并可开图。
与 2025 相比，安装器的坑更集中：

- **CER Service 1627**：`x64/acadprivate/pkg.acadprivate.xml` 引用 `x64/CER/pkg.cer.xml`；
  CER 服务在 Wine 下安装失败（MSI 1627），ODIS 会**整体回滚**。复制介质到可写目录，
  删掉 `pkg.cer.xml` 依赖后再装。
- **DDA 下载卡死**：直接调用已安装的 `AdODIS/V1/Installer.exe -i install` 会去下载
  DDA-Core，`DownloadManager` 停在 `Preparing...`。用 `Setup.exe` 引导出的临时 DDA
  Installer，或让 Setup 的 DDA 子进程跑完；不要直接调已安装的 Installer。
- **WebView2 内存**：起始页 + 许可代理的 WebView2 一组可达约 5.6G RSS，AutoCAD 本体约 1.5G。
  6G cgroup 硬上限会被 OOM；8G 可活但起始页在 7.4G 时已卡。优先带 `.dwg` 启动。
- **认证不能走宿主浏览器**：许可服务 HTTP 在 `127.0.0.1:37757`（动态，从
  `AdskLicensingService.log` 读）。本地页面能打开，但登录按钮走 `clic://`，
  Linux 浏览器没有 handler；必须在 AutoCAD 内嵌 WebView2 里登录。
- **GPU**：DXVK/DirectComposition 选中 NVIDIA 独显；空闲约 363 MiB 显存。
- **Save As 对话框**：原生文件对话框会触发 Wayland surface 角色自旋（主线程 R、vol 千万级，
  日志 `surface has no xdg role yet`）；用 `FILEDIA=0` + `QSAVE`/`SAVEAS` 命令行保存。
  本环境虚拟桌面启动后黑屏/无 Ribbon，不要用 vdesk 绕。
- `--disable-gpu` 会让 WebView2 起始页黑屏，不要用。

完整命令、内存数字与排障见 `references/cases/autocad-2026.md`。

## 6. 资料来源

| 类别 | 内容 | URL |
|---|---|---|
| 【官方】 | Autodesk：Linux 上的 AutoCAD 和单一专业化产品（不支持 Wine） | https://www.autodesk.com.cn/support/technical/article/caas/sfdcarticles/sfdcarticles/ESP/AutoCAD-and-verticals-on-Linux.html |
| 【官方】 | Computer History Museum：AutoCAD R13（1994，最后的 UNIX/DOS 版） | https://www.computerhistory.org/revolution/artifact/216/598 |
| 【社区】 | AUGI 论坛存档：AutoCAD UNIX 历史讨论 | https://forums.augi.com/archive/index.php/t-64394.html |
| 【AppDB】 | WineHQ AppDB：AutoCAD 主条目（超级维护者 Bartosz Kosiorek） | https://appdb.winehq.org/objectManager.php?sClass=application&iId=86 |
| 【AppDB】 | WineHQ AppDB：AutoCAD 2004 版本条目（虚拟桌面 = Gold 前提） | https://appdb.winehq.org/objectManager.php?sClass=version&iId=2459 |
| 【AppDB】 | Wine Bug 57745：2025 ODIS 安装器卡 3%（MSIX/APPX 错误，UNCONFIRMED） | https://bugs.winehq.org/show_bug.cgi?id=57745 |
| 【AppDB】 | Wine Bug 58554：RpcSs 启动失败 / AdskLicensingService 1053（已 INVALID） | https://bugs.winehq.org/show_bug.cgi?id=58554 |
| 【AppDB】 | Wine Bug 17743：浮动工具栏错位 | https://bugs.winehq.org/show_bug.cgi?id=17743 |
| 【AppDB】 | Wine Bug 25120：.NET 1.x 安装失败 | https://bugs.winehq.org/show_bug.cgi?id=25120 |
| 【社区】 | CrossOver 兼容性数据库：AutoCAD（App Id 2310，Will Not Install） | https://www.codeweavers.com/compatibility/crossover/autocad |
| 【本项目实测】 | 虚拟桌面 / 尺寸留余量 / 登录白框 / winelib 小工具 / UCRT / 大小写敏感 | 本文档 §5 |
