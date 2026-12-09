# 设计：让 skill 覆盖更多 Windows 软件、装完能用、装完自动进化（目标 2.6.0）

> 状态：**已在 2.6.0 实施（P1 覆盖 / P2 能用 / P3 进化）**，实现与验收见 `CHANGELOG.md`
> 与 `references/agent-protocol.md`、`references/patching.md`。本文保留为设计基线；
> 实施过程中按真实 Audition prefix 校准了 A2/A3 阈值（见 §3.4）。2.6.1 增补 deliver 阶段、
> decisions.md 自动落盘与精确 NEXT。**仍不自动 commit / push**。

## 0. 目标、非目标与硬约束

### 0.1 目标（可度量）

| 目标 | 现状 | 目标值 | 度量方式 |
|---|---|---|---|
| G1 覆盖：更多软件首次能装上 | 只有 4 份 vendor + 3 个 case，靠临场判断 | 任意软件都有「证据 → 计划 → 执行」的可复现路径 | 同一批软件（≥10 个）的首次安装成功率 |
| G2 能用：装完真的能用 | 8 项人工打勾，无自动冒烟 | 自动项可判定，失败能自动定位到层 | 自动项通过率；从失败到定位到层的步数 |
| G3 自进化：装完自动沉淀 | `evolution.md` 是「记得做的清单」 | 一条命令完成 case/索引/eval/版本 | 每次安装后 case 覆盖率（成功 **与失败**） |

### 0.2 非目标（必须如实告知用户）

以下类别 Wine 结构上装不了，本 skill 只能**尽早止损**，不能承诺：

- 内核态驱动、加密狗 / 硬件 DRM、许可证驱动
- 反作弊（内核态）
- 依赖 Hyper-V / WSL / 特定 Windows 内核服务
- 纯 MSIX/APPX 且无 win32 入口
- AppDB 明确 Garbage 且无社区 workaround

设计取向：**提高首次成功率 + 失败后几分钟内定位到层**，而不是宣称「所有软件都能装」。

### 0.3 硬约束

1. SKILL.md body ≤ 4500 tokens（当前约 3550，余量约 950）。新逻辑只能落在 `scripts/` 与 `references/`，SKILL.md 只加入口行。
2. 脚本纪律不变：`set -uo pipefail`（禁 `set -e`）、不需要 root、`pgrep -f` 用 `[.]` 防自匹配、shellcheck `-S warning` 通过。
3. 不自动 `git commit` / `git push`；不改 git config。
4. 不写密钥 / 账号 / 激活绕过工具（**不写 UNPP**）；激活走应用内 Adobe 账号。
5. 破坏性动作（`wineboot -u`、改 `limits.conf`、mask 服务、`ptrace_scope`）不进默认流程。
6. 定制 Wine prefix（Neutron 等）上**禁止** `wineboot -u`；不手跑 `install-ucrt-fwd.sh` / `fix-dll-case.sh`（mudhut provision 已覆盖）。

---

## 1. 现状缺口（含证据位置）

| 能力 | 现状 | 缺口 | 证据 |
|---|---|---|---|
| 装前证据 | 让人「去开网页查 AppDB/Bugzilla」 | 无脚本、无缓存、无离线降级 | `SKILL.md:65-70` |
| 装前计划 | `analyze-installer.sh` 只出 Markdown 报告 | 报告是给人看的，不是可执行计划 | `scripts/analyze-installer.sh`（§6 生成报告） |
| 案例复用 | 只能按软件名匹配 | 不能按症状 / 缺失 DLL / 安装器类型匹配 | `references/cases/README.md` |
| 装后验证 | 8 项全人工 | 无自动冒烟、无基线文件、无失败→层的映射 | `references/acceptance.md` |
| 装后修复 | 人工按表回退 | 无有界自动修复循环 | `SKILL.md` 阶段 2/3 |
| 自进化 | 7 步人工清单 | 无一键命令；**只记成功不记失败** | `references/evolution.md` |
| 知识上升 | 靠人判断 | 无「同一 gotcha ≥2 次 → 上升通用层」的机械判据 | 同上 |

