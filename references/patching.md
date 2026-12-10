# 补丁层：分层、账本与回滚

> 2.6 把“补丁”做成可审计的数据动作：默认 dry-run、写前快照、账本可 undo、失败有界回滚。

## 目录

- [1. 两个执行器](#1-两个执行器)
- [2. 补丁分层](#2-补丁分层)
- [3. 安全流程](#3-安全流程)
- [4. 自动修复边界](#4-自动修复边界)
- [5. 回滚矩阵](#5-回滚矩阵)
- [6. 硬性禁止](#6-硬性禁止)
- [7. 生命周期：applies_to 与退役](#7-生命周期applies_to-与退役)

## 1. 两个执行器

| 工具 | 输入 | 用途 |
|---|---|---|
| `scripts/apply-plan.sh` | `plan.json` 的 `steps` | 执行导入表/安装器规则推导出的动作（script / winetricks） |
| `scripts/patch.sh` | `patches.json` 补丁库 | 应用经验补丁（注册表、DLL、vdesk、环境文件） |

两者都：**默认 dry-run**、写前备份、按 fingerprint 幂等、遇 blocker 拒绝继续。
`plan.json` 里的 `patch_suggestions` 只是建议，真正应用仍走 `patch.sh apply --id`。
`patch.sh suggest` 同时匹配 `patches.json` 和 `error-signatures.json`：有自动补丁的列补丁，
没有补丁的（如缺 32 位 gnutls、图形驱动）直接给出层号与处置建议；`--json` 输出纯 JSON。

## 2. 补丁分层

| 层 | 改动 | 风险 | 回滚 |
|---|---|---|---|
| L0 | 环境文件、门控、提示 | 低 | undo 恢复备份文件 |
| L1 | `user.reg`、复制 DLL、硬链接 | 中 | 快照 + 账本 undo |
| L2 | 生成 winelib shim | 高（实验） | 必须 `--allow-shim`，不保证加载 |
| L3 | 改 Wine 源码重编译 | 不做 | 不属于本 skill |

约定：**一次只改一层**。L1 写注册表前必须确认该 prefix 没有 Wine 进程在跑，
否则进程退出时会覆盖 `user.reg`（`patch.sh` 直接拒绝，退出码 3）。

## 3. 安全流程

```bash
scripts/apply-plan.sh --plan plan.json --prefix <P>          # 默认 dry-run
scripts/apply-plan.sh --plan plan.json --prefix <P> --apply --yes
scripts/patch.sh apply --id <id> --prefix <P>                # 默认 dry-run
scripts/patch.sh apply --id <id> --prefix <P> --yes
```

1. 先看清单：命令、理由、层、置信度、副作用、是否已满足。
2. 备份：`apply-plan.sh` 把 `user.reg`/`system.reg` 复制到 `run-dir/backup-<ts>/`；
   `patch.sh` 在 L1+ 前调用 `snapshot-prefix.sh`（rsync 硬链接，秒级、省空间）。
3. 执行并记录：`apply.json` / `.wine-patches/ledger.json`。
4. 立刻验证：`scripts/verify-app.sh`；没改善就回滚，不叠加下一个补丁。

## 4. 自动修复边界

`verify-app.sh --auto-fix` 默认关闭。开启后：

- 白名单：`install-ucrt-fwd.sh`、`fix-dll-case.sh --apply`（仅第 1 层）。
- 最多 3 轮；每轮只改一层；每轮先备份 `user.reg`/`system.reg`。
- 本轮无改善 → 恢复本轮备份，停止。
- 定制 Wine / Neutron prefix：**拒绝自动改**（natives 归运行时账本管理），退出码 4。
- 轮次用尽仍失败：退出码 4，prefix 保持与开始时一致（无残留改动）。

## 5. 回滚矩阵

| 场景 | 首选回滚 | 命令 |
|---|---|---|
| 单条补丁 | 账本 undo | `patch.sh undo --id <id> --prefix <P> --yes` |
| 计划动作 | 恢复注册表备份 | 复制 `run-dir/backup-*/user.reg` 回 prefix |
| 多次改动 | 快照整体恢复 | `snapshot-prefix.sh --prefix <P> --restore <snap> --yes` |
| 图标主题 | 恢复 `index.theme.bak-*` | 手工复制回用户 hicolor |

**不要**用 `wineboot -u` 当回滚手段：定制 prefix 上它会 revert patched builtin
（`dwrite`/`dcomp`/`dxcore`），图形栈退回原状。

## 6. 硬性禁止

`wineboot -u`（定制 prefix）、`sudo`、杀用户进程、`rm -rf`、改应用二进制、
激活/DRM 绕过工具（含 UNPP）、自动 `git commit`/`push`。
以上任一项出现在 plan 或日志里，停止并报告。

## 7. 生命周期：applies_to 与退役

补丁不是永久真理。上游修好后，旧补丁继续存在会污染判断，所以补丁库支持生命周期字段：

| 字段 | 取值 | 作用 |
|---|---|---|
| `status` | `active`（默认）/ `retired` | `retired` 不出现在 `suggest`；`list` 默认隐藏，`--all` 才显示；`apply` 拒绝，除非 `--allow-retired` |
| `applies_to.runtime_min` / `runtime_max` | 如 `11.10-200` / `11.10-240` | 运行时超出范围时，`plan` 退出码 3、`apply` 拒绝，除非 `--allow-outdated` |

运行时版本按 `NEUTRON_WINE_VERSION`（环境变量或 prefix 的 `neutron-env.conf`）判定；判不出来时只提示、不阻拦（undetermined）。

**退役的正确顺序**：

1. 在新 runtime 上留一个“不应用该补丁也能跑”的 case，`wine_build` 写实际版本。
2. 给补丁加 `applies_to.runtime_max`（最后验证适用的版本）。
3. 确认没有回归后，把 `status` 改成 `retired`，在 `source` 里写清新版本下的证据。
4. 不要直接删除补丁数据——退役保留历史，也方便回滚判断。

`--allow-outdated` / `--allow-retired` 只用于“确认行为仍未变”的兜底；用了要在 case 或 run-dir 里留痕。
