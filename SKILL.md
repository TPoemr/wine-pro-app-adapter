---
name: wine-pro-app-adapter
description: 在 Linux 上用 Wine 安装、适配和排查 Windows 专业软件（Autodesk AutoCAD、Adobe Photoshop、Dassault CATIA、OriginLab Origin 等 CAD/CAE/科学计算/创意类软件）。当用户要把 Windows 专业软件装到 Linux、排查 Wine 启动失败/OOM 内存暴涨/DLL 缺失/窗口缺少最小化最大化关闭按钮/还原按钮点击无效/界面变英文(locale)/任务栏图标不对(app_id)/卡在"正在初始化"/黑屏花屏、或需要为新软件生成 Wine 启动器时使用。涵盖 prefix 管理、winetricks、VC++/UCRT 运行库修复、DLL override 配置、虚拟桌面、WoW64、Wayland/X11 图形栈、D-Bus 死锁规避、安装包预检与系统化诊断，附 AppDB 评级与版本矩阵。Do NOT use for software with a native Linux build, for Steam/Proton gaming (use Proton directly), for pure Windows-side troubleshooting, or for generic Linux system administration unrelated to Wine.
license: MIT
compatibility: Requires Linux with Wine (tested on Neutron Wine 11.10-240, Wayland/AMD). Needs bash 4+, python3, cabextract, curl for the UCRT installer. Network access required to download Microsoft vc_redist. No Windows license or VM needed.
metadata:
  author: TPoemr
  version: "2.4.0"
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

**第 0 步：环境闸门（5 分钟）。** 先确认这台机**装得上**。任一项不过就停下如实告知，**不要用反复试错代替判定**：

```bash
scripts/wine-env-probe.sh --prefix <prefix路径>     # 就绪/未就绪 + 32 位实跑判决
scripts/probe-32bit.sh --wine <wine路径> --prefix <prefix路径>
#   退出码 0=可运行  1=报错  2=挂死  3=无法判定(该 prefix 缺 syswow64)
df -T "$HOME"                                        # 类型要对（ntfs3 放不了 prefix），见 vendor-adobe §6.5
```

- **直接跑 32 位安装器**（CC `Set-up.exe`、旧 InstallShield）**且实跑退出码 1/2** → **阻断**，别补 `syswow64`。
- ★ **退出码 3 ≠ 不可用**（该 prefix 缺 `syswow64`）；32 位**只看实跑**（`methodology` §1.3.1）；★ **绕开引导器则不需要 32 位**（mudhut `offline`/`download` 走 HDPIM）—— 见 `vendor-adobe` §6.3/§6.4。
- **`wineboot -i` 建新 prefix 卡住、旧 prefix 却能跑** → 别重建，走「克隆基线 prefix」（`methodology` §1.4）。
- **零日志挂死先分类**：wineserver 层 / 32 位 loader 层 / prefix 创建层（`methodology` §1.3.2）。分错类会白试一整晚。

**第 1 步：解剖安装包。** 失败原因大多写在 PE 导入表里，装之前看一眼能避开大部分瞎试：

```bash
scripts/analyze-installer.sh --file <安装包> --out report.md
```

输出：哪一层会出问题、该预装什么、建议安装顺序；解读见 `references/preflight.md`。

**第 2 步：查资料。** 关键修复大多已有现成答案，别自己硬试：

1. **AppDB**（https://appdb.winehq.org）：评级（Platinum→Garbage）、维护者、他人 workaround。
2. **厂商专项**：`references/` 下四份 vendor 文档 —— 官方立场、评级现状、已知 workaround、典型 bug。
3. **版本矩阵** `references/compatibility.md` 查已知回归；**Bug Tracker**（https://bugs.winehq.org）搜软件名。
4. **可行性判断**：官方明确不支持（如 Autodesk 声明 Wine 不在支持范围）仍可尝试，但要如实告知无稳定性保证。

**厂商文档未覆盖的产品**（如同属达索的 SolidWorks）：只复用跨软件通用项（虚拟桌面、UCRT 三件套、DLL 大小写、Wayland app_id、wine-nobus、内存上限）；**产品专属 workaround 不可套用**（如 CATIA 的 `ClientSideGraphics=N`），专属结论回 AppDB / Bugzilla 现查。

### 阶段 1：备份、前置检查与环境搭建