**已确认的兼容点（设计必须处理）**

- `scripts/case-index.py` 的 `parse_frontmatter()` 是逐行 `key: value` 解析，**不支持 YAML 列表** → 新增 `signals:` / `gotchas:` 必须同步扩展解析。
- `evals/checks.json` 的键是 **expectation 完整文本**；含否定语义或只含软件名的断言必须显式加规则，否则会假绿/假红。
- `evals/evals.json` **无结尾换行**，`trigger-queries.json` **有** → 追加时必须保留各自约定（否则 diff 噪音）。
- `install.sh` 只复制 `SKILL.md` / `references` / `scripts` / `assets` / `evals` / `validate.sh` → 新增数据文件放 `scripts/` 会随 skill 分发；放仓库根不会。

---

## 2. 目标架构：一条可复现的数据流

```
软件名+版本 ──research-app.sh──▶ evidence.md          （证据：评级/bug/本地命中）
安装包      ──analyze-installer.sh --plan──▶ plan.json（计划：动作清单）
                    │                                   │
                    └──────────match-case.sh◀───────────┘   （按信号命中历史 case）
                                       │
                          apply-plan.sh（默认 dry-run → 确认 → 备份 → 执行）
                                       │
                                   启动器 / exe
                                       │
                              verify-app.sh ──▶ baseline.json + 判定
                                       │ 失败
                                       └─▶ --auto-fix（≤3 轮，单层，可回滚）
                                       │
                                  evolve.sh ──▶ case（含失败）+ 索引 + eval stub + 版本建议 + diff 摘要
                                       │
                              distill-check.py ──▶ 「该 gotcha 已出现 N 次，建议上升到 X」
```

每一步产物都是**文件**，可 review、可复现、可回滚；agent 不需要「记住流程」。

---

## 3. 逐项设计

### 3.1 `scripts/research-app.sh` —— 装前证据收集（G1）

**用法**

```
research-app.sh --app "<名称>" [--version <版本>] [--out <evidence.md>]
                [--offline] [--refresh] [--timeout 20]
```

**行为**

1. 本地优先：查 `references/compatibility.md`、`references/cases/`、`references/vendor-*.md`，命中即列出来源与行号。
2. 联网（默认开，`--offline` 强制关）：
   - AppDB：搜索应用条目与版本条目，取评级（Platinum→Garbage）、维护者、已知 workaround 摘要。
   - Bugzilla：`https://bugs.winehq.org/rest/bug?summary=<关键词>&status=ALL` 取摘要 + 状态 + 链接。
3. 缓存：`~/.cache/wine-pro-app-adapter/research/<slug>-<YYYYMMDD>.md`；`--refresh` 才重抓。
4. 降级：**解析失败必须显式标注「抓取失败，评级未知」**，绝不能输出猜测评级；离线时只输出本地命中 + 手动查询 URL。

**输出 `evidence.md` 结构**

```markdown
# <软件> <版本> 装前证据
- 抓取时间 / 模式（online|offline|cache）
## 1. 本地命中（cases / compatibility / vendor，含文件:行）
## 2. AppDB 评级（来源链接；抓取失败写「未知」）
## 3. Bugzilla 相关 bug（ID / 状态 / 摘要 / 链接）
## 4. 已知 workaround（逐条标注来源等级：official|community|tested）
## 5. 可行性判读（可尝试 / 预期困难 / 结构性无解 + 理由）
## 6. 未覆盖项（需要人工确认的问题）
```

**退出码**：`0` 有可用证据；`1` 无任何证据（本地与远端都空）；`2` 参数错误；`3` 联网失败但本地有命中（**非失败**）。

**验收**

- 对 Audition 2025 / AutoCAD 2025 / Origin 2025b 三个已有 case，输出的本地命中必须与 case 记录一致。
- 断网时退出码为 3 且 `evidence.md` 明确写「AppDB 评级未知」。
- 故意改坏 AppDB HTML 结构（用本地 fixture）时不得输出任何评级数字。

