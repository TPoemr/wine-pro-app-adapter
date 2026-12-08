# wine-pro-app-adapter

**Linux 上用 Wine 适配 Windows 专业软件的 AI Agent Skill**
A WorkBuddy Skill for adapting Windows professional software (CAD / CAE / creative suites) to Linux via Wine.

> 让 AutoCAD、Photoshop、CATIA、Origin 这类没有 Linux 原生版的专业软件，在 Linux 上真正"能用"而不仅仅是"能装"。
> Make AutoCAD, Photoshop, CATIA, Origin truly *usable* on Linux — not just installable.

---

## 为什么需要它 / Why

专业 Windows 软件的 Linux 适配有一条共同的规律：

**90% 的功夫不在"让程序启动"，而在补齐 Wine 缺失的 Windows 隐式依赖** —— DLL API-set 转发器、DWM 窗口语义、D-Bus 交互、locale 继承链、文件名大小写……

这些坑没有一份文档能讲全。本项目把一次完整的实战（Origin 2025b 从 **OOM 内存暴涨 10.4 GiB 修复到 533 MiB**、AutoCAD 2025 三按钮缺失、还原按钮点击无效等）的全部经验，沉淀成一个可直接被 AI Agent 加载使用的 Skill。

**实战修复战绩（Origin 2025b）：**

| 指标 | 修复前 | 修复后 |
|---|---|---|
| `import_dll` 错误数 | 13,175 | **0** |
| 加载模块数 | 40 | **116** |
| 内存峰值 RSS | 10.4 GiB（被 OOM 杀） | **533 MiB** |

---

## 核心理念：五层适配关卡

所有已知问题都能归到这五层之一。按顺序排查，多数问题会在某一层直接定位：

```
┌─────────────────────────────────────────────────────────┐
│ 5 · 稳定性兜底   D-Bus 死锁规避、systemd 内存上限          │
├─────────────────────────────────────────────────────────┤
│ 4 · 会话与输入   Wayland app_id、wineserver locale        │
├─────────────────────────────────────────────────────────┤
│ 3 · 窗口与 DWM   虚拟桌面补三按钮、命中测试坐标            │
├─────────────────────────────────────────────────────────┤
│ 2 · 图形栈       EGL/Mesa 自选驱动、禁软件渲染             │
├─────────────────────────────────────────────────────────┤
│ 1 · prefix 与运行库  VC++/UCRT 转发器、DLL override       │
└─────────────────────────────────────────────────────────┘
```

| 层 | 补什么 | 典型症状 |
|---|---|---|
| 1 | 独立 prefix、VC++/UCRT 转发器、DLL override | OOM 内存暴涨、DLL 缺失、启动即退 |
| 2 | EGL/Mesa 驱动选择、渲染后端 | 黑屏、花屏、3D 不可用 |
| 3 | 虚拟桌面、三按钮命中 | 无最小化/最大化/关闭、还原要点很多次 |
| 4 | Wayland app_id、locale | 界面英文、任务栏图标分裂 |
| 5 | D-Bus 死锁规避、内存上限 | 永远卡在"正在初始化"、拖垮桌面 |

---

## 快速开始 / Quick Start

### 作为 WorkBuddy Skill 安装

```bash
# 方式一：解压 zip 到用户级 skill 目录
unzip wine-pro-app-adapter.zip -d ~/.workbuddy/skills/

# 方式二：直接克隆
git clone https://github.com/TPoemr/wine-pro-app-adapter.git \
    ~/.workbuddy/skills/wine-pro-app-adapter
```

安装后在 WorkBuddy 里直接说需求即可触发，例如：

- "帮我把 SolidWorks 装到 Linux 上"
- "Origin 启动就 OOM，内存涨到 10 个 G"
- "AutoCAD 窗口没有最小化关闭按钮"
- "Wine 程序永远卡在正在初始化"

### 对 AI Agent 的使用说明

Skill 的入口是 [`SKILL.md`](SKILL.md)，设计为渐进式加载：

