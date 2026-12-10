# Agent 协议：三态、自主性与 run-dir

> 2.6 的核心变化：流程不靠 agent 记忆，而靠**文件产物**推进。每个阶段都写一个 JSON，
> 下一步只读产物是否存在，不靠上下文。

## 目录

- [1. 三态判定](#1-三态判定)
- [2. 自主性分级](#2-自主性分级)
- [3. run-dir 契约](#3-run-dir-契约)
- [4. 阶段与产物](#4-阶段与产物)
- [5. NEXT / ASK 输出契约](#5-next--ask-输出契约)
- [6. 停止与升级给人](#6-停止与升级给人)

## 1. 三态判定

所有判定只能是三者之一：

| 值 | 含义 | 允许的动作 |
|---|---|---|
| `pass` | 有量化证据证明通过 | 进入下一阶段 |
| `fail` | 有量化证据证明失败 | 停下、定位层、修复或止损 |
| `undetermined` | 缺前提/工具，无法判定 | **问人或补前提**，不得写成 pass/fail |

`undetermined` 不是失败，也不是通过。典型来源：Wayland 下无 `xdotool`（窗口项）、
prefix 缺 `syswow64`（32 位探针退出码 3）、缺 `vulkaninfo`（GPU 项）。

## 2. 自主性分级

| 级别 | 允许动作 | 例子 |
|---|---|---|
| `auto` | 只读、dry-run、快照 | `gate.sh`、`plan.sh`、`--dry-run`、`snapshot-prefix.sh` |
| `ask` | 写 prefix、装 verb、换 GPU、重启 wineserver | `apply-plan.sh --apply`、`patch.sh apply --yes`、`--auto-fix` |
| `never` | 任何情况下都不做 | `wineboot -u`（定制 prefix）、`sudo`、杀用户进程、`rm -rf`、绕过授权/DRM、自动 `git commit`/`push` |

写操作前必须：备份 `user.reg`/`system.reg` → 打快照（L1 及以上）→ 记录账本。
一次只改一层；改完立刻重跑验证，没改善就回滚本轮。

## 3. run-dir 契约

位置：`~/.local/state/wine-pro-app-adapter/runs/<slug>-<YYYYmmdd-HHMMSS>/`

| 文件 | 产生者 | 作用 |
|---|---|---|
| `route.json` | `route.sh` | 软件名、installer、prefix、stage、历史阶段 |
| `gate.json` | `gate.sh` | 三态判决（go/no-go/undetermined）+ 检查项 + blockers |
| `facts.json` / `evidence.md` | `analyze-installer.sh` | 安装包静态事实 / 可读报告 |
| `cases.json` | `match-case.py` | 按信号命中的历史 case |
| `plan.json` | `plan.sh` | 可执行步骤 / 人工项 / 阻断 / 建议补丁 |
| `apply.json` | `apply-plan.sh` | 每条动作的结果、fingerprint、备份路径 |
| `patches.json` | `patch.sh` | 已应用补丁账本（run-dir 级） |
| `baseline.json` | `verify-app.sh` | 自动冒烟数字与 verdict |
| `deliver.json` | `deliver.sh` | 启动器/.desktop/图标/app_id 与交付状态 |
| `fix-<n>.json` | `verify-app.sh --auto-fix` | 每轮修复前后对比 |
| `evolve.json` | `evolve.sh` | case/eval/门禁结果 |
| `decisions.md` | 人/agent | 每次人工决策（时间 + 问题 + 结论） |
| `logs/` | 所有脚本 | 原始日志；失败时先看这里 |

## 4. 阶段与产物

```
gate.json → plan.json → apply.json → baseline.json → deliver.json → evolve.json
```

- 没有 `gate.json` 不允许做计划；`verdict=no-go` 不允许继续。
- 没有 `plan.json` 不允许执行；apply 默认 dry-run。
- `baseline.json` 不存在时不能宣布“装好了”。
- `deliver.json` 不存在时不能宣布“交付了”（`--skip` 也会留 `status=skipped`）。
- 失败/止损也要走到 `evolve.sh --status blocked|broken`，这是最值钱的记录。

## 5. NEXT / ASK 输出契约

每个脚本结尾必须打印：

```
== NEXT ==
下一步 : <可复制命令>
该读   : <文件/章节>
若失败 : <处置>
禁止   : <本阶段最容易犯的错>
```

需要人拍板时打印：

```
== ASK ==
现状  : <证据>
选项  : (1) ... (2) ... (3) ...
建议  : <推荐项与理由>
不做  : <明确不做什么>
```

## 6. 停止与升级给人

以下情况必须停手并如实报告，不得“再试一次”：

- 闸门 `no-go`（关键项 fail）。
- 关键项 `undetermined` 且缺前提（问人补前提或确认）。
- 计划含 `blocker`（加密狗/内核驱动/反作弊）。
- `--auto-fix` 3 轮无改善（退出码 4）。
- 同一动作连续两次失败，且日志没有新信息。
- `verify-app.sh` 自动项明显误判（如采样窗口套错、app_id 取自错误名称）时，人可提供
  `--manual-evidence <文件> --accept-auto-fail`。这只把 `auto-fail` 降为 `partial`、
  保留 `failed_layers`；`evolve` 只能按 `partial` 沉淀，**不能**写成 `working`。

报告格式：现象 → 证据（文件:行/日志片段）→ 已尝试 → 判定（三态）→ 需要人做什么。
**绝不**把 `undetermined` 写成 pass，也绝不声称看过界面。
