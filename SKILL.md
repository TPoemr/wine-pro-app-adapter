---
name: wine-pro-app-adapter
description: 在 Linux 上用 Wine 安装、适配和排查 Windows 专业软件（Autodesk AutoCAD、Adobe Photoshop、Dassault CATIA/SolidWorks、OriginLab Origin 等 CAD/CAE/科学计算/创意类软件）。当用户要把 Windows 专业软件装到 Linux、排查 Wine 启动失败/OOM 内存暴涨/DLL 缺失/窗口缺少最小化最大化关闭按钮/还原按钮点击无效/界面变英文/任务栏图标不对/卡在"正在初始化"/黑屏花屏、或需要为新软件生成 Wine 启动器时使用。涵盖 prefix 管理、VC++/UCRT 运行库修复、DLL override 配置、虚拟桌面、Wayland/X11 图形栈、D-Bus 死锁规避与系统化诊断。
agent_created: true
---

# Wine 专业软件适配

## 概述

专业 Windows 软件（AutoCAD、Photoshop、CATIA、Origin 等）没有 Linux 原生版，厂商也不为 Wine 做适配。它们的适配路径高度同构：**用 Wine 跑 Windows 版，再逐层补上 Wine 缺失的 Windows 语义**。

本 skill 把这条路拆成五层关卡，并提供配套的可执行脚本与厂商专项知识。核心判断：**90% 的功夫不在"让程序启动"，而在补齐 DLL 转发、DWM 窗口语义、D-Bus 交互这些 Windows 隐式依赖。**

## 五层适配关卡

按顺序排查，多数问题会在某一层定位到：

| 层 | 补什么 | 典型症状 | 详见 |
|---|---|---|---|
| 1 · prefix 与运行库 | 独立 prefix、VC++/UCRT 转发器、DLL override | OOM 内存暴涨、DLL 缺失、启动即退 | `references/methodology.md` |
| 2 · 图形栈 | EGL/Mesa 驱动选择、渲染后端 | 黑屏、花屏、3D 不可用 | `references/methodology.md` |
| 3 · 窗口与 DWM | 虚拟桌面、三按钮命中 | 无最小化/最大化/关闭、还原要点很多次 | `references/vendor-*.md` |
| 4 · 会话与输入 | Wayland app_id、locale | 界面英文、任务栏图标分裂 | `references/diagnostics.md` |
| 5 · 稳定性兜底 | D-Bus 死锁规避、内存上限 | 永远卡在"正在初始化"、拖垮桌面 | `references/diagnostics.md` |

## 工作流

### 阶段 0：先查再动手（不要跳过）

**动手实验之前先查资料。** 本项目多个关键修复直接来自 Wine 官方 bug tracker，winetricks 的实现就是完整答案。

1. **查 AppDB**：https://appdb.winehq.org 搜软件名，看版本评级（Platinum/Gold/Silver/Bronze/Garbage）、维护者、他人 workaround。
2. **查厂商专项文档**：`references/vendor-autodesk.md`、`vendor-adobe.md`、`vendor-dassault.md`、`vendor-originlab.md`。这四份已含官方立场、评级现状、已知 workaround、典型 bug。
3. **查 Wine Bug Tracker**：https://bugs.winehq.org 搜软件名。
4. **判断可行性**：官方明确不支持时（如 Autodesk 官方声明 Wine 不在支持范围），仍可尝试，但要告知用户无稳定性保证。

**厂商文档未覆盖目标产品时的处理**（如同属达索的 SolidWorks）：四份 vendor 文档只覆盖 AutoCAD、Photoshop、CATIA、Origin。遇到其它产品时：

- **只复用跨软件通用项**：虚拟桌面、UCRT 三件套、DLL 大小写、Wayland app_id、wine-nobus、内存上限——这些对所有软件都适用。
- **不要套用产品专属 workaround**：如 CATIA 的 `ClientSideGraphics=N`、Windows ME 降级、句柄上限，只对 CATIA 有效，套到别的产品上可能适得其反。
- **产品专属结论必须现查**：回 AppDB 和 Bugzilla 搜该产品的实际报告，不要从相邻产品推断。

### 阶段 1：搭建环境

```bash
# 探测环境是否就绪（wine 二进制、prefix、32 位库、会话类型）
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

**DLL override 两套语法不可混用**（最高频坑点）：

```bash
# 环境变量：单字符 n/b，逗号分隔顺序，分号分隔 DLL，空值禁用
export WINEDLLOVERRIDES="mscoree=n,mshtml=b"

