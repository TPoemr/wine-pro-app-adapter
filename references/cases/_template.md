---
app: "{{APP}}"
slug: "{{SLUG}}"
vendor: ""
version: ""
status: untested        # working | partial | broken | untested
confidence: tested      # tested | community | official | stale
last_verified: 2026-01-01
environment: ""         # distro/kernel + Wine build + GPU + session
installer: ""           # MSI/NSIS/Adobe CC/mudhut/...
prefix: ""              # path + filesystem
---

# {{APP}}

## 结论

一句话：在这套环境下，装到什么程度、能不能日常用。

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

## 验证

| 判据 | 命令/关键词 | 结果 |
|---|---|---|
| `import_dll` | ... | 0 |
| 模块数 | ... | ≥100 |
| RSS | ... | ... |
| app_id | ... | ... |
| 核心功能 | ... | 用户确认 |

## 边界与注意事项

- 哪些结论不能外推到其它 GPU/Wine/发行版。
- 授权/激活边界；不要写绕过工具。
- 已知未解决问题。

## 相关

- vendor 文档：`../vendor-*.md`
- skill：`../../SKILL.md`

## 更新记录

- 2026-01-01：初始记录。