**风险**：AppDB 无官方 API，HTML 结构会变 → 解析器必须「失败即降级」，且所有远端结论标注来源等级，不当作官方结论。

---

### 3.2 `analyze-installer.sh --plan` + `scripts/apply-plan.sh` —— 计划与执行（G1/G2）

**新增数据文件 `scripts/plan-rules.json`**（随 skill 分发，纯数据，不执行代码）

```json
{
  "schema": 1,
  "rules": [
    {"match": {"import": "api-ms-win-crt-*"},
     "action": {"kind": "script", "cmd": "scripts/install-ucrt-fwd.sh --prefix {prefix}"},
     "layer": 1, "confidence": "tested", "why": "UCRT 转发器缺失 → 启动即 OOM / import_dll 失败"},
    {"match": {"import": "msvcp140.dll"},
     "action": {"kind": "winetricks", "verb": "vcrun2022"},
     "layer": 1, "confidence": "community"},
    {"match": {"import": "d3dx9_43.dll"},
     "action": {"kind": "winetricks", "verb": "d3dx9"}, "layer": 2, "confidence": "community"},
    {"match": {"import": "mscoree.dll"},
     "action": {"kind": "manual", "note": ".NET：先判版本再选 dotnet verb"}, "layer": 1},
    {"match": {"import": "*hasp*|*sentinel*"},
     "action": {"kind": "blocker", "note": "加密狗/许可驱动，Wine 无解"}, "layer": 0},
    {"match": {"installer": "dir-offline", "vendor": "adobe"},
     "action": {"kind": "manual", "note": "走 mudhut offline/download（绕开 32 位引导器）"}, "layer": 0}
  ]
}
```

规则键：`import`（小写 DLL 名，支持 `*` 通配）、`installer`、`arch`、`symptom`。动作类型枚举：`script` / `winetricks` / `dll_override` / `win_version` / `vdesk` / `manual` / `blocker`。

**`plan.json`（`--plan` 产物）**

```json
{
  "schema": 1,
  "generated_by": "analyze-installer.sh <版本>",
  "installer": {"path": "...", "type": "msi|nsis|inno|installshield|sfx|dir-offline|pe", "arch": "x86|x64|mixed"},
  "prefix": {"path": "...", "fs": "ext4|ntfs3|other"},
  "actions": [
    {"id": "ucrt-forwarders", "kind": "script", "cmd": "scripts/install-ucrt-fwd.sh --prefix {prefix}",
     "why": "import: api-ms-win-crt-*", "layer": 1, "confidence": "tested",
     "reversible": true, "fingerprint": "user.reg:DllOverrides:vcruntime140"}
  ],
  "unknown_imports": ["foo.dll"],
  "blockers": []
}
```

**`apply-plan.sh` 用法**

```
apply-plan.sh --plan plan.json [--prefix <path>] [--dry-run] [--apply --yes] [--only <id>...] [--skip <id>...]
```

**行为（安全是重点）**

1. **默认 `--dry-run`**：只打印将要执行的命令与理由，不写 prefix。
2. `--apply` 必须同时给 `--yes`（或交互确认）；执行前**先备份** `user.reg` / `system.reg`（时间戳后缀）。
3. **幂等**：每条动作带 `fingerprint`；已生效则跳过并打印「已满足」。
4. 遇到 `kind=blocker` → **拒绝继续**，退出码 3，并给出止损说明。
5. `kind=manual` 只打印，不执行。
6. 禁止：`sudo`、`wineboot -u`、杀进程、改 `limits.conf`；`winetricks` 不加 sudo。
7. 每条动作执行结果写入 `runs/<ts>/apply.json`（命令、退出码、是否回滚）。

**退出码**：`0` 全部成功或已满足；`1` 有动作失败；`2` 参数错误；`3` 存在 blocker（拒绝继续）。

**验收**

- 对三个已有 case 的安装包重新跑 `--plan`，动作清单不得与 case 里记录的修复步骤矛盾（尤其：Neutron/mudhut 路径**不得**出现 `install-ucrt-fwd.sh` / `fix-dll-case.sh`）。
- `--dry-run` 前后 prefix 的 `user.reg` mtime 与内容不变。
- 同一 plan 连续 `--apply` 两次，第二次全部「已满足」、无副作用。
- 注入含 `blocker` 的 plan → 退出码 3，prefix 未被修改。

