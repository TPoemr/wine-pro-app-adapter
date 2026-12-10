# 自进化协议（证据驱动，人工门禁）

“自进化”不是让 agent 自己改仓库并推送，而是让**每次真实适配都留下结构化证据**，下次遇到同软件/同症状时能直接复用，并且旧结论会被复核。

## 三个层次

1. **案例库（cases/）**：每个真实适配一份，记录环境、症状、根因、修复、验证、置信度、复核日期。`cases/README.md` 是索引，由 `scripts/case-index.py` 生成。
2. **通用层（references/）**：五层关卡、诊断手册、厂商文档。只有跨软件成立的经验才上升到这里。
3. **回归层（evals/）**：每个真实 bug 至少加一条 eval 断言，防止“修好了又退化”。

## 每次真实安装后的固定动作（2.6：一条命令）

1. **跑完整流程留下 run-dir**：`route.sh` → `gate.sh` → `plan.sh` → `apply-plan.sh` →
   `verify-app.sh`。run-dir 里已有 `gate.json` / `plan.json` / `apply.json` / `baseline.json`。
2. **一键沉淀**：

   ```bash
   scripts/evolve.sh --run-dir <run-dir> --app "<名称>" --slug <slug> \
       --status <working|partial|broken|blocked>
   ```

   它会：生成/更新 case（只覆盖 `<!-- auto:* -->` 段，保留人工写的「症状/根因/边界」）→
   更新索引 → 追加 eval stub 与 trigger 样本（按 slug 幂等）→ 跑 `validate.sh` 与
   `evals/run-evals.sh` → 打印 `git status` / `diff --stat`。
3. **人工复核**：补 case 的「症状/根因/边界」；确认 `status` 不是把 skipped 写成 pass。
4. **版本**：需要发布时加 `--bump patch|minor`（改 `SKILL.md` 版本并写 CHANGELOG）；
   默认只在 `CHANGELOG.md` 的 `[Unreleased]` 下记草稿。
5. **安装/分发**：`./install.sh --agent <target>`；需要时重建 zip。
   **提交和推送由人确认**，`evolve.sh` 绝不自动 `git commit` / `push`。

## 失败与止损也是一等公民

`status: blocked | broken` 的 case 必须写「止损判据」：下次遇到同类软件，如何在 5 分钟内
判定无解（看哪个导入表 DLL、哪个内核驱动、哪个 AppDB Garbage 结论），而不是再试一整晚。
`evolve.sh` 会从 `gate.json` 的 blockers 自动填这一段。

## 知识上升（distill-check）

```bash
python3 scripts/distill-check.py            # 退出码 1 = 有上升建议（不是错误）
```

统计所有 case 的 `gotchas:` 规范化标签：出现 ≥2 次提示上升到通用层，≥3 次提示补 eval 断言；
带 `vendor:` 前缀的产品专属标签一律不提示上升。**它只打印建议，不改任何文档。**

## 置信度阶梯

| 级别 | 含义 | 进入通用层？ |
|---|---|---|
| `tested` | 本项目在一套明确环境下实测通过 | 只能作为“本环境配方” |
| `community` | 2+ 个独立环境/来源复现 | 可作为社区建议 |
| `official` | 厂商/上游官方文档或声明 | 可直接依赖 |
| `stale` | 超过 180 天未复核 | 先复核再使用 |

- 一次实测永远不等于“通用”。跨 GPU/发行版/Wine 版本复用前，重新验证。
- `case-index.py --check` 会标出过期 case；`--strict` 会把过期当失败。

## 门禁与安全

- 不记录密钥、许可证、账号、激活绕过工具；不写 UNPP 用法。
- 不自动 `git commit` / `git push`；不自动改 main；由人 review。
- 不把 destructive 系统改动（mask udisks2、持久化 ptrace_scope=0）写进默认流程；只作为最后手段并带恢复命令。
- 新增/修改脚本必须 shellcheck 通过，且保留 `set -uo pipefail` 纪律。
- 新增 reference 超过 100 行要加带锚点目录；不要在 reference 之间形成深层引用链。

## 上游事实跟进（2.8）

方法论不追版本；命令、支持矩阵、运行时状态要追。上游是 beta 时，一周可能好几个版本。

- 每次 `scripts/upstream-check.sh` 报漂移：先读它生成的变更摘要（README 命令面/release notes diff）和点名的章节，再重跑受影响 case，最后才更新 `scripts/data/upstreams.json` 的 `observed` / `tested_baseline` / `checked_at`。
- `route.sh` / `plan.sh` 只读本地缓存提示，不联网、不停流程；`validate.sh` 永不联网。
- `evolve.sh` 会把当时的 `upstream:` 快照和 `wine_build` 写进 case frontmatter——以后能判断「这个结论是哪个运行时时代测的」。
- `scripts/support-matrix.py` 从 case 生成支持矩阵；`validate.sh` 强制 `tested_baseline` 至少有一个版本匹配、未过期的 `working|partial` case 作证据。
- 补丁生命周期：`status: retired` + `applies_to.runtime_min/max`；超出范围的补丁默认拒绝，退役保留历史（`patching` §7）。
- 基线只认实测：`tested_baseline` 必须来自跑通并验收过的运行时，不能把最新版当成已支持。
- 不允许为了让检查变绿而改 `observed`；漂移是信息，不是错误。
- GitHub Actions 每周跑一次漂移检查并开/更新 issue；它不自动改文档、推基线或升级 prefix。

## 评价指标

- case 数量、`tested` 占比、过期 case 数量；
- `metrics.py` 的首次成功率、平均 ASK、case 复用率、失败→定位耗时中位数、复发率；
- `validate.sh` / `evals` 通过率；
- 同类问题复发次数（用 eval 回归锁）；
- 每个 case 的 environment 覆盖（AMD/NVIDIA、Wayland/X11、Wine 版本）。

## 一句话

**Agent 负责观察、记录、提 PR；人负责判断、合并、发布。** 这样 skill 才会越用越准，而不是越用越自信地犯错。