# 注册表（prefix/user.reg 的 [Software\\Wine\\DllOverrides]）：全单词
"vcruntime140"="native,builtin"
```

把 `native,builtin` 写进环境变量，或把 `n,b` 写进注册表，都会导致异常行为。

**虚拟桌面（自绘标题栏软件的必备解法）**：

AutoCAD、Origin 这类软件自己画标题栏，但最小化/最大化/关闭三按钮依赖 Windows DWM 绘制非客户区。Wine 没有 DWM 合成器，所以画不出来。用 Wine 虚拟桌面让 Wine 自己扮演窗口管理器：

```bash
wine explorer /desktop=AppName,1792x1120 app.exe
```

**尺寸不要铺满屏幕**。设为 1920x1200 在 2560x1600 屏幕上右边缘贴边时，鼠标落到 Wine 坐标 x=1919 会被命中测试判成标题栏，日志出现 `WM_SYSCOMMAND f012`（SC_MOVE+HTCAPTION，只是拖动）而非 `WM_SYSCOMMAND f120`（SC_RESTORE），要点很多次才碰上一次。比屏幕小一圈（1792x1120 或 1600x1000）即可一次命中。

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

### 阶段 5：验证

**"能安装"和"能用"是两回事。** 依次验证：

1. 模块加载数正常（`diag-dll-load.sh` 看 import_dll 错误应为 0）
2. 核心功能可用（建模/绘图/拟合/3D）
3. 保存与导出文件正常
4. 窗口行为正常（三按钮、还原、最大化）
5. 长期稳定（休眠唤醒、多窗口、更新后不炸）

## 脚本速查

| 脚本 | 用途 | 关键参数 |
|---|---|---|
| `wine-env-probe.sh` | 环境探测与就绪检查 | `--prefix` `--exe` |
| `install-ucrt-fwd.sh` | 装 UCRT API-set 转发器 | `--prefix` `--dry-run` |
| `fix-dll-case.sh` | 补 DLL 大写名硬链接 | `--prefix` `--apply` `--extra` |
| `wine-nobus.sh` | 规避 D-Bus 锁反转死锁 | 直接包装 wine 命令 |
| `diag-dll-load.sh` | 统计 DLL 重复加载与缺失 | `--prefix` `--exe` `--timeout` |
| `diag-thread-stack.sh` | 卡死时抓线程等待点 | `--process` `--twice` |
| `diag-window-click.sh` | 抓窗口点击命中事件 | `--prefix` `--exe` `--vdesk <名字,WxH>` |
| `new-app-launcher.sh` | 生成新软件启动器 | `--name` `--prefix` `--exe` `--vdesk <WxH>` `--arch` |

注意 `--vdesk` 在两个脚本里格式不同：`diag-window-click.sh` 要 `<名字,WxH>`（如 `MyApp,1792x1120`），`new-app-launcher.sh` 只要 `<WxH>`（如 `1792x1120`）。

诊断脚本的判读规则写在各自脚本的顶部注释和 `references/diagnostics.md` 里。

## 参考文档

| 文件 | 内容 | 何时加载 |
|---|---|---|
| `references/methodology.md` | Wine 通用方法论：构建选择、prefix 管理、winetricks、override 语法、图形栈、社区工具、安全边界 | 搭建环境、理解机制时 |
| `references/diagnostics.md` | 诊断手册：WINEDEBUG、错误码、死锁、崩溃、OOM、脚本静默退出、陈旧 socket、locale、D-Bus | 排查具体故障时 |
| `references/vendor-autodesk.md` | Autodesk：官方立场、AppDB 评级、workaround、虚拟桌面实测 | 适配 AutoCAD/Revit/3ds Max 时 |
| `references/vendor-adobe.md` | Adobe：CC 安装器补丁、CS6 方案、登录页绕过 | 适配 Photoshop/Illustrator 时 |
| `references/vendor-dassault.md` | 达索 CATIA：句柄限制、OpenGL 认证弹窗、渲染闪烁。**SolidWorks 未包含**，仅可参考其中的通用项 | 适配 CATIA 时 |
| `references/vendor-originlab.md` | OriginLab 完整案例：OOM 根因链、修复三件套、诊断工具链 | 适配 Origin 或作为新软件模板时 |

## 关键原则

1. **先查再动手**。AppDB 和 Wine Bug Tracker 往往已有现成答案，自己试错成本极高。
2. **区分"能装"和"能用"**。安装器跑完只是第一步，功能完整和长期稳定是另外两步。
3. **每一层独立验证**。VC++ 转发器、大小写、override 是三个独立检查点，缺一都会重现症状。
4. **沙箱不是桌面**。AI 在沙箱里可能根本跑不起被测程序，此时在沙箱里得出的结论全部无效，要用宿主机交叉验证。
5. **判断成败看模块数和进程状态，不要只看错误数**。wineserver 多进程写同一日志，总错误数会被服务进程噪音误导。
6. **不要在启动器里调 `wineserver -k`**。它会杀掉该 prefix 下所有进程（包括刚启动的程序），并可能留下陈旧 socket。
7. **用 `set -uo pipefail` 而非 `set -e`**。`set -e` 下 `pgrep` 无匹配返回 1 会让脚本静默退出，表现为"应用打不开且无任何日志"。所有可能返回非零的命令要 `|| true` 或改写成 `if`。
8. **官方明确不支持时如实告知**。Autodesk 官方声明 Wine 不在支持范围，能跑起来不等于有稳定性保证。
9. **区分来源可信度**。references/ 里的论断用【官方】【AppDB】【社区】【本项目实测】标注——【官方】可直接依赖，【社区】和【本项目实测】是"可尝试的配方"而非保证，跨软件复用时尤其要谨慎。