1. **SKILL.md**（~180 行）——五层关卡、症状速查表、脚本清单。排查问题从这里开始。
2. **references/**——按需深入：
   - `methodology.md`：Wine 通用方法论（构建选择、prefix、winetricks、override 语法、图形栈）
   - `diagnostics.md`：症状 → 根因 → 处置诊断手册（12 类故障）
   - `vendor-*.md`：Autodesk / Adobe / Dassault / OriginLab 四家专项知识
3. **scripts/**——8 个可直接执行的通用化脚本，无需加载进上下文。

**给 Agent 的关键提示**：references/ 中的论断用【官方】【AppDB】【社区】【本项目实测】四级标注。【官方】可直接依赖；【社区】和【本项目实测】是"可尝试的配方"而非保证，跨软件复用时必须谨慎。

---

## 目录结构

```
wine-pro-app-adapter/
├── SKILL.md                        # Skill 入口：五层关卡 + 症状表 + 工作流
├── references/
│   ├── methodology.md              # Wine 通用方法论（777 行）
│   ├── diagnostics.md              # 故障诊断手册（1299 行）
│   ├── vendor-autodesk.md          # AutoCAD/Revit/3ds Max 专项
│   ├── vendor-adobe.md             # Photoshop/Illustrator 专项
│   ├── vendor-dassault.md          # CATIA 专项（SolidWorks 见文档内说明）
│   └── vendor-originlab.md         # Origin 完整实战案例（775 行，最佳模板）
└── scripts/
    ├── wine-env-probe.sh           # 环境探测与就绪检查
    ├── install-ucrt-fwd.sh         # 安装 UCRT API-set 转发器（OOM 根治）
    ├── fix-dll-case.sh             # 补 DLL 大写名硬链接（ext4 大小写坑）
    ├── wine-nobus.sh               # 规避 D-Bus 锁反转死锁
    ├── diag-dll-load.sh            # 统计 DLL 重复加载与缺失
    ├── diag-thread-stack.sh        # 卡死时抓 /proc 线程等待点（无需 ptrace）
    ├── diag-window-click.sh        # 抓窗口点击命中事件（还原按钮问题）
    └── new-app-launcher.sh         # 为新软件生成完整启动器骨架
```

### 脚本速查

| 脚本 | 用途 | 典型用法 |
|---|---|---|
| `wine-env-probe.sh` | 探测 wine 二进制、prefix 架构、32 位库、会话类型，输出就绪结论 | `--prefix <path> --exe <path>` |
| `install-ucrt-fwd.sh` | 从微软官方 vc_redist 提取 API-set 转发器装入 prefix 并写 override | `--prefix <path> [--dry-run]` |
| `fix-dll-case.sh` | 为小写 DLL 建大写名硬链接（不占空间、内容一致） | `--prefix <path> --apply` |
| `wine-nobus.sh` | 用用户命名空间遮住 `/run/dbus`，规避 mountmgr 与 udisks2 的锁反转死锁 | `wine-nobus.sh wine app.exe` |
| `diag-dll-load.sh` | `WINEDEBUG=+loaddll` 统计：重复加载的 DLL、import_dll 缺失 TOP、加载时间线 | `--prefix --exe --timeout 40` |
| `diag-thread-stack.sh` | 卡死时抓每个线程的 wchan/syscall/state，区分自旋与锁等待 | `--process Origin64.exe --twice` |
| `diag-window-click.sh` | 抓 `WM_SYSCOMMAND`/`handle_nc_hit_test`，定位还原按钮命不中 | `--prefix --exe --vdesk 名字,WxH` |
| `new-app-launcher.sh` | 生成含五层关卡实现的新软件启动器 | `--name --prefix --exe --vdesk WxH --arch` |

所有脚本：`set -uo pipefail`（**刻意不用 `set -e`**，原因见 SKILL.md 原则 7）、参数化、无硬编码路径、`bash -n` 全过、在真实 Neutron Wine 11.10 环境实测。

---

## 实战案例：Origin 2025b OOM 根因链

`references/vendor-originlab.md` 完整记录了这个案例，是适配其它软件的最佳模板。根因链值得所有 Wine 用户了解：

```
Wine ntdll 不含 api-ms-win-crt-* 的 API-set 映射
  → 微软真品 vcruntime140.dll 加载失败（它 import 了 5 个 api-ms-win-crt-*）
    → MSVCP140.dll 失败（它 import 了 12 个 + VCRUNTIME140.dll）
      → OStrings/ocUtils/Outl/opencv_*/mfc140u 全级联失败
        → 程序反复重试加载，堆以 ~850 MiB/秒 线性增长
          → 被 OOM killer 杀死
```

修复三件套（三个**独立**检查点，缺一重现）：

1. `install-ucrt-fwd.sh`——从微软官方 vc_redist 的 a10 cab 提取 47 个 DLL（15 个 api-ms-win-crt-\* + 25 个 api-ms-win-core-\* + 7 个 VC++ DLL），装入 prefix 并在注册表写 `native,builtin`
2. `fix-dll-case.sh`——ext4 大小写敏感：程序 import 表要 `VCRUNTIME140.dll`，磁盘上是 `vcruntime140.dll`，用硬链接补 14 个大写名
3. 环境变量只留 `WINEDLLOVERRIDES="mscoree=n,mshtml=b"`——**把 `native,builtin` 写进环境变量是错的**（那是注册表语法），实测会让程序死得更早

---

## 高频坑点（TL;DR）

<details>
<summary><b>DLL override 两套语法不可混用（最高频）</b></summary>

```bash
# ✅ 环境变量：单字符 n/b，逗号分隔加载顺序，分号分隔 DLL，空值禁用
export WINEDLLOVERRIDES="mscoree=n,mshtml=b"