#### 1.0 先备份（任何写 prefix 的操作之前）

本 skill 的脚本大多会**写入 prefix**（改注册表、装 DLL、建硬链接）。动手前先冷备关键文件：

```bash
P=<prefix 路径>; ts=$(date +%Y%m%d-%H%M%S)
cp -a "$P/user.reg" "$P/user.reg.bak-$ts"; cp -a "$P/system.reg" "$P/system.reg.bak-$ts"
```

- **最小备份**：`user.reg`（DLL override 与注册表修改都在这）。
- **完整备份**：整目录 `cp -a "$P" "$P.bak-$ts"`，占空间但可整体回退。
- **不要拿 `wineboot -u` 当回滚手段** —— 在定制 Wine 上它是破坏性的（见下）。回滚/卸载/彻底重置见 `references/vendor-originlab.md`「回滚与卸载」。

#### 1.1 前置依赖检查

**不要假设工具已安装。** 必需：`wine`、`winetricks`、`cabextract`（解 cab）、`curl`（下 vc_redist）、`python3`、`unshare`/`systemd-run`。可选：`msitools`/`innoextract`/`p7zip-full`（缺了 `analyze-installer.sh` 降级）、`vulkan-tools`/`mesa-utils`（图形诊断）。

**权限边界**：脚本都**不需要 root**。唯一例外是改 `/etc/security/limits.conf`（CATIA 句柄上限），只对运行该软件的用户生效，不要用 `* -` 影响全局。

**32 位运行库**：`wine-env-probe.sh` 会检查 `libfreetype.so` 等 32 位库；能不能跑用 `probe-32bit.sh` 实测（§1.3.1）。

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
| 安装器或 `wineboot` 零日志卡住、新 prefix 建不出来 | 32 位 loader 层 / wineserver 层 | `probe-32bit.sh` 先分类（`methodology` §1.3.2），再按 §1.4 克隆兜底 |
| 卡在"正在初始化"不动 | D-Bus 锁反转死锁 | `wine-nobus.sh` 包装 |
| 无最小化/最大化/关闭按钮 | 自绘标题栏依赖 DWM | 虚拟桌面（见下方） |
| 还原按钮要点很多次 | 虚拟桌面贴边、命中测试落标题栏 | `diag-window-click.sh`，缩小虚拟桌面 |
| 界面是英文 | wineserver 启动时 locale 非中文 | 重启 wineserver（关闭软件后） |
| 任务栏图标不对/分裂 | Wayland app_id 与 .desktop 不一致 | 统一三处（见下方） |
| 图形区黑屏/花屏 | Mesa 驱动被强制指定 / 落到 llvmpipe | 不设 `MESA_LOADER_DRIVER_OVERRIDE` |
| 卡死无响应 | 自旋 vs 锁等待 | `diag-thread-stack.sh` |

### 阶段 3：修复高频问题

**DLL override 两处配置别冲突**（最高频坑点）：环境变量 `WINEDLLOVERRIDES` 用 `n/b` 缩写（`"mscoree=n;mshtml=b"`），注册表 `[Software\\Wine\\DllOverrides]` 用全词（`"vcruntime140"="native,builtin"`）；冲突时**环境变量优先**。语法见 `methodology` §4。

**虚拟桌面**（自绘标题栏软件的必备解法）：`wine explorer /desktop=AppName,1792x1120 app.exe`。★ 尺寸要比屏幕小一圈 —— 贴边时鼠标落在边缘会被命中测试判成标题栏（日志 `WM_SYSCOMMAND f012` 而非 `f120`），表现为"还原要点很多次"。详见 `diagnostics` §13。

**Wayland 任务栏图标**：`Icon=`、`StartupWMClass=`、`NEUTRON_WAYLAND_APP_ID` 三处必须都等于 `.desktop` 文件名；改完跑 `gtk-update-icon-cache -f ~/.local/share/icons/hicolor` + `update-desktop-database ~/.local/share/applications`。

**图形栈**：不要手动指定 `MESA_LOADER_DRIVER_OVERRIDE`，让 Mesa 自选 `radeonsi`；明确禁 llvmpipe（跑 3D 慢到不可用）。详见 `methodology` §5。

**稳定性兜底**：

```bash
scripts/wine-nobus.sh wine app.exe      # D-Bus 锁反转死锁规避
systemd-run --user --scope -p MemoryMax=5G -p MemorySwapMax=0 wine app.exe
```

