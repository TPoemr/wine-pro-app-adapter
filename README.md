# wine-pro-app-adapter

**Linux 上用 Wine 适配 Windows 专业软件的 AI Agent Skill** — 遵循 [Agent Skills 开放标准](https://agentskills.io)，可被 Claude Code、Qoder CN、Codex、Cursor、Copilot、Gemini CLI、Windsurf、Aider 等 20+ agent 直接加载。

> 让 AutoCAD、Photoshop、CATIA、Origin 这类没有 Linux 原生版的专业软件，在 Linux 上真正"能用"而不仅仅是"能装"。
> Make AutoCAD, Photoshop, CATIA, Origin truly *usable* on Linux — not just installable.

[![Agent Skills](https://img.shields.io/badge/Agent%20Skills-compatible-brightgreen)](https://agentskills.io)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue)](LICENSE)

**支持的 agent**（`install.sh` 自动适配目录）：

| 类别 | Agent |
|---|---|
| Agent Skills 标准 | Claude Code、Qoder CN、WorkBuddy、ChatGPT/Codex、Gemini CLI、GitHub Copilot、VS Code、Cursor、OpenCode、Roo Code、Kiro、Junie、Amp、goose、Factory 等 |
| AGENTS.md 生态 | 上述全部 + Windsurf/Devin、Zed、Aider、Cline、Warp、Jules、Semgrep、Augment Code 等（60k+ 项目采用） |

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

## 可复现流程（2.6）

从“这台机能不能装”到“装完真的能用”，每一阶段都落文件、可复现：

```bash
scripts/route.sh   --app "<名称>" --installer <包> --prefix <P>   # 建 run-dir，打印唯一 NEXT
scripts/upstream-check.sh                                          # 核对 Neutron/Mud Hut 是否落后上游（只读）
scripts/gate.sh    --prefix <P> --installer <包> --run-dir <run>  # 三态闸门 → gate.json
scripts/plan.sh    --run-dir <run> --app "<名称>" --installer <包> --prefix <P>
scripts/apply-plan.sh --plan <run>/plan.json --prefix <P>          # 默认 dry-run
scripts/verify-app.sh --prefix <P> --exe <exe> --run-dir <run>     # 自动冒烟 → baseline.json
scripts/deliver.sh --run-dir <run> --app "<名称>" --prefix <P> --exe <exe> --yes  # 启动器/.desktop/图标
scripts/evolve.sh  --run-dir <run> --app "<名称>" --status <working|partial|broken|blocked>
```

`gate → plan → apply → verify → deliver → evolve` 的产物（JSON）是唯一推进依据；三态判定
（pass / fail / undetermined）与自主性分级见 `references/agent-protocol.md`。
`verify-app.sh` 只判可量化项，Wayland 下的窗口项是 `skipped`（不是 pass）；视觉/功能项仍要人确认。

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

### 一键安装（推荐）

```bash
git clone https://github.com/TPoemr/wine-pro-app-adapter.git
cd wine-pro-app-adapter

./install.sh --list                 # 看本机探测到哪些 agent、各自路径
./install.sh                        # 自动装到探测到的所有 agent
./install.sh --agent claude         # 只装 Claude Code（~/.claude/skills/）
./install.sh --agent qoder          # 只装 Qoder CN（~/.qoder-cn/skills/）
./install.sh --agent workbuddy      # 只装 WorkBuddy（自动注入 agent_created）
./install.sh --agent project        # 装到当前项目（生成全套适配层）
./install.sh --agent agentsmd ~/x   # 在指定目录放 AGENTS.md
./install.sh --uninstall            # 卸载
```

`--agent project` 会生成完整的跨 agent 适配层（thin shim，不复制正文）：

```
.agents/skills/wine-pro-app-adapter/   # 核心副本（Codex/Gemini/Cursor/Copilot/VS Code/OpenCode 通用）
.claude/skills/wine-pro-app-adapter -> ../../.agents/skills/...   # symlink（Claude Code 唯一不读 .agents/）
.cursor/rules/wine-pro-app-adapter.mdc
.github/copilot-instructions.md
GEMINI.md
.clinerules/wine-pro-app-adapter.md
.aider.conf.yml
AGENTS.md                              # Codex/Windsurf/Zed/Amp/Cline 等 20+ agent
```

### 手动安装（各 agent）

| Agent | 位置 | 说明 |
|---|---|---|
| Claude Code | `~/.claude/skills/<name>/` 或 `.claude/skills/` | 项目级或个人级 |
| Qoder CN | `~/.qoder-cn/skills/<name>/` | 个人级；`install.sh --agent qoder` |
| WorkBuddy | `~/.workbuddy/skills/<name>/` | 需 frontmatter 带 `agent_created: true`（`install.sh` 自动注入） |
| Codex / Gemini CLI / Cursor / Copilot / VS Code / OpenCode | `.agents/skills/<name>/` | 最大公约数目录，一份通吃 |
| 其它（Windsurf/Zed/Aider/Cline/Warp/Jules…） | `AGENTS.md` | 把本仓库的 `AGENTS.md` 放到项目根 |

### 触发示例

装好后对 agent 说：

- "帮我把 SolidWorks 装到 Linux 上"
- "Origin 启动就 OOM，内存涨到 10 个 G"
- "AutoCAD 窗口没有最小化关闭按钮"
- "Wine 程序永远卡在正在初始化"

### 跨 agent 兼容是怎么做到的

1. **核心层**：`SKILL.md` 只用 Agent Skills 标准规定的字段（`name`/`description`/`license`/`compatibility`/`metadata`），通过官方 `skills-ref validate`。**零 vendor 特有字段**——这不是洁癖，是保证可移植性的前提。
2. **分发层**：主放 `.agents/skills/`，Claude Code 用 symlink 覆盖。
3. **适配层**：`AGENTS.md` + 各 agent 的规则文件只写**一行 redirect**，绝不复制正文（约 30 行适配层 vs 复制 6000 行正文）。
4. **WorkBuddy 特例**：它要求 `agent_created: true`，而这个字段会被官方校验器拒绝——所以仓库保持纯净，由 `install.sh` 安装时注入。

### 对 AI Agent 的使用说明

Skill 的入口是 [`SKILL.md`](SKILL.md)，设计为渐进式加载：

1. **SKILL.md**（~183 行）——五层关卡、症状速查表、备份回滚、前置检查、案例库入口。排查问题从这里开始。
2. **references/**——按需深入：
   - `methodology.md`：Wine 通用方法论（构建选择、prefix、winetricks、override 语法、图形栈、安全边界）
   - `diagnostics.md`：症状 → 根因 → 处置诊断手册（13 类故障）
   - `glossary.md`：术语表（prefix/WINEARCH/WoW64/DWM/命中测试/app_id/native vs builtin…）
   - `compatibility.md`：版本矩阵（Wine × 软件 × 评级、已知回归、升级检查步骤）
   - `vendor-*.md`：Autodesk / Adobe / Dassault / OriginLab 四家专项知识
3. **scripts/**——22 个可直接执行的通用化脚本 + 案例索引生成器，无需加载进上下文。

**给 Agent 的关键提示**：references/ 中的论断用【官方】【AppDB】【社区】【本项目实测】四级标注。【官方】可直接依赖；【社区】和【本项目实测】是"可尝试的配方"而非保证，跨软件复用时必须谨慎。

---

## 目录结构

```
wine-pro-app-adapter/
├── SKILL.md                        # Skill 入口（183 行，约 3550 tokens）
├── AGENTS.md                       # 跨 agent 入口（Codex/Cursor/Gemini/Copilot/Aider/Zed…）
├── README.md                       # 给人看的说明
├── CHANGELOG.md                    # 版本变更记录
├── LICENSE                         # MIT
├── install.sh                      # 一键安装（claude/qoder/workbuddy/project/agentsmd）
├── dev-sync.sh                     # 开发后一键：质量门 + 同步到已安装 agent
├── validate.sh                     # 质量门：结构/规模/脚本/shellcheck/install/cases/evals
├── evals/
│   ├── evals.json                  # 21 个场景评测（官方 schema）
│   ├── trigger-queries.json        # 35 条触发测试（23 应触发 / 12 不应触发）
│   ├── run-evals.sh                # 两层评测运行器（静态校验 + 可选真实触发）
│   └── README.md                   # 评测说明、判据、如何扩展
├── references/
│   ├── preflight.md                # 安装包预检 + 依赖→处置对照
│   ├── methodology.md              # Wine 通用方法论
│   ├── diagnostics.md              # 故障诊断手册
│   ├── glossary.md                 # 术语表
│   ├── compatibility.md            # 版本兼容性矩阵
│   ├── acceptance.md               # 8 项可执行验收清单
│   ├── scripts.md                  # 脚本速查 + UCRT 下载来源
│   ├── principles.md               # 详细原则（来源分级、安全、进化纪律）
│   ├── tool-choice.md              # Neutron/系统 Wine/Bottles/Proton 选型
│   ├── evolution.md                # 自进化协议（案例→回归→复核）
│   ├── vendor-*.md                 # Autodesk/Adobe/Dassault/OriginLab 专项
│   └── cases/
│       ├── README.md               # 案例索引（case-index.py 生成）
│       ├── _template.md
│       ├── audition-2025.md
│       ├── autocad-2025.md
│       ├── autocad-2026.md
│       └── origin-2025b.md
└── scripts/
    ├── analyze-installer.sh        # 安装前预检
    ├── wine-env-probe.sh           # 环境探测与就绪检查
    ├── probe-32bit.sh              # 32 位实跑探针
    ├── install-ucrt-fwd.sh         # UCRT API-set 转发器
    ├── fix-dll-case.sh             # DLL 大写名硬链接
    ├── wine-nobus.sh               # D-Bus 死锁规避
    ├── diag-dll-load.sh            # DLL 重复加载/缺失
    ├── diag-thread-stack.sh        # 线程等待点
    ├── diag-window-click.sh        # 窗口点击命中
    ├── new-app-launcher.sh         # 启动器骨架
    ├── new-case.sh                 # 新建实测案例
    ├── upstream-check.sh           # 上游事实漂移检查
    ├── support-matrix.py           # case → 支持矩阵 / 基线证据检查
    └── case-index.py               # 生成/校验 cases 索引
```

### 脚本速查

| 脚本 | 用途 | 典型用法 |
|---|---|---|
| `analyze-installer.sh` | **安装前预检**：识别安装器类型、解包、静态分析 PE 依赖、输出风险报告（哪一层会出问题、该预装什么） | `--file <安装包> --out report.md` |
| `wine-env-probe.sh` | 探测 wine 二进制、prefix 架构、32 位库、会话类型，输出就绪结论 | `--prefix <path> --exe <path>` |
| `install-ucrt-fwd.sh` | 从微软官方 vc_redist 提取 API-set 转发器装入 prefix 并写 override | `--prefix <path> [--dry-run]` |
| `fix-dll-case.sh` | 为小写 DLL 建大写名硬链接（不占空间、内容一致） | `--prefix <path> --apply` |
| `wine-nobus.sh` | 用用户命名空间遮住 `/run/dbus`，规避 mountmgr 与 udisks2 的锁反转死锁 | `wine-nobus.sh wine app.exe` |
| `diag-dll-load.sh` | `WINEDEBUG=+loaddll` 统计：重复加载的 DLL、import_dll 缺失 TOP、加载时间线 | `--prefix --exe --timeout 40` |
| `diag-thread-stack.sh` | 卡死时抓每个线程的 wchan/syscall/state，区分自旋与锁等待 | `--process Origin64.exe --twice` |
| `diag-window-click.sh` | 抓 `WM_SYSCOMMAND`/`handle_nc_hit_test`，定位还原按钮命不中 | `--prefix --exe --vdesk 名字,WxH` |
| `new-app-launcher.sh` | 生成含五层关卡实现的新软件启动器 | `--name --prefix --exe --vdesk WxH --arch` |
| `upstream-check.sh` | 核对 Neutron / Mud Hut / neutron-wine 快照是否落后上游；漂移时给出该重读/重跑的清单 | `--refresh` / `--offline` / `--json` |
| `support-matrix.py` | 从实测 case 生成“软件 × 运行时”支持矩阵；`--check` 要求 `tested_baseline` 有 case 证据 | `--json` / `--check` / `--fresh-days` |
| `probe-32bit.sh` | 32 位能力实跑探针（唯一可信判据） | `--wine --prefix --timeout` |
| `new-case.sh` | 从模板新建实测案例 | `--app "<名称>" --slug <slug>` |
| `case-index.py` | 生成/校验 `cases/README.md` 索引 | `--write` / `--check` / `--strict` |

所有脚本：`set -uo pipefail`（**刻意不用 `set -e`**，原因见 SKILL.md 关键原则）、参数化、无硬编码路径、`bash -n` 与 shellcheck 全过、在真实 Neutron Wine 11.10 环境实测。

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

`set -e` 下 `pgrep` 无匹配返回 1 会让整个脚本静默退出（本项目脚本统一用 `set -uo pipefail` 规避），表现为"应用打不开且没有任何日志"。定位方法：`bash -x script.sh 2>&1 | tail -30`，追踪会戛然而止，最后一行就是凶手。
</details>

---

## 已知限制 / Honest Limitations

- **厂商官方不支持**：Autodesk 官方声明 Wine 不在支持范围；Adobe/Dassault 从未提供 Linux 桌面版。本 skill 能让软件跑起来，但不等于有稳定性保证。
- **vendor 文档只覆盖 4 个产品**：AutoCAD、Photoshop、CATIA、Origin。**SolidWorks 等同厂商其它产品未被覆盖**——只可复用跨软件通用项（虚拟桌面、UCRT 三件套、DLL 大小写、Wayland app_id），产品专属 workaround（如 CATIA 的 `ClientSideGraphics=N`）不可套用，必须回 [AppDB](https://appdb.winehq.org) 现查。
- **scripts 在 Neutron Wine 11.10-240（Wayland/AMD + NVIDIA DXVK）实测**，标准 Wine 应兼容但未逐一验证。详见 [`references/compatibility.md`](references/compatibility.md) 的环境快照。
- 定制 Wine（如 Neutron）的 prefix 上**禁止 `wineboot -u`**——会 revert patched natives（dwrite/dcomp/dxcore），图形栈退回原状。
- **版本矩阵会过期**。AppDB 评级和厂商立场随时间变化，`compatibility.md` 中标了核对时间，超过 6 个月请回 AppDB 复核。
- **评分器是规则驱动，不是语义理解**。`grade.py` 能可靠抓住"用错工具/漏关键步骤/给了被禁止的建议"，但抓不住"逻辑正确但表述混乱"。这类仍需人工判读——所以保留了"待复核"这一档，判不了就标 `null` 而不假装通过。
- **真实场景运行需要 agent CLI**。`run-scenarios.sh` 能自动探测 claude/codex/gemini/aider，没有时可用 `--transcripts` 手工喂回答；元测试与结构校验不受影响。

## 维护与验证

### 开发工作流（改这个 skill 时）

这个仓库存在**三种副本**，用途不同，别搞混：

| 位置 | 角色 | 是否需要同步 |
|---|---|---|
| 本仓库（含 `.git`） | **唯一开发副本**，提交与回滚都在这里 | — |
| `~/.workbuddy/skills/wine-pro-app-adapter/` | **agent 实际加载的位置** | 改了本仓库后需要 |
| 外部盘 / 归档 zip | 分发副本 | 发布时更新 |

**关键点**：agent 读的是 `~/.workbuddy/skills/`，不是本仓库。**改了本仓库不跑同步，agent 看到的还是旧版。**

一键完成"验证 + 同步"：

```bash
./dev-sync.sh          # 质量门 + 安装到已安装的 WorkBuddy/Claude/Qoder（推荐）
./dev-sync.sh --fast   # 只同步，跳过验证
```

`dev-sync.sh` 在质量门失败时会**中止同步**，避免把坏版本装进生效位置。

为什么不用 symlink 把生效位置指向本仓库：WorkBuddy 需要 frontmatter 带 `agent_created: true` 才能从界面管理 skill，而本仓库必须保持规范纯净（官方 `skills-ref` 会拒绝该字段）。两者冲突，所以采用"复制 + 注入"。

### 质量门与评测

```bash
./validate.sh          # 全部检查（结构/frontmatter/规模/引用/脚本/官方 skills-ref/evals）
./validate.sh --quick  # 跳过官方校验器（未装 skills-ref 时）
./evals/run-evals.sh   # 评测集：21 场景 + 35 触发样本 + 评分器元测试
```

校验项包括：目录结构、frontmatter 字段合规（拒绝规范外字段）、`name` 与目录名一致、description/compatibility 长度、SKILL.md < 500 行且 body < 4500 tokens、引用文件存在且无深层链、所有脚本 `bash -n` 通过、**禁止 `set -e`**、shellcheck、`install.sh` 的 Qoder/agentsmd 目标回归、cases 索引一致性、官方 `skills-ref validate`、evals 结构一致性。

`validate.sh` 还会跑 `support-matrix.py --check`：`tested_baseline` 必须至少有一个版本匹配、状态为 `working|partial`、未过期的 case 作证据。仓库的 GitHub Actions 每周跑一次 `upstream-check.sh`，漂移时自动开/更新 issue，不会自动改文档或推基线。

装官方校验器：`pip install skills-ref`

### 评测

```bash
./evals/run-evals.sh            # 结构校验 + 评分器元测试（任何环境可跑，< 1 秒）
./evals/run-evals.sh --list     # 列出 21 个场景 + 35 条触发样本
./evals/run-scenarios.sh        # 真实运行 + 打分（自动探测 agent CLI）
./evals/run-scenarios.sh --transcripts <dir>   # 只给已有回答打分
```

**三层设计**：① 静态校验——schema 合规、断言引用的文件是否存在、description 是否覆盖核心术语；② **评分器元测试**——用 14 份模拟回答验证 `grade.py` 本身没坏；③ 真实运行与打分。前两层不依赖任何 agent CLI。

评分器 `grade.py` 输出官方 `grading.json` 格式，采用三档判定：**显式规则**（`checks.json`，31 条）→ **自动提取**（技术标识符 + 中文锚点）→ **无法判定**（标 `null`，不计入通过率，待人工复核）。判不了就诚实标 null，不做假绿灯。

21 个场景覆盖：SolidWorks 覆盖缺口、Origin OOM、AutoCAD 三按钮、D-Bus 死锁、安装包预检、**Steam 游戏负向场景**（引导到 Proton）、locale / app_id / 黑屏 / 启动器生成、Audition/mudhut 离线安装、图标/DING 索引、winetricks 权限边界、案例自进化，以及 WoW64 迁移、WebView2 白屏、.NET/mscoree、音频/CJK 四类。

**元测试已经抓出两个真 bug**：`checks.json` 键与断言文本不一致导致规则静默失效、`winecfg` 因纯小写未被提取导致负向断言失效。详见 [`evals/README.md`](evals/README.md)。

## 设计原则

1. **先查再动手**——AppDB 和 [Wine Bug Tracker](https://bugs.winehq.org) 往往已有现成答案（本项目的核心修复直接来自 Bug 39437/40905）
2. **区分"能装"和"能用"**——安装器跑完只是第一步
3. **每一层独立验证**——转发器、大小写、override 是三个独立检查点
4. **来源可信度分级**——【官方】【AppDB】【社区】【本项目实测】
5. **判断成败看模块数和进程状态**，不要只看错误数（wineserver 多进程写同一日志，总错误数有噪音）
6. **通用化、可复用**——脚本零硬编码，全部参数驱动
7. **单一真源 + 薄适配层**——核心只在 `SKILL.md`/`references/`，各 agent 的规则文件只写 redirect，不复制正文

## 自进化 / Self-evolving

这个 skill 不是一次性文档，而是会随每次真实安装变厚：

- `references/cases/`：每个软件一份实测档案（environment / 症状 / 根因 / 修复 / 验证 / confidence / last_verified）。
- `scripts/evolve.sh`：一条命令把 run-dir 沉淀为 case + 索引 + eval stub，并跑门禁；失败/止损（`blocked|broken`）也进案例库。
- `scripts/new-case.sh`：手工新建 case；`scripts/case-index.py --write` 生成索引，超过 180 天标 stale。
- `scripts/distill-check.py`：同一 gotcha 跨案例出现 ≥2 次时提示上升到通用层。
- `references/evolution.md`：证据驱动、人工门禁的进化协议；agent 负责观察、记录、提 PR，人负责判断、合并、发布。
- 每次真实 bug 都要加一条 `evals.json` 回归断言，防止修好又退化。

## 相关项目 / Related

- [Neutron](https://github.com/Nico-LaFoucate/Neutron) —— Adobe CC 的 patched Wine 运行时与 Mud Hut
- [origin-for-linux](https://github.com/TPoemr/origin-for-linux) —— 本项目实战案例的完整排查记录
- [autocad-for-linux](https://github.com/TPoemr/autocad-for-linux) —— AutoCAD 2025 适配实战
- [WineHQ AppDB](https://appdb.winehq.org) / [Wine Bug Tracker](https://bugs.winehq.org) / [winetricks](https://github.com/Winetricks/winetricks)

## License

[MIT](LICENSE)
