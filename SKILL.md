---
name: wine-pro-app-adapter
description: 在 Linux 上用 Wine 安装、适配和排查 Windows 专业软件（Autodesk AutoCAD、Adobe Photoshop/Audition/Premiere/After Effects、Dassault CATIA、OriginLab Origin 等 CAD/CAE/科学计算/创意类软件）。当用户要把 Windows 专业软件装到 Linux、排查 Wine 启动失败/OOM 内存暴涨/DLL 缺失/窗口缺少最小化最大化关闭按钮/还原按钮点击无效/界面变英文(locale)/任务栏图标不对(app_id)/卡在"正在初始化"/黑屏花屏、或需要为新软件生成 Wine 启动器时使用。涵盖 prefix 管理、winetricks、VC++/UCRT 运行库修复、DLL override 配置、虚拟桌面、WoW64、Wayland/X11 图形栈、D-Bus 死锁规避、安装包预检与系统化诊断，附 AppDB 评级与版本矩阵；也覆盖 Neutron/mudhut 的 Adobe CC 离线安装路径。Do NOT use for software with a native Linux build, for Steam/Proton gaming (use Proton directly), for pure Windows-side troubleshooting, or for generic Linux system administration unrelated to Wine.
license: MIT
compatibility: Requires Linux with Wine (tested on Neutron Wine 11.10-240; pin with `neutron runtime list`, beta channel moves fast; Wayland/AMD + NVIDIA DXVK). Needs bash 4+, python3, cabextract, curl for the UCRT installer. Network access required to download Microsoft vc_redist. No Windows license or VM needed.
metadata:
  author: TPoemr
  version: "2.10.0"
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

### 阶段 -0：建 run-dir，按产物推进（2.6 唯一入口）

```bash
scripts/route.sh --app "<软件名>" --installer <安装包> --prefix <prefix路径>
```

只读 + 建 run-dir，打印唯一 `== NEXT ==`：**gate → plan → apply → verify → deliver → evolve**。
每步写 `run-dir/*.json`，下一步只认产物；三态/自主性见 `references/agent-protocol.md`。
禁止跳 `gate.json` 直接安装，或没跑 `verify-app.sh` 就宣布成功。

### 阶段 -1：先查案例库

先读 `references/cases/README.md`。有同软件/同症状的 case，按它的 environment 和 known gotchas 走；没有就走下面的五层通用流程，成功后用 `scripts/new-case.sh` 建 case，并跑 `scripts/case-index.py` 的 `--write` 更新索引。

### 阶段 0：先解剖，再查，再动手

**第 0 步：环境闸门（5 分钟）。** 先确认这台机**装得上**。任一项不过就停下如实告知，**不要用反复试错代替判定**：

```bash
scripts/gate.sh --prefix <prefix路径> --installer <安装包> --run-dir <run-dir>
#   一次判定 Wine/prefix/文件系统/空间/32 位/挂载漂移/GPU；写 gate.json
#   退出码 0=go  1=no-go（停下）  3=undetermined（问人，不要替人拍板）
scripts/probe-32bit.sh --wine <wine路径> --prefix <prefix路径>
#   0=可运行 1=报错 2=挂死 3=无法判定(该 prefix 缺 syswow64)
df -T "$HOME"   # prefix 用 ext4；ntfs3 官方不支持/不推荐，见 vendor-adobe §6.5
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

**把预检变成可执行计划（2.6）：**

```bash
scripts/plan.sh --run-dir <run-dir> --app "<名称>" --installer <包> --prefix <P>
#   预检 + 案例匹配 + 资料检索 → plan.json（步骤/人工项/阻断/建议补丁）
scripts/apply-plan.sh --plan <run-dir>/plan.json --prefix <P>   # 默认 dry-run
#   确认后加 --apply --yes：先备份 user.reg/system.reg，fingerprint 幂等，blocker 拒绝
```

**第 2 步：查资料。** 关键修复大多已有现成答案，别自己硬试：

1. **AppDB**（https://appdb.winehq.org）：评级（Platinum→Garbage）、维护者、他人 workaround。
2. **厂商专项**：`references/` 下四份 vendor 文档 —— 官方立场、评级现状、已知 workaround、典型 bug。
3. **版本矩阵** `references/compatibility.md` 查已知回归；**Bug Tracker**（https://bugs.winehq.org）搜软件名。
4. **可行性判断**：官方明确不支持（如 Autodesk 声明 Wine 不在支持范围）仍可尝试，但要如实告知无稳定性保证。
5. **上游变化**：用 Neutron/Mud Hut 时先跑 `scripts/upstream-check.sh`（12h 缓存，只读）；`route`/`plan` 会读缓存提示漂移，漂移时按输出重读章节、重跑 case。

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
- **禁的是“手工” `wineboot -u`**；Neutron 的 `neutron prefix provision` 内部自己管理 wineboot 与版本戳，是受支持的路径。不要因为这条原则而跳过 provision。
- **Neutron 上建/升级 prefix 走它自己的 CLI**：`neutron prefix create`（beta.47+）、`neutron prefix provision`、`neutron update`（会迁移 prefix）。不要 `wineboot -u`，也别在手搓 prefix 后叠加 UCRT/DLL 脚本；见 `tool-choice` §Neutron。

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

**虚拟桌面**（标准 Wine/旧定制 Wine 上自绘标题栏软件的常用解法）：`wine explorer /desktop=AppName,1792x1120 app.exe`。★ 尺寸要比屏幕小一圈 —— 贴边时鼠标落在边缘会被命中测试判成标题栏（日志 `WM_SYSCOMMAND f012` 而非 `f120`），表现为"还原要点很多次"。详见 `diagnostics` §13。
★ **新版 Neutron 的 Wayland 驱动可能已经给出真标题栏**：AutoCAD 2026 实测直接启动就有三按钮，不需要 vdesk；先看实际窗口，再决定是否套 vdesk，不要无条件套用。

**Wayland 任务栏图标**：`Icon=`、`StartupWMClass=`、`NEUTRON_WAYLAND_APP_ID` 三处必须都等于 `.desktop` 文件名；改完跑 `gtk-update-icon-cache -f ~/.local/share/icons/hicolor` + `update-desktop-database ~/.local/share/applications`。

**图形栈**：不要手动指定 `MESA_LOADER_DRIVER_OVERRIDE`，让 Mesa 自选 `radeonsi`；明确禁 llvmpipe（跑 3D 慢到不可用）。详见 `methodology` §5。

**稳定性兜底**：

```bash
scripts/wine-nobus.sh wine app.exe      # D-Bus 锁反转死锁规避
systemd-run --user --scope -p MemoryMax=5G -p MemorySwapMax=0 wine app.exe
```

内存上限**必须先探测 systemd 可用性**，不能用应用退出码判断 —— OOM 时退出码也非 0，会被误判后无保护重跑。

### 阶段 4：交付（启动器 + .desktop + 图标）

```bash
scripts/deliver.sh --run-dir <run-dir> --app "<名称>" --prefix <P> \
    --exe "Program Files/Vendor/app.exe" --app-id my-app [--icon app.png] --yes