---

### 3.3 `scripts/match-case.sh` + case frontmatter 扩展 —— 按信号复用（G1）

**case frontmatter 扩展**（`references/cases/_template.md`）

```yaml
status: untested        # working | partial | broken | blocked | untested   ← 新增 blocked
signals:                # 新增：YAML 列表
  - missing_dll:api-ms-win-crt-*
  - err:import_dll
  - installer:dir-offline
  - symptom:no-titlebar-buttons
gotchas:                # 新增：规范化标签，供 distill-check 用
  - ucrt-forwarders
  - ntfs3-prefix
```

`blocked` 语义：**结构性装不了 / 已止损**（如加密狗、32 位 loader 挂死）。失败与止损必须进索引，这是当前最大的信息浪费。

**`case-index.py` 必须同步修改**

- `parse_frontmatter()` 支持 `- key: value` 列表项（聚合为数组）；未知键忽略，不报错。
- 索引表新增 `Status`（含 `blocked`）与可选 `Signals` 列；`--check` / `--strict` 行为不变。

**`match-case.sh` 用法**

```
match-case.sh --plan plan.json [--log <运行日志>] [--top 5] [--json]
```

**匹配算法**

| 信号类型 | 来源 | 权重 |
|---|---|---|
| `missing_dll` / `import` | `plan.json` 的缺失与风险项 | 精确 3 / 通配 2 |
| `err` | 日志关键行（`import_dll`、`WM_SYSCOMMAND f012`、`GDI`、`dcomp` 等） | 精确 3 / 子串 2 |
| `installer` | `plan.json` 的安装器类型 | 2 |
| `symptom` | 用户描述映射到受控词表 | 2 |

输出：按得分排序的 case 列表 + **命中证据**（哪个信号命中哪一行）+ **environment 不匹配警告**（Wine 版本/GPU/会话不同必须显式提示「结论不可直接复用」）。

**退出码**：`0` 有命中；`1` 无命中（明确说「无相似案例，按五层通用流程」）；`2` 参数错误。

**验收**

- 用 Audition 的 `plan.json` 匹配，必须命中 `audition-2025`；用 Origin 的 OOM 日志匹配，必须命中 `origin-2025b`。
- 把 case 的 environment 改成不同 Wine 版本后，输出必须带不匹配警告。
- 三个现有 case 补齐 `signals` / `gotchas` 后，`case-index.py --check` 与 `--strict` 仍通过。

---

### 3.4 `scripts/verify-app.sh` —— 自动冒烟与基线（G2）

**用法**

```
verify-app.sh --prefix <path> --exe <path> [--launcher <脚本>]
              [--samples 5] [--interval 5] [--timeout 120]
              [--out <baseline.json>] [--no-nobus] [--auto-fix] [--max-rounds 3]
```

**自动项与判据**

| # | 项 | 判据 | 失败回退层 |
|---|---|---|---|
| A1 | `import_dll` 错误数 | `= 0` | 1 |
| A2 | 模块数（去重 DLL） | `≥ 100`（约 40 = 卡在依赖加载） | 1 |
| A3 | RSS 斜率 | 采样 5 次 / 间隔 5s；斜率 `≥ 20 MiB/s` 且单调上升 → fail；`< 2 MiB/s` → pass；中间 → partial（延长采样） | 1 / 3 |
| A4 | 进程存活 | 采样窗口内主进程未退出 | 1 / 5 |
| A5 | 窗口已映射 | 有 `wmctrl`/`xprop` 且为 X11 时判定；**Wayland 或工具缺失 → `skipped`，不得判 pass** | 3 |
| A6 | app_id | 与 `.desktop` 名一致；Wayland 下从会话日志取，取不到 → `skipped` | 4 |
| A7 | 退出码 | 正常退出为 0；OOM/崩溃非 0 | 1 / 5 |

