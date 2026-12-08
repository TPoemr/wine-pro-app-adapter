---
name: wine-pro-app-adapter
description: 在 Linux 上用 Wine 安装、适配和排查 Windows 专业软件（Autodesk AutoCAD、Adobe Photoshop、Dassault CATIA、OriginLab Origin 等 CAD/CAE/科学计算/创意类软件）。当用户要把 Windows 专业软件装到 Linux、排查 Wine 启动失败/OOM 内存暴涨/DLL 缺失/窗口缺少最小化最大化关闭按钮/还原按钮点击无效/界面变英文(locale)/任务栏图标不对(app_id)/卡在"正在初始化"/黑屏花屏、或需要为新软件生成 Wine 启动器时使用。涵盖 prefix 管理、winetricks、VC++/UCRT 运行库修复、DLL override 配置、虚拟桌面、WoW64、Wayland/X11 图形栈、D-Bus 死锁规避、安装包预检与系统化诊断，附 AppDB 评级与版本矩阵。Do NOT use for software with a native Linux build, for Steam/Proton gaming (use Proton directly), for pure Windows-side troubleshooting, or for generic Linux system administration unrelated to Wine.
license: MIT
compatibility: Requires Linux with Wine (tested on Neutron Wine 11.10-240, Wayland/AMD). Needs bash 4+, python3, cabextract, curl for the UCRT installer. Network access required to download Microsoft vc_redist. No Windows license or VM needed.
metadata:
  author: TPoemr
  version: "2.3.0"
  repository: https://github.com/TPoemr/wine-pro-app-adapter
  standard: https://agentskills.io/specification
---

# Wine 专业软件适配

## 概述

专业 Windows 软件（AutoCAD、Photoshop、CATIA、Origin 等）没有 Linux 原生版，厂商也不适配 Wine。路径高度同构：**用 Wine 跑 Windows 版，再逐层补上 Wine 缺失的 Windows 语义**。

本 skill 拆成五层关卡，配套可执行脚本与厂商专项知识。核心判断：**90% 的功夫不在启动，而在补齐 DLL 转发、DWM 窗口语义、D-Bus 交互。**

## 五层适配关卡

按顺序排查，多数问题会在某一层定位到：

| 层 | 补什么 | 典型症状 | 详见（精确到章节） |
|---|---|---|---|
| 1 · prefix 与运行库 | 独立 prefix、VC++/UCRT 转发器、DLL override | OOM 内存暴涨、DLL 缺失、启动即退 | `methodology` §2/§3/§4/§4.5 |
| 2 · 图形栈 | EGL/Mesa 驱动选择、渲染后端 | 黑屏、花屏、3D 不可用 | `methodology` §5；`diagnostics` §2 |
| 3 · 窗口与 DWM | 虚拟桌面、三按钮命中 | 无最小化/最大化/关闭、还原要点很多次 | `diagnostics` §13；`vendor-*` §5 |
| 4 · 会话与输入 | Wayland app_id、locale | 界面英文、任务栏图标分裂 | `diagnostics` §10；`methodology` §5 |
| 5 · 稳定性兜底 | D-Bus 死锁规避、内存上限 | 永远卡在"正在初始化"、拖垮桌面 | `diagnostics` §11/§12 |

## 工作流

### 阶段 0：先解剖，再查，再动手

**第 0 步：解剖安装包。** 失败原因大多写在 PE 导入表里，装之前看一眼能避开大部分瞎试：

```bash
scripts/analyze-installer.sh --file <安装包> --out report.md
```

输出：哪一层会出问题、该预装什么、建议安装顺序。解读见 `references/preflight.md`。

**第 1 步：查资料。** 本项目多个关键修复直接来自 Wine 官方 bug tracker，winetricks 的实现就是完整答案。

