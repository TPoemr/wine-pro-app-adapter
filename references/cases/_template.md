---
app: "{{APP}}"
slug: "{{SLUG}}"
vendor: ""
version: ""
status: untested        # working | partial | broken | blocked | untested
confidence: tested      # tested | community | official | stale
last_verified: 2026-01-01
environment: ""         # distro/kernel + Wine build + GPU + session
wine_build: ""          # 运行时版本（如 11.10-240），support-matrix.py 用它比对基线
upstream: ""            # 上游快照（evolve 自动填）：Neutron / Mud Hut / neutron-wine 版本 + 日期
installer: ""           # MSI/NSIS/Adobe CC/mudhut/...
prefix: ""              # path + filesystem
signals:                # 供 match-case.py 按信号匹配
  - installer:offline-dir
gotchas:                # 规范化标签，供 distill-check.py 统计
  - example-gotcha
---

# {{APP}}

<!-- auto:start -->
## 自动记录（evolve.sh 维护）

`scripts/evolve.sh` 会覆盖本段：结论、环境与产物、验证数字、自动采集的修复动作。
人工内容请写在下方的 `<!-- auto:end -->` 之后。
<!-- auto:end -->

## 症状

- 启动失败 / OOM / DLL 缺失 / 三按钮 / locale / app_id / 黑屏 / 卡初始化……
- 关键日志片段（只贴判据行，不贴整份日志）。

## 根因

- 逐条对应症状。
- 区分“本环境实测”与“社区传闻”。

## 修复步骤

```bash
# 可复现命令；路径用占位符，不要写个人 token/账号
```

## 边界与注意事项

- 哪些结论不能外推到其它 GPU/Wine/发行版。
- 授权/激活边界；不要写绕过工具。
- 已知未解决问题。
- `status: blocked` 时必须写「止损判据」：下次如何在 5 分钟内判定无解。

## 相关

- vendor 文档：`../vendor-*.md`
- skill：`../../SKILL.md`

## 更新记录

- 2026-01-01：初始记录。