> **A3 阈值是初始值，必须用现有 3 个 case 的实测曲线校准后再定稿**（Origin 的 OOM 约 850 MiB/s，Audition 稳定在 ~920 MiB）。

**人工项（脚本只列清单，不代判）**：界面语言、三按钮可点、登录/激活页、一次代表性核心功能、保存→关闭→重开、导出。

**`baseline.json`**

```json
{
  "schema": 1,
  "app": {"name": "...", "exe": "...", "prefix": "..."},
  "env": {"wine": "...", "kernel": "...", "gpu": "...", "session": "wayland", "date": "2026-12-09"},
  "auto": {
    "modules": {"value": 187, "threshold": ">=100", "pass": true},
    "import_dll_errors": {"value": 0, "threshold": "==0", "pass": true},
    "rss_mib": {"samples": [920, 925, 918, 921, 919], "slope_mib_per_s": 0.05, "pass": true},
    "process_alive": {"value": true, "pass": true},
    "window_mapped": {"value": null, "pass": null, "skipped_reason": "wayland/no wmctrl"},
    "app_id": {"value": "neutron-audition-au2025", "pass": true, "source": "session-log"},
    "exit_code": {"value": null, "pass": null}
  },
  "manual_required": ["ui_language", "titlebar_buttons", "activation_page", "core_function", "save_export"],
  "verdict": "auto-pass | auto-fail | partial",
  "failed_layers": []
}
```

**退出码**：`0` 自动项全通过；`1` 有自动项失败；`2` 参数错误；`3` **只能部分判定**（存在 `skipped` 且无 fail）——与 `probe-32bit.sh` 的「无法判定」语义一致，**不等于失败**。

**纪律**

- 采样与进程判定必须避开 `pgrep -f` 自匹配（用 `[.]` 或按 `/proc/<pid>/exe` 匹配）。
- 任何 `skipped` 项不得写成 pass；报告里必须区分「自动通过 / 自动失败 / 无法判定 / 待人工确认」。
- 不得声称看过界面。

**验收**

- 对已跑通的 Audition prefix 重跑：verdict = `auto-pass` 或 `partial`，A1=0、A2≥100、A3 pass、A6 与 `.desktop` 一致。
- 对一个故意缺 UCRT 转发器的 prefix：A1>0 且 `failed_layers` 含 1。
- Wayland 无 `wmctrl` 时 A5 必须 `skipped`，verdict 不得为 `auto-pass`（应为 `partial`）。

---

### 3.5 `verify-app.sh --auto-fix` —— 有界自动修复（G2）

**白名单动作**（只允许可逆、已在 plan-rules 中定义的动作）

`install-ucrt-fwd.sh` / `fix-dll-case.sh --apply` / `dll_override`（写 `user.reg`）/ `win_version` / `vdesk` 尺寸调整 / `wine-nobus` 包装。

**禁止动作（硬编码拒绝）**

`wineboot -u`、`sudo`、杀用户进程、改 `limits.conf`、mask 系统服务、`ptrace_scope`、任何激活绕过工具。

**循环规则**

1. **最多 3 轮**（`--max-rounds`），达上限即停并输出「需人工介入」。
2. **每轮只改一层**（按 `failed_layers` 的最小层优先）。
3. 每轮改完**必须重跑 A1/A2**（与 acceptance「一次只改一层」一致）。
4. 本轮未改善 → **回滚本轮**（恢复 `user.reg` 备份 / 撤销该动作），再试下一层。
5. 每轮写 `runs/<ts>/fix-<n>.json`（动作、命令、退出码、前后 A1/A2/RSS），供 `evolve.sh` 直接引用。

**退出码**：同 3.4，另加 `4` = 达到轮数上限仍未通过。

**验收**

- 构造缺 UCRT 的 prefix：`--auto-fix` 一轮内 A1 归零。
- 构造无法自动修复的故障（如缺 `.NET`）：3 轮后退出码 4，且 prefix 状态与开始时一致（无残留改动）。
- 日志中不得出现禁止动作。

---

### 3.6 `scripts/evolve.sh` —— 一键自进化（G3）