1. **查 AppDB**：https://appdb.winehq.org 搜软件名，看版本评级（Platinum/Gold/Silver/Bronze/Garbage）、维护者、他人 workaround。
2. **查厂商专项文档**：`references/vendor-autodesk.md`、`vendor-adobe.md`、`vendor-dassault.md`、`vendor-originlab.md`。这四份已含官方立场、评级现状、已知 workaround、典型 bug。
3. **查版本矩阵**：`references/compatibility.md` 看该版本是否有已知回归。
4. **查 Wine Bug Tracker**：https://bugs.winehq.org 搜软件名。
5. **判断可行性**：官方明确不支持时（如 Autodesk 官方声明 Wine 不在支持范围），仍可尝试，但要告知用户无稳定性保证。

**厂商文档未覆盖目标产品时**（如同属达索的 SolidWorks）：四份 vendor 文档只覆盖 AutoCAD、Photoshop、CATIA、Origin。遇其它产品**只复用跨软件通用项**（虚拟桌面、UCRT 三件套、DLL 大小写、Wayland app_id、wine-nobus、内存上限）；**产品专属 workaround 不可套用**（如 CATIA 的 `ClientSideGraphics=N`）；专属结论必须回 AppDB / Bugzilla 现查。

### 阶段 1：备份、前置检查与环境搭建

#### 1.0 先备份（任何写 prefix 的操作之前）

本 skill 的脚本大多会**写入 prefix**（改注册表、装 DLL、建硬链接）。动手前先冷备关键文件，否则出问题无法回滚：

```bash
P=<prefix 路径>
ts=$(date +%Y%m%d-%H%M%S)
cp -a "$P/user.reg"   "$P/user.reg.bak-$ts"     # DLL override、注册表修改都在这
cp -a "$P/system.reg" "$P/system.reg.bak-$ts"   # prefix 架构、系统级设置
```

- **最小备份**：`user.reg` 就够回滚绝大多数 override 问题。
- **完整备份**：整个 prefix 目录（`cp -a "$P" "$P.bak-$ts"`），占空间大但可整体回退。
- **不要靠 `wineboot -u` 当回滚手段**——在定制 Wine 上它是破坏性的（见下）。
- 回滚方法、卸载流程、彻底重置的完整步骤见 `references/vendor-originlab.md`「回滚与卸载」一节。

#### 1.1 前置依赖检查

**不要假设工具已安装。** 必需项（缺则按发行版补装）：

```bash
# Debian/Ubuntu
sudo apt install wine winetricks cabextract curl
# Fedora
sudo dnf install wine winetricks cabextract curl
```

- `cabextract`：`install-ucrt-fwd.sh` 解 cab 用
- `curl`：下载微软 vc_redist 用
- `python3`：多个脚本解析注册表/日志用（通常自带）
- `unshare` / `systemd-run`：`wine-nobus.sh` 和内存上限用（util-linux / systemd 自带）
- **预检解包（可选）**：`msitools`、`innoextract`、`p7zip-full`。缺了 `analyze-installer.sh` 会降级
- `vulkaninfo` / `glxinfo`：诊断图形栈，可选（`vulkan-tools mesa-utils`）

**权限边界**：本 skill 的脚本都**不需要 root**。唯一例外是改 `/etc/security/limits.conf`（CATIA 句柄上限），应只对运行该软件的用户生效，不要用 `* -` 影响全局。

**32 位运行库**：跑 32 位程序需要 `libfreetype.so` 等库，`wine-env-probe.sh` 会检查并报出缺失。

#### 1.2 环境探测

```bash
scripts/wine-env-probe.sh --prefix <prefix路径> --exe <exe相对路径>
```