# ✅ 注册表（prefix/user.reg 的 [Software\\Wine\\DllOverrides]）：全单词
"vcruntime140"="native,builtin"

# ❌ 把 "native,builtin" 写进环境变量
# ❌ 把 "n,b" 写进注册表
```
</details>

<details>
<summary><b>自绘标题栏软件没有三按钮 → Wine 虚拟桌面</b></summary>

AutoCAD、Origin 自己画标题栏，但最小化/最大化/关闭三按钮依赖 Windows **DWM** 绘制非客户区。Wine 没有 DWM 合成器，画不出来。解法是让 Wine 自己扮演窗口管理器：

```bash
wine explorer /desktop=AppName,1792x1120 app.exe
```

**尺寸不要铺满屏幕**：虚拟桌面贴屏幕边缘时，鼠标落到边缘坐标会被命中测试判成标题栏——日志里点还原出现的是 `WM_SYSCOMMAND f012`（SC_MOVE+HTCAPTION，拖动）而非 `f120`（SC_RESTORE），表现为"要点很多次才还原"。比屏幕小一圈即可一次命中。
</details>

<details>
<summary><b>永远卡在"正在初始化" → D-Bus 锁反转死锁</b></summary>

Wine 的 mountmgr.sys 主线程持 `device_section` 处理 IOCTL，udisks2 线程同时收 D-Bus 系统总线信号，两者互等 → prefix 启动事件永不置位。用 `wine-nobus.sh` 包装（用户命名空间遮住 `/run/dbus`），Windows 程序不使用 Linux 系统总线，无副作用。
</details>

<details>
<summary><b>界面变英文 → locale 跟着 wineserver 走</b></summary>

Wine 程序的界面语言由 **wineserver 启动时**的环境决定（wineserver 长驻，继承的是它自己被启动时的 locale），不是启动器。另外不要在启动器里调 `wineserver -k`——它会杀掉该 prefix 下所有进程。
</details>

<details>
<summary><b>启动脚本静默退出 → set -e 陷阱</b></summary>

`set -euo pipefail` 下 `pgrep` 无匹配返回 1 会让整个脚本静默退出，表现为"应用打不开且没有任何日志"。定位方法：`bash -x script.sh 2>&1 | tail -30`，追踪会戛然而止，最后一行就是凶手。
</details>

---

## 已知限制 / Honest Limitations

- **厂商官方不支持**：Autodesk 官方声明 Wine 不在支持范围；Adobe/Dassault 从未提供 Linux 桌面版。本 skill 能让软件跑起来，但不等于有稳定性保证。
- **vendor 文档只覆盖 4 个产品**：AutoCAD、Photoshop、CATIA、Origin。**SolidWorks 等同厂商其它产品未被覆盖**——只可复用跨软件通用项（虚拟桌面、UCRT 三件套、DLL 大小写、Wayland app_id），产品专属 workaround（如 CATIA 的 `ClientSideGraphics=N`）不可套用，必须回 [AppDB](https://appdb.winehq.org) 现查。
- **scripts 在 Neutron Wine 11.10-240（Wayland/AMD）实测**，标准 Wine 应兼容但未逐一验证。
- 定制 Wine（如 Neutron）的 prefix 上**禁止 `wineboot -u`**——会 revert patched natives（dwrite/dcomp/dxcore），图形栈退回原状。

## 设计原则

1. **先查再动手**——AppDB 和 [Wine Bug Tracker](https://bugs.winehq.org) 往往已有现成答案（本项目的核心修复直接来自 Bug 39437/40905）
2. **区分"能装"和"能用"**——安装器跑完只是第一步
3. **每一层独立验证**——转发器、大小写、override 是三个独立检查点
4. **来源可信度分级**——【官方】【AppDB】【社区】【本项目实测】
5. **判断成败看模块数和进程状态**，不要只看错误数（wineserver 多进程写同一日志，总错误数有噪音）
6. **通用化、可复用**——脚本零硬编码，全部参数驱动

## 相关项目 / Related

- [origin-for-linux](https://github.com/TPoemr/origin-for-linux) —— 本项目实战案例的完整排查记录
- [autocad-for-linux](https://github.com/TPoemr/autocad-for-linux) —— AutoCAD 2025 适配实战
- [WineHQ AppDB](https://appdb.winehq.org) / [Wine Bug Tracker](https://bugs.winehq.org) / [winetricks](https://github.com/Winetricks/winetricks)

## License

[MIT](LICENSE)