**用法**

```
evolve.sh --run-dir runs/<ts> --app "<名称>" --slug <slug> --status <working|partial|broken|blocked>
          [--bump <patch|minor>] [--dry-run]
```

**步骤**

1. **建/更新 case**：从 `_template.md` 生成；**已存在则只覆盖自动段落**（结论/验证/更新记录），保留人工写的「根因 / 边界」内容（用标记块分隔）。
2. 自动填入：`environment`（从 `baseline.json` 的 env）、`installer` / `prefix`（从 `plan.json`）、`signals`（从 plan + 日志关键行）、`gotchas`（从命中的规则 id）、验证表（从 `baseline.json`）、`last_verified`。
3. **失败也建 case**：`status: blocked | broken` 时必须写「止损判据」——下次遇到同类软件如何在 5 分钟内判定无解。
4. `python3 scripts/case-index.py --write`。
5. **追加 eval stub**：向 `evals/evals.json` 追加一条（保留**无结尾换行**约定）；若新断言含否定语义或只含软件名 → 打印 TODO，提示必须在 `evals/checks.json` 加显式规则（键为 expectation 全文）。向 `trigger-queries.json` 追加样本（保留**有结尾换行**约定）。
6. 跑 `./validate.sh` 与 `./evals/run-evals.sh`；失败则**中止**并保留现场。
7. **版本**：`--bump` 显式给才改 `SKILL.md` 的 `metadata.version` 并在 `CHANGELOG.md` 生成条目；默认只在 `CHANGELOG.md` 写 `## [Unreleased]` 草稿。
8. 打印 `git status --short` + `git diff --stat` 摘要，提示「**待人工 review**」。
9. **绝不执行 `git commit` / `git push` / `git config`**。

**自检（写入前拒绝）**

- case 内不得出现密钥 / 账号 / 邮箱 / token / 许可证序列号。
- 不得出现 `UNPP`、`sudo`、破坏性命令。
- 个人绝对路径替换为占位符（`{prefix}` / `{exe}`）。

**退出码**：`0` 完成；`1` 门禁未通过；`2` 参数错误；`3` 自检拒绝（内容不合规）。

**验收**

- 用一次真实 run-dir 跑通：产出 case + 索引更新 + eval stub，`validate.sh` 与 `run-evals.sh` 全绿，`git status` 只有预期文件被改。
- 重复执行同一 run-dir：**幂等**（不重复追加 eval、不重复写更新记录）。
- 含 token 的输入 → 退出码 3，仓库无任何写入。

---

### 3.7 `scripts/distill-check.py` —— 知识上升提示（G3）

**口径**：读所有 case 的 `gotchas:` 规范化标签（比自由文本可靠），统计出现次数。

**输出**

- 出现 `≥2` 次 → 建议上升到通用层，给出**候选位置**（`methodology` / `diagnostics` / `vendor-*` 的具体章节）。
- 出现 `≥3` 次 → 建议补一条 eval 断言。
- 只打印建议，**不改任何文档**。

**退出码**：`0` 无建议；`1` 有建议（便于 CI 提示）；`2` 解析错误。

**验收**：给三个现有 case 补 `gotchas` 后，`ucrt-forwarders` / `vdesk` 这类跨软件项应被提示；产品专属项（如 CATIA `ClientSideGraphics=N`）**不得**被提示上升。

---

## 4. 需要改动的现有文件（只列改动点，不含实现）

