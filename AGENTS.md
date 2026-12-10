# AGENTS.md

> 本文件是给 AI coding agent 看的项目说明（[AGENTS.md 开放格式](https://agents.md)，被 Codex、Cursor、Windsurf、Gemini CLI、Aider、Zed、GitHub Copilot coding agent、RooCode、goose、Amp、Junie、Devin 等数十个 agent 自动读取）。
> 如果你的 agent 支持 Agent Skills 标准（Claude Code / WorkBuddy 等），可直接加载 `SKILL.md`，本文件可忽略。

## 这个仓库是什么

`wine-pro-app-adapter` 是一份 **AI Agent Skill**：指导 agent 在 Linux 上用 Wine 安装、适配和排查 **Windows 专业软件**——AutoCAD、Photoshop、CATIA、Origin 等 CAD / CAE / 科学计算 / 创意类软件。

这些软件没有 Linux 原生版，厂商也不为 Wine 做适配。它们的问题高度同构：**90% 的功夫不在"让程序启动"，而在补齐 Wine 缺失的 Windows 隐式依赖**（DLL API-set 转发器、DWM 窗口语义、D-Bus 交互、locale 继承链、文件名大小写）。

## 怎么用

**第零步：先解剖安装包。** 装之前跑一次预检，比装完逐个试快得多：

```bash
scripts/analyze-installer.sh --file <安装包> --out report.md
```

它识别安装器类型（MSI/NSIS/Inno/InstallShield/7z SFX/ISO）、解包、静态分析 PE 导入表，输出风险报告：**哪一层会出问题、该预装什么、建议安装顺序**。报告解读见 `references/preflight.md`。

**第一步：读 `SKILL.md`。** 它是核心入口，含五层适配关卡、症状速查表和工作流。

```
1 · prefix 与运行库    独立 prefix、VC++/UCRT 转发器、DLL override
2 · 图形栈              EGL/Mesa 自选驱动、禁软件渲染
3 · 窗口与 DWM          虚拟桌面补三按钮、命中测试坐标
4 · 会话与输入          Wayland app_id、wineserver locale
5 · 稳定性兜底          D-Bus 死锁规避、内存上限
```

**第二步：按症状查表跳到对应处置**（不要逐层盲试）：
| 症状 | 处置 |
|---|---|
| 启动后内存暴涨、被 OOM 杀 | `scripts/install-ucrt-fwd.sh` + `scripts/fix-dll-case.sh` |
| 完全打不开且无任何日志 | `bash -x <启动器> 2>&1 \| tail -30`（多半是 `set -e` 静默退出） |
| 卡在"正在初始化" | `scripts/wine-nobus.sh` 包装（mountmgr/udisks2 D-Bus 锁反转） |
| 无最小化/最大化/关闭按钮 | 虚拟桌面：`wine explorer /desktop=Name,WxH app.exe` |
| 还原按钮要点很多次 | 虚拟桌面别铺满屏幕，`scripts/diag-window-click.sh` 抓命中事件 |
| 界面是英文 | wineserver 启动时的 locale 决定，关闭软件后重启 wineserver |
| 任务栏图标分裂 | `NEUTRON_WAYLAND_APP_ID` 与 `.desktop` 的 `Icon`/`StartupWMClass` 三处统一 |
| 图形区黑屏/花屏 | 不要设 `MESA_LOADER_DRIVER_OVERRIDE`，让 Mesa 自选 |
| 卡死无响应 | `scripts/diag-thread-stack.sh --process <名字>`（区分自旋 vs 锁等待） |

**第三步：按需深入 `references/`**：

| 文件 | 内容 |
|---|---|
| `preflight.md` | 安装包预检：报告解读、依赖分类→处置对照、安装器类型与解包工具、预检的边界 |
| `methodology.md` | Wine 通用方法论：构建选择、prefix 管理、winetricks、override 语法、图形栈、社区工具、安全边界 |
| `diagnostics.md` | 诊断手册：WINEDEBUG、错误码、死锁、崩溃、OOM、脚本静默退出、陈旧 socket、locale、D-Bus、窗口诊断 |
| `glossary.md` | 术语表：prefix/WINEARCH/WoW64/API set 转发器/DWM/命中测试/app_id/native vs builtin/llvmpipe |
| `compatibility.md` | 版本矩阵：Wine × 软件 × 评级、已知回归版本、升级 Wine 检查步骤 |
| `community-issues.md` | 社区高频问题：WoW64/prefix/.NET/WebView2/音频/字体/TLS 的症状→层→处置 |
| `vendor-autodesk.md` | AutoCAD：官方立场、AppDB 评级、workaround、虚拟桌面实测 |
| `vendor-adobe.md` | Photoshop/Audition：CC 安装器补丁、mudhut 离线、`.desktop`/XDG、图标与登录白框处理 |
| `cases/README.md` | 实测案例索引：先查同软件的环境/症状/修复 |
| `vendor-dassault.md` | CATIA：句柄限制、OpenGL 认证弹窗、渲染闪烁（**SolidWorks 未覆盖**） |
| `vendor-originlab.md` | Origin 完整实战案例 + 回滚与卸载，**最佳模板** |

## 硬性约束（违反会破坏环境）

1. **写 prefix 前先备份**。`user.reg` 是所有 DLL override 和注册表修改的载体：
   ```bash
   cp -a "$P/user.reg" "$P/user.reg.bak-$(date +%Y%m%d-%H%M%S)"
   ```

2. **禁止在定制 Wine prefix 上跑 `wineboot -u`**。标准 Wine 上是常规操作，但在 Neutron 等带 patched natives 的 prefix 上会 revert 掉 `dwrite`/`dcomp`/`dxcore`，图形栈退回原状。详见 `references/vendor-originlab.md` §5.3.3 与「回滚与卸载」。

3. **DLL override 两处配置别冲突**：
   - 环境变量 `WINEDLLOVERRIDES`：约定单字符 `n`/`b`，分号分隔 DLL，空值禁用
   - 注册表 `HKCU\Software\Wine\DllOverrides`（prefix 的 `user.reg`）：约定全单词 `"native,builtin"`
   - Wine 官方语法是 `module[,module...]={native|builtin}[,{b|n}]` 且只首字母有效，两种写法都接受；约定不同写法只为可读性。真正的坑是同一 DLL 两处策略不一致（环境变量优先，注册表看似无效）

4. **不要在启动器里调 `wineserver -k`**。它会杀掉该 prefix 下所有进程（包括刚启动的程序），并可能留下陈旧 socket 导致之后启动失败。

5. **写启动脚本用 `set -uo pipefail`，不要 `set -e`**。`set -e` 下 `pgrep` 无匹配返回 1 会让脚本静默退出，表现为"应用打不开且无任何日志"。所有可能返回非零的命令要 `|| true` 或改写成 `if`。

6. **一应用一 prefix**。DLL / 注册表互相污染会让一个 prefix 坏一片。`WINEARCH` 在 prefix 创建时确定且不可改。

7. **同一 DLL 别在环境变量和注册表里设不同策略**——环境变量优先，注册表改了会像没生效。Wine 两种写法都接受（override 只首字母有效：`n`=`native`、`b`=`builtin`）；约定环境变量用 `n/b`、注册表用 `native,builtin` 只为可读性，不是语法限制。

## 2.6 流程（先看这一段）

不要凭记忆按顺序调脚本：`route.sh` 会建 run-dir 并根据已有产物打印唯一 NEXT。

```bash
scripts/route.sh --app "<名称>" --installer <包> --prefix <P>
scripts/gate.sh  --prefix <P> --installer <包> --run-dir <run>   # 0=go 1=no-go 3=undetermined
scripts/plan.sh  --run-dir <run> --app "<名称>" --installer <包> --prefix <P>
scripts/apply-plan.sh --plan <run>/plan.json --prefix <P>       # 默认 dry-run；--apply --yes 才写
scripts/verify-app.sh --prefix <P> --exe <exe> --run-dir <run>  # 0=auto-pass 1=fail 3=partial
scripts/deliver.sh --run-dir <run> --app "<名称>" --prefix <P> --exe <exe> --yes
scripts/evolve.sh --run-dir <run> --app "<名称>" --status <working|partial|broken|blocked>
```

三态（pass/fail/undetermined）、自主性分级与 run-dir 契约见 `references/agent-protocol.md`；
补丁分层/账本/回滚/自动修复边界见 `references/patching.md`。**undetermined 不得写成 pass。**

## 脚本用法

所有脚本 `set -uo pipefail`、参数化、无硬编码路径。**用 `--help` 或不带参数运行可看到完整用法和错误提示。**

```bash
scripts/analyze-installer.sh --file <安装包> --out report.md  # 安装前预检（解包+依赖+风险）
scripts/wine-env-probe.sh --prefix <path> --exe <path>      # 环境就绪检查
scripts/install-ucrt-fwd.sh --prefix <path> [--dry-run]     # UCRT 转发器（OOM 根治）
scripts/fix-dll-case.sh --prefix <path> --apply             # 补 DLL 大写名硬链接
scripts/wine-nobus.sh wine app.exe                           # D-Bus 死锁规避包装
scripts/diag-dll-load.sh --prefix <path> --exe <path>        # DLL 重复加载/缺失统计
scripts/diag-thread-stack.sh --process Origin64.exe --twice  # 卡死线程快照
scripts/diag-window-click.sh --prefix <path> --exe <path> --vdesk Name,WxH
scripts/new-app-launcher.sh --name app --prefix <path> --exe <path> --vdesk WxH --arch win64
scripts/new-case.sh --app "<名称>" --slug <slug>             # 新建实测案例
scripts/upstream-check.sh                                    # 上游事实漂移检查（只读；--offline 用缓存）
python3 scripts/support-matrix.py --check                    # 基线必须有 case 证据
python3 scripts/case-index.py --write                        # 更新案例索引
```

注意 `--vdesk` 在 `diag-window-click.sh` 要 `<名字,WxH>`，在 `new-app-launcher.sh` 只要 `<WxH>`。

## 关键工作原则

- **先查再动手**。`https://appdb.winehq.org` 和 `https://bugs.winehq.org` 往往已有现成答案。本项目的核心修复直接来自 Wine Bug 39437 / 40905，winetricks 的 `vcrun2015` verb 就是完整实现。
- **区分"能装"和"能用"**。安装器跑完只是第一步；功能完整（建模/绘图/拟合/3D）和长期稳定是另外两步。
- **每一层独立验证**。UCRT 转发器、DLL 大小写、override 是三个独立检查点，缺一都会重现症状。
- **来源可信度分级**：`references/` 里的论断用【官方】【AppDB】【社区】【本项目实测】标注。【官方】可直接依赖；【社区】和【本项目实测】是"可尝试的配方"而非保证，**跨软件复用时尤其要谨慎**。
- **产品专属 workaround 不可跨产品套用**。vendor 文档只覆盖 AutoCAD / Photoshop / CATIA / Origin。遇到 SolidWorks 等其它产品时，只复用通用项（虚拟桌面、UCRT 三件套、DLL 大小写、Wayland app_id），专属结论必须回 AppDB 现查。
- **沙箱不是桌面**。agent 在沙箱里可能根本跑不起被测 Wine 程序，此时在沙箱里得出的结论全部无效，要用宿主机交叉验证。
- **判断成败看模块数和进程状态，不要只看错误数**。wineserver 多进程写同一日志，总错误数会被服务进程噪音误导。

## 验收标准

适配完成必须通过以下八项（与 `SKILL.md`「阶段 5：验收」一致），缺一不算成功：

1. 依赖加载完整——`diag-dll-load.sh` 的 `import_dll` 错误数 = 0，模块数 ≥ 100（约 40 说明卡在依赖加载）
2. 内存稳定——RSS 平稳，无每秒数百 MiB 线性增长
3. 核心功能可用——建模 / 绘图 / 拟合 / 3D 实际能操作，不是只看界面出来
4. 文件读写正常——保存 → 关闭 → 重新打开，导出目标格式成功
5. 窗口行为正常——三按钮可点、还原 ↔ 最大化一次生效、无卡死
6. 交互语言——界面为期望语言，中文不显示方框
7. 任务栏——图标正确、不与其它窗口混组
8. 长期稳定——休眠唤醒、多窗口、软件更新后不炸

## 修改本仓库时

改完任何内容跑两道门：

```bash
./validate.sh          # 质量门：结构/frontmatter/规模/引用/脚本/官方 skills-ref/evals
./evals/run-evals.sh   # 评测集：21 个场景 + 35 条触发样本的一致性
```

`validate.sh` 检查：目录结构、patches 动作/验证/冲突类型与 signature→patch 交叉引用、frontmatter 字段合规（拒绝规范外字段）、`name` 与目录名一致、description/compatibility 长度、SKILL.md < 500 行且 body < 4500 tokens、引用文件存在且无深层链、所有脚本 `bash -n` 通过、**禁止 `set -e`**、shellcheck、`install.sh` 的 Qoder/agentsmd 目标回归、cases 索引一致性、官方 `skills-ref validate`。

`evals/run-evals.sh` 检查：`evals.json` 是否符合官方 schema、expectations 引用的 `scripts/*.sh`/`references/*.md` 是否真实存在、trigger 样本正负数量、**description 是否覆盖核心术语**（这一项抓到过真问题）。

其它约束：
- `SKILL.md` 保持 < 500 行、body < 4500 tokens；详细材料放 `references/`，保持引用一层深度
- 每次真实安装后按 `references/evolution.md` 更新 `cases/` 和 eval 回归；不自动 commit/push
- `name` 必须与目录名一致（`wine-pro-app-adapter`）
- 不要在 `SKILL.md` frontmatter 里加规范外字段（WorkBuddy 需要的 `agent_created` 由 `install.sh` 安装时注入）
- 新增 reference 若超过 100 行，顶部必须加带锚点的目录
- **每修一个真实 bug，就把它加进 `evals/evals.json` 的一条负向断言**，防止回归

## License

MIT