内存上限**必须先探测 systemd 可用性**，不能用应用退出码判断 —— OOM 时退出码也非 0，会被误判后无保护重跑。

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

**建立基线**：首次跑通后记下模块数 / `import_dll` 错误数 / RSS 峰值 / Wine 版本；升级后拿新数字对比，退化立刻可见。

**验收纪律**：不要连续试多个改动。一次只改一层，改完重跑第 1 项确认没引入新问题，再往下走。**看不到界面时**只报日志可量化项，视觉项请用户确认，别假装看过（`vendor-adobe` §6.7）。

## 脚本速查

| 脚本 | 用途 | 关键参数 |
|---|---|---|
| `analyze-installer.sh` | 安装前预检：解包+依赖分析+风险报告 | `--file` `--out` `--keep` |
| `wine-env-probe.sh` | 环境探测与就绪检查（含 32 位实跑判决） | `--prefix` `--exe` |
| `probe-32bit.sh` | 32 位能力实跑探针（唯一可信判据） | `--wine` `--prefix` `--timeout` |
| `install-ucrt-fwd.sh` | 装 UCRT API-set 转发器 | `--prefix` `--dry-run` |
| `fix-dll-case.sh` | 补 DLL 大写名硬链接 | `--prefix` `--apply` `--extra` |
| `wine-nobus.sh` | 规避 D-Bus 锁反转死锁 | 直接包装 wine 命令 |
| `diag-dll-load.sh` | 统计 DLL 重复加载与缺失 | `--prefix` `--exe` `--timeout` |
| `diag-thread-stack.sh` | 卡死时抓线程等待点 | `--process` `--twice` |
| `diag-window-click.sh` | 抓窗口点击命中事件 | `--prefix` `--exe` `--vdesk <名字,WxH>` |
| `new-app-launcher.sh` | 生成新软件启动器 | `--name` `--prefix` `--exe` `--vdesk <WxH>` `--arch` |

注意 `--vdesk` 格式不同：`diag-window-click.sh` 要 `<名字,WxH>`，`new-app-launcher.sh` 只要 `<WxH>`。

诊断脚本的判读规则写在各自脚本顶部注释和 `references/diagnostics.md` 里。

## 参考文档

| 文件 | 内容 | 何时加载 |
|---|---|---|
| `references/methodology.md` | Wine 通用方法论：构建选择、prefix 管理、winetricks、override 语法、图形栈、社区工具、安全边界 | 搭建环境、理解机制时 |
| `references/preflight.md` | 安装包预检：报告解读、依赖→处置对照、安装器类型、预检边界 | 拿到预检报告后 |
| `references/diagnostics.md` | 诊断手册：WINEDEBUG、错误码、死锁、崩溃、OOM、静默退出、陈旧 socket、`pgrep -f` 自匹配、locale、D-Bus、窗口 | 排查具体故障时 |
| `references/glossary.md` | 术语表：prefix/WINEARCH/WoW64/API set/DWM/命中测试/app_id/native vs builtin/llvmpipe/D-Bus 锁反转 | 遇到不认识的术语时 |
| `references/compatibility.md` | 版本矩阵：Wine × 软件 × 评级、已知回归版本、升级检查步骤、环境快照 | 选版本、升级 Wine 前 |
| `references/vendor-autodesk.md` | Autodesk：官方立场、AppDB 评级、workaround、虚拟桌面实测 | 适配 AutoCAD/Revit/3ds Max 时 |
| `references/vendor-adobe.md` | Adobe：离线包结构、**mudhut 安装全流程**、32 位判读纠正、`.desktop`/XDG 陷阱、无截图验收、CS6 方案 | 适配 Photoshop/Audition 时 |
| `references/vendor-dassault.md` | 达索 CATIA：句柄限制、OpenGL 认证弹窗、渲染闪烁。**SolidWorks 未包含**，仅可用通用项 | 适配 CATIA 时 |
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
9. **区分来源等级**。【官方】可直接依赖；【社区】【本项目实测】是"可尝试的配方"而非保证，跨软件复用尤其谨慎。
10. **产品专属 workaround 不可跨产品套用**。vendor 文档只覆盖 4 个产品，遇其它产品只复用通用项，专属结论回 AppDB 现查。
