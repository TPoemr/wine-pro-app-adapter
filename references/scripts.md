# 脚本速查

| 脚本 | 用途 | 关键参数 |
|---|---|---|
| `route.sh` | 唯一入口：建 run-dir、判定阶段、打印 NEXT | `--app` `--installer` `--prefix` `--resume` `--json` |
| `gate.sh` | 环境闸门：三态判决，写 `gate.json`（含 WoW64/noexec/lib32/CJK 与 Neutron 运行时归属检查） | `--prefix` `--installer` `--run-dir` `--wine` `--skip-32bit` |
| `plan.sh` | 预检+案例匹配+资料检索 → `plan.json` | `--run-dir` `--app` `--installer` `--prefix` `--offline` |
| `apply-plan.sh` | 执行计划（默认 dry-run、备份、幂等） | `--plan` `--prefix` `--apply --yes` `--only` `--skip` |
| `patch.sh` | 补丁库：list/suggest/apply/undo/verify；支持退役与适用范围 | `--id` `--prefix` `--gate` `--log` `--yes` `--allow-outdated` `--allow-retired` `--all` |
| `verify-app.sh` | 自动冒烟：启动+采样+判定 → `baseline.json`；支持人工证据降级 | `--prefix` `--exe` `--launcher` `--wine` `--app-id` `--auto-fix` `--manual-evidence` `--accept-auto-fail` |
| `deliver.sh` | 交付：启动器 + .desktop + 图标 + deliver.json | `--run-dir` `--app` `--prefix` `--exe` `--app-id` `--icon` `--skip` `--yes` |
| `evolve.sh` | 一键沉淀：case+索引+eval+门禁+版本建议 | `--run-dir` `--app` `--slug` `--status` `--bump` `--dry-run` |
| `snapshot-prefix.sh` | rsync 硬链接快照 / 恢复 | `--prefix` `--name` `--list` `--restore` `--keep` |
| `match-case.py` | 按信号给历史 case 打分 | `--facts` `--app` `--symptom` `--top` `--json` |
| `research-app.sh` | 本地 vendor/case 检索 + 指定 URL 抓取 | `--app` `--url` `--record` `--offline` |
| `upstream-check.sh` | 核对 Neutron / Mud Hut / neutron-wine 快照；生成 README / release notes 变更摘要 | `--offline` `--refresh` `--json` `--no-delta` `--ttl-hours` `--stale-days` |
| `support-matrix.py` | 从 case 生成软件 × 运行时支持矩阵；`--check` 要求基线有证据 | `--json` `--check` `--fresh-days` |
| `distill-check.py` | 知识上升提示（只读） | `--cases-dir` `--min-count` `--json` |
| `metrics.py` | 统计 run-dir：阶段、判决、补丁、修复轮次 | `--runs-dir` `--last` `--json` |
| `analyze-installer.sh` | 安装前预检：解包+依赖分析+风险报告；识别 Autodesk ODIS（CER/DDA） | `--file` `--out` `--facts` `--plan` `--keep` |
| `wine-env-probe.sh` | 环境探测与就绪检查（含 32 位实跑判决） | `--prefix` `--exe` |
| `probe-32bit.sh` | 32 位能力实跑探针（唯一可信判据） | `--wine` `--prefix` `--timeout` |
| `install-ucrt-fwd.sh` | 装 UCRT API-set 转发器 | `--prefix` `--dry-run` |
| `fix-dll-case.sh` | 补 DLL 大写名硬链接 | `--prefix` `--apply` `--extra` |
| `wine-nobus.sh` | 规避 D-Bus 锁反转死锁 | 直接包装 wine 命令 |
| `diag-dll-load.sh` | 统计 DLL 重复加载与缺失 | `--prefix` `--exe` `--timeout` |
| `diag-thread-stack.sh` | 卡死时抓线程等待点 | `--process` `--twice` |
| `diag-window-click.sh` | 抓窗口点击命中事件 | `--prefix` `--exe` `--vdesk <名字,WxH>` |
| `new-app-launcher.sh` | 生成新软件启动器 | `--name` `--prefix` `--exe` `--vdesk <WxH>` `--arch` |
| `new-case.sh` | 从模板新建一个实测案例 | `--app` `--slug` |
| `case-index.py` | 生成/校验 `cases/README.md` 索引 | `--write` / `--check` / `--strict` |

注意 `--vdesk` 格式不同：`diag-window-click.sh` 要 `<名字,WxH>`，`new-app-launcher.sh` 只要 `<WxH>`。

诊断脚本的判读规则写在各自脚本顶部注释和 `diagnostics.md` 里。

## 数据文件（随 skill 分发，纯数据不执行）

| 文件 | 内容 |
|---|---|
| `scripts/data/plan-rules.json` | 导入表/安装器类型 → 确定性动作（script/winetricks/manual/blocker） |
| `scripts/data/patches.json` | 经验补丁库（L0/L1/L2、副作用、undo、触发条件） |
| `scripts/data/error-signatures.json` | 日志/症状/gate 告警 → 层/处置建议（`patch.sh suggest` 直接消费） |
| `scripts/data/upstreams.json` | 上游事实快照：观察版本、验证基线、受影响文档（`upstream-check.sh` 消费，route/plan 只读缓存） |

改这些文件后必须跑 `./validate.sh`（schema、id 唯一、动作类型合法、引用的脚本存在）。

## UCRT 脚本的下载来源

`install-ucrt-fwd.sh` 下载的是 **VC++ 2015 redist**（winetricks `vcrun2015` 同款）来提取 UCRT API-set 转发器，并做 SHA-256 校验。它不是“完整 2015-2022 运行时”的替代品：

- 只要 UCRT 转发器：本脚本足够。
- 需要完整 VC++ 2015-2022 运行时：用 `winetricks -q vcrun2022`，或交给 mudhut 的 `microsoft` provision。
- 不要因为脚本注释里出现“2015”就以为它会把 2022 的 msvcp140 全装一遍。