关键原则：
- **一应用一 prefix**。不同软件的 DLL/注册表互相污染会导致"一个 prefix 坏一片"。
- **`WINEARCH` 在 prefix 创建时确定且不可改**，用 `grep '#arch' <prefix>/system.reg` 验证。
- **Wine 不是沙盒**：prefix 内程序默认能通过 `Z:` 访问整个宿主文件系统。
- **定制 Wine prefix 上禁止 `wineboot -u`**。标准 Wine 上它是常规操作，但在 Neutron 等带 patched natives 的 prefix 上会 revert 掉 `dwrite`/`dcomp`/`dxcore`，图形栈退回原状、之前工作白费。详见 `references/vendor-originlab.md` §5.3.3。

### 阶段 2：按症状定位

用本表直接跳到对应处置，不必逐层试：

| 症状 | 先看 | 处置脚本 |
|---|---|---|
| 启动后内存暴涨、十几秒被 OOM 杀 | 缺 UCRT 转发器 / DLL 大小写 | `install-ucrt-fwd.sh`、`fix-dll-case.sh` |
| 完全打不开且无任何日志 | 脚本被 `set -e` 静默杀掉 / 陈旧 socket | `bash -x <启动器> 2>&1 \| tail -30` |
| 卡在"正在初始化"不动 | D-Bus 锁反转死锁 | `wine-nobus.sh` 包装 |
| 无最小化/最大化/关闭按钮 | 自绘标题栏依赖 DWM | 虚拟桌面（见下方） |
| 还原按钮要点很多次 | 虚拟桌面贴边、命中测试落标题栏 | `diag-window-click.sh`，缩小虚拟桌面 |
| 界面是英文 | wineserver 启动时 locale 非中文 | 重启 wineserver（关闭软件后） |
| 任务栏图标不对/分裂 | Wayland app_id 与 .desktop 不一致 | 统一三处（见下方） |
| 图形区黑屏/花屏 | Mesa 驱动被强制指定 / 落到 llvmpipe | 不设 `MESA_LOADER_DRIVER_OVERRIDE` |
| 卡死无响应 | 自旋 vs 锁等待 | `diag-thread-stack.sh` |

### 阶段 3：修复高频问题

**DLL override 两处配置别冲突**（最高频坑点）：

```bash
# 环境变量 WINEDLLOVERRIDES：推荐 n/b，分号分隔 DLL（Wine 也接受全词，首字母有效）
export WINEDLLOVERRIDES="mscoree=n;mshtml=b"

# 注册表（prefix/user.reg 的 [Software\\Wine\\DllOverrides]）：约定全词
"vcruntime140"="native,builtin"
```

同一 DLL 两处设不同策略会冲突：环境变量优先。

**虚拟桌面（自绘标题栏软件的必备解法）**：

AutoCAD、Origin 自绘标题栏，但三按钮依赖 Windows DWM 绘制非客户区，Wine 没有 DWM。用虚拟桌面让 Wine 扮演窗口管理器：

```bash
wine explorer /desktop=AppName,1792x1120 app.exe
```

**不要铺满屏幕**：贴边时鼠标落到边缘坐标会被命中测试判成标题栏，日志出现 `WM_SYSCOMMAND f012`（SC_MOVE，拖动）而非 `f120`（SC_RESTORE），表现为"还原要点很多次"。比屏幕小一圈（1792x1120 或 1600x1000）即可。

**Wayland 任务栏图标**：三处必须一致（都等于 .desktop 文件名）：

```text
Icon=neutron-origin-origin2025b
StartupWMClass=neutron-origin-origin2025b
Exec=env NEUTRON_WAYLAND_APP_ID=neutron-origin-origin2025b ...
```

改完重建缓存：`gtk-update-icon-cache -f ~/.local/share/icons/hicolor` 和 `update-desktop-database ~/.local/share/applications`。

**图形栈**：不要手动指定 `MESA_LOADER_DRIVER_OVERRIDE`。`radeon` 已从新 Mesa 移除，`iris` 不支持 AMD Cezanne/Vega。让 Mesa 自己选 `radeonsi`。明确禁软件渲染（llvmpipe 跑 3D 慢到不可用）。

**稳定性兜底**：