| 文件 | 改动 | 风险 | SKILL.md token 影响 |
|---|---|---|---|
| `SKILL.md` | 阶段 0 加 `research-app.sh` + `match-case.sh`；阶段 1 加 `--plan` / `apply-plan.sh`；阶段 5 加 `verify-app.sh` + `evolve.sh` 为**硬性步骤** | 低 | +200~300（余量约 950） |
| `references/scripts.md` | 新增 5 个脚本条目 + `plan-rules.json` 说明 | 低 | 0 |
| `references/acceptance.md` | 拆成「自动项 / 人工项」，指向 `baseline.json` | 低 | 0 |
| `references/evolution.md` | 7 步清单改为「`evolve.sh` 一条命令 + 人工 review」；明确失败 case 一等公民 | 中（语义变化） | 0 |
| `references/cases/_template.md` | 加 `signals` / `gotchas` / `blocked` | 低 | 0 |
| `scripts/case-index.py` | frontmatter 支持列表；索引加 Status/Signals 列 | **中（解析器改动，必须回归 `--check`/`--strict`）** | 0 |
| `scripts/analyze-installer.sh` | 新增 `--plan`，其余行为不变（默认仍只出 Markdown） | 中 | 0 |
| `evals/evals.json` / `checks.json` / `trigger-queries.json` | 每项能力 ≥1 条断言 + 触发样本；否定语义断言必须配 `checks.json` 规则 | 中 | 0 |
| `validate.sh` | 新增：`plan-rules.json` schema 校验、case 新字段校验、新脚本可执行位与 shellcheck | 低 | 0 |
| `.github/workflows/ci.yml` | 已跑 validate + evals + shellcheck，**无需改**（确认即可） | — | 0 |

---

## 5. 分期实施与每期验收

| 期 | 内容 | 交付 | 验收 |
|---|---|---|---|
| **P1 覆盖** | 3.1 + 3.2 + 3.3 | `research-app.sh`、`--plan` + `apply-plan.sh` + `plan-rules.json`、`match-case.sh`、case 字段扩展 + `case-index.py` 改造 | 三个已有 case 回归一致；`--dry-run` 不写 prefix；`case-index.py --check/--strict` 通过 |
| **P2 能用** | 3.4 + 3.5 | `verify-app.sh`（含 `--auto-fix`）、`baseline.json` | Audition prefix 复跑 verdict 合理；缺 UCRT 场景一轮修好；不可修场景 3 轮后无残留 |
| **P3 进化** | 3.6 + 3.7 | `evolve.sh`、`distill-check.py` | 一次真实 run-dir 端到端；幂等；含 token 输入被拒；门禁全绿 |

每期单独授权、单独提交，**不自动 commit/push**。

---

## 6. 风险与回滚

| 风险 | 缓解 | 回滚 |
|---|---|---|
| AppDB HTML 变化导致误判评级 | 解析失败即降级为「未知」；所有远端结论标来源等级；带缓存 | 删缓存重跑；`--offline` 只用本地 |
| `apply-plan` 装错 verb | 默认 dry-run；先备份 `user.reg`/`system.reg`；幂等 fingerprint；blocker 拒绝 | 恢复备份的 `user.reg` |
| `--auto-fix` 越修越乱 | 白名单 + 最多 3 轮 + 单层 + 每轮回滚 + 禁破坏性动作 | 恢复备份；`runs/<ts>/fix-*.json` 记录了每轮动作 |
| Wayland 下窗口/app_id 判不了 | `skipped` 而非 pass；用会话日志补证 | — |
| case 膨胀与过期 | 180 天 stale + `--strict`；`distill-check` 提示合并 | — |
| SKILL.md 超 token | 逻辑全部下沉，SKILL.md 只加入口行 | 压缩入口措辞 |
| 自进化「越用越自信地犯错」 | 人工门禁不自动提交；来源分级；跨环境复用前必须重验 | `git checkout` 单文件 |

---

## 7. 待你拍板的三个默认值（我已给建议）

1. **`research-app.sh` 默认是否联网？** 建议**默认联网 + 自动缓存**，`--offline` 显式关闭（离线时退出码 3，不算失败）。
2. **`--auto-fix` 默认是否开启？** 建议**默认关闭**，必须显式 `--auto-fix`（写 prefix 有副作用）。
3. **失败 / 止损是否进 `cases/` 索引？** 建议**进**（`status: blocked | broken`），这是当前最大的信息浪费。

---

## 8. 一句话

把「靠人记住流程」换成「靠文件与命令」：证据 → 计划 → 执行 → 自动验证 → 有界修复 → 一键沉淀（含失败）→ 上升通用层；**agent 观察与记录，人判断与合并**。