#   默认 dry-run；生成启动器 + .desktop + 图标缓存，写 deliver.json；--skip 留痕放弃
```


### 阶段 5：验收（先自动，再人工）

```bash
scripts/verify-app.sh --prefix <P> --exe <exe> --run-dir <run-dir>   # 写 baseline.json
#   auto项: import_dll=0 / 模块数≥80 / RSS / 进程 / 窗口 / app_id / 退出码
#   0=auto-pass 1=fail 3=partial（skipped≠通过）；--auto-fix 仅第 1 层、≤3 轮
scripts/evolve.sh --run-dir <run-dir> --app "<名称>" --slug <slug> --status <working|partial|broken|blocked>
#   沉淀 case（含失败/止损）+ 索引 + eval + 门禁；绝不自动 commit/push
```

人工项（核心功能/保存导出/三按钮/语言/任务栏）按 `references/acceptance.md` 确认；
Neutron prefix 额外跑 `neutron doctor --prefix <P>`（`--json` 可并入 baseline），再按 acceptance 验收。
自动项明显误判时，可用 `verify-app.sh --manual-evidence <文件> --accept-auto-fail`：它只把 `auto-fail` 降为 `partial`、保留 `failed_layers`，绝不能改成 `working`。
看不到界面时只报日志可量化项，别假装看过（`vendor-adobe` §6.7）。

## 脚本速查

完整表见 `references/scripts.md`；判读规则见脚本顶部注释和 `references/diagnostics.md`。
流程类用 `route.sh` / `gate.sh` / `plan.sh` / `apply-plan.sh` / `verify-app.sh` / `evolve.sh` / `upstream-check.sh`；支持矩阵与基线证据用 `support-matrix.py`；
处置类用 `install-ucrt-fwd.sh` / `fix-dll-case.sh` / `patch.sh` / `diag-*` / `wine-nobus.sh`。

## 参考文档

- 方法论：`methodology` / `diagnostics` / `preflight` / `glossary` / `compatibility`
- 流程与补丁：`agent-protocol` / `patching`
- 社区高频问题：`community-issues`
- 验收与脚本：`acceptance` / `scripts`
- 选型与进化：`tool-choice` / `evolution`
- 厂商：`vendor-autodesk` / `vendor-adobe` / `vendor-dassault` / `vendor-originlab`
- 实测案例库：`cases/README.md`（先查这里）

## 关键原则

1. 先查 AppDB/Bug Tracker 和 `cases/`，再动手；官方明确不支持时如实告知，不承诺稳定性。
2. 写 prefix 前备份 `user.reg`；定制 Wine prefix **禁止 `wineboot -u`**（Neutron 上升级走 `neutron update`，建 prefix 走 `neutron prefix create`）。
3. 用 `set -uo pipefail`，不要 `set -e`；脚本不需要 root，**winetricks 也不要 sudo**。
4. 看不到界面时只报日志量化项；视觉项请用户确认。

详细原则（来源分级、产品专属 workaround 不跨用、验收纪律）见 `references/principles.md`。