```bash
# D-Bus 锁反转死锁规避
scripts/wine-nobus.sh wine app.exe

# 内存上限（必须先探测 systemd 可用性，不能用应用退出码判断——
# OOM 时退出码也是非 0，会被误判后无保护重跑）
systemd-run --user --scope -p MemoryMax=5G -p MemorySwapMax=0 wine app.exe
```

### 阶段 4：生成启动器

为新软件生成完整启动器骨架（内含五层关卡的实现与注释）：

```bash
scripts/new-app-launcher.sh --name myapp --prefix ~/.wine-myapp \
    --exe "Program Files/Vendor/app.exe" --vdesk 1792x1120 \
    --mem-max 5G --out ~/.local/bin/myapp
```

### 阶段 5：验收（可执行清单，不是"看着像能用"）

**"能装"和"能用"是两回事。** 逐项打勾，任一项未达标就回到对应阶段返工：

| # | 检查项 | 量化判据 | 未达标回退到 |
|---|---|---|---|
| 1 | 依赖加载完整 | `diag-dll-load.sh` 的 `import_dll` 错误数 **= 0**；模块数 **≥ 100**（约 40 说明卡在依赖加载） | 阶段 1（UCRT + 大小写） |
| 2 | 内存稳定 | 启动后 RSS 平稳，**不出现每秒数百 MiB 线性增长**；峰值在软件合理范围 | 阶段 1 / 3 |
| 3 | 核心功能 | 实际完成一次代表性操作（建模 / 绘图 / 拟合 / 3D 渲染），**不是只看界面出来** | 阶段 2（图形栈） |
| 4 | 文件读写 | 保存 → 关闭 → 重新打开，内容完整；导出目标格式成功 | 阶段 1（运行库） |
| 5 | 窗口行为 | 三按钮可点；最大化 ↔ 还原一次生效；无卡死 | 阶段 3（虚拟桌面） |
| 6 | 交互语言 | 界面为期望语言；中文不显示方框 | 阶段 3（locale） |
| 7 | 任务栏 | 图标正确、不与其它窗口混组 | 阶段 3（app_id） |
| 8 | 长期稳定 | 最小化再恢复、切多窗口、休眠唤醒后仍正常 | 阶段 5（兜底） |

**建立基线**：首次跑通后记录一组数字（模块数 / import_dll 错误数 / RSS 峰值 / Wine 版本），写进你自己的部署笔记。以后升级 Wine 或软件版本，拿新数字和基线比，退化立刻可见。

**验收不通过时的纪律**：不要连续试多个改动。一次只改一层，改完重跑第 1 项确认没有引入新问题，再往下走。

## 脚本速查

| 脚本 | 用途 | 关键参数 |
|---|---|---|
| `analyze-installer.sh` | 安装前预检：解包+依赖分析+风险报告 | `--file` `--out` `--keep` |
| `wine-env-probe.sh` | 环境探测与就绪检查 | `--prefix` `--exe` |
| `install-ucrt-fwd.sh` | 装 UCRT API-set 转发器 | `--prefix` `--dry-run` |
| `fix-dll-case.sh` | 补 DLL 大写名硬链接 | `--prefix` `--apply` `--extra` |
| `wine-nobus.sh` | 规避 D-Bus 锁反转死锁 | 直接包装 wine 命令 |
| `diag-dll-load.sh` | 统计 DLL 重复加载与缺失 | `--prefix` `--exe` `--timeout` |
| `diag-thread-stack.sh` | 卡死时抓线程等待点 | `--process` `--twice` |
| `diag-window-click.sh` | 抓窗口点击命中事件 | `--prefix` `--exe` `--vdesk <名字,WxH>` |
| `new-app-launcher.sh` | 生成新软件启动器 | `--name` `--prefix` `--exe` `--vdesk <WxH>` `--arch` |

注意 `--vdesk` 在两个脚本里格式不同：`diag-window-click.sh` 要 `<名字,WxH>`（如 `MyApp,1792x1120`），`new-app-launcher.sh` 只要 `<WxH>`（如 `1792x1120`）。

诊断脚本的判读规则写在各自脚本顶部注释和 `references/diagnostics.md` 里。

## 参考文档

| 文件 | 内容 | 何时加载 |
|---|---|---|
| `references/methodology.md` | Wine 通用方法论：构建选择、prefix 管理、winetricks、override 语法、图形栈、社区工具、安全边界 | 搭建环境、理解机制时 |
| `references/preflight.md` | 安装包预检：报告解读、依赖→处置对照、安装器类型、预检边界 | 拿到预检报告后 |
| `references/diagnostics.md` | 诊断手册：WINEDEBUG、错误码、死锁、崩溃、OOM、脚本静默退出、陈旧 socket、locale、D-Bus、窗口诊断 | 排查具体故障时 |
| `references/glossary.md` | 术语表：prefix/WINEARCH/WoW64/API set 转发器/DWM/命中测试/app_id/native vs builtin/llvmpipe/D-Bus 锁反转 | 遇到不认识的术语时 |
| `references/compatibility.md` | 版本矩阵：Wine 版本 × 软件版本 × 评级、已知回归版本、升级 Wine 检查步骤、环境快照 | 选版本、升级 Wine 前 |
| `references/vendor-autodesk.md` | Autodesk：官方立场、AppDB 评级、workaround、虚拟桌面实测 | 适配 AutoCAD/Revit/3ds Max 时 |
| `references/vendor-adobe.md` | Adobe：CC 安装器补丁、CS6 方案、登录页绕过 | 适配 Photoshop/Illustrator 时 |
| `references/vendor-dassault.md` | 达索 CATIA：句柄限制、OpenGL 认证弹窗、渲染闪烁。**SolidWorks 未包含**，仅可参考其中的通用项 | 适配 CATIA 时 |
| `references/vendor-originlab.md` | OriginLab 完整案例：OOM 根因链、修复三件套、诊断工具链、回滚与卸载 | 适配 Origin 或作为新软件模板时 |

## 关键原则

**执行边界**
1. **先查再动手**。AppDB 和 Wine Bug Tracker 往往已有现成答案，自己试错成本极高。
2. **官方明确不支持时如实告知**。Autodesk 官方声明 Wine 不在支持范围，能跑起来不等于有稳定性保证。
3. **沙箱不是桌面**。沙箱里可能跑不起被测程序，此时结论全部无效，要用宿主机交叉验证。

**脚本纪律**
4. **写 prefix 之前先备份**。`user.reg` 是所有 override 和注册表修改的载体，改坏了没有备份就只能重建 prefix。
5. **用 `set -uo pipefail` 而非 `set -e`**。`set -e` 下 `pgrep` 无匹配返回 1 会让脚本静默退出，表现为"应用打不开且无任何日志"。所有可能返回非零的命令要 `|| true` 或改写成 `if`。
6. **不要在启动器里调 `wineserver -k`**。它会杀掉该 prefix 下所有进程（包括刚启动的程序），并可能留下陈旧 socket。

**验证纪律**
7. **每一层独立验证**。VC++ 转发器、大小写、override 是三个独立检查点，缺一都会重现症状。一次只改一层，改完重跑验收第 1 项。
8. **判断成败看模块数和进程状态，不要只看错误数**。wineserver 多进程写同一日志，总错误数会被服务进程噪音误导。

**知识可信度**
9. **区分来源等级**。references/ 里的论断用【官方】【AppDB】【社区】【本项目实测】标注——【官方】可直接依赖；【社区】和【本项目实测】是"可尝试的配方"而非保证，跨软件复用时尤其要谨慎。
10. **产品专属 workaround 不可跨产品套用**。vendor 文档只覆盖 4 个产品，遇其它产品只复用通用项，专属结论回 AppDB 现查。
