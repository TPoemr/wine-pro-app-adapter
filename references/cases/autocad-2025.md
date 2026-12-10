---
app: "Autodesk AutoCAD"
slug: "autocad-2025"
vendor: "Autodesk"
version: "2025"
status: partial
confidence: tested
last_verified: 2026-12-08
environment: "Arch Linux 7.3.6 / Neutron Wine 11.10-240 / Wayland / NVIDIA GTX 1650 (DXVK); prefix on ntfs3 (observed)"
wine_build: "11.10-240"
installer: "Neutron/Mud Hut"
prefix: "/run/media/<data>/winer/neutron-deploy/prefixes/autocad2025 (ntfs3 — not recommended)"
signals:
  - installer:neutron
  - env:neutron
  - symptom:no-titlebar-buttons
  - symptom:restore-multi-click
  - err:nullreference-ribbon
gotchas:
  - vdesk-size
  - vendor:autodesk-ribbon
  - ntfs3-prefix
  - handle-limit
---

# Autodesk AutoCAD 2025

## 结论

能启动、能绘图，但 Ribbon 上下文选项卡求值器会抛 `Autodesk.AutoCAD.Ribbon.TabEvaluatorFactory.GetRuleFiles()` 空引用；切换布局/模型时可能卡住。**状态：partial**，不建议把它当成“完全可用”。

## 症状

- 窗口没有最小化/最大化/关闭按钮；还原按钮需要点很多次才生效。
- 命令行出现：
  `System.NullReferenceException ... TabEvaluatorFactory.GetRuleFiles()`
  `... get_ContextualTabEvaluator()`
- 切换 `模型` / `布局2` 时 UI 卡住，标签点不动。
- 同时开两个 `acad.exe` 时更容易卡。

## 根因

- AutoCAD 自绘标题栏依赖 DWM 的非客户区绘制，Wine 不提供；用 Wine 虚拟桌面补真窗框。
- Ribbon 上下文选项卡会在运行时编译/加载 `*ContextualTabSelectorRules.xaml`。该安装的规则文件只在 `zh-CN/`，主程序根目录没有；`TabEvaluatorFactory.GetRuleFiles()` 找不到时会空引用。AutoCAD 的 CodeDom 临时目录/ACL 在 Wine 下也不稳定。
- prefix 放在 ntfs3 上不符合 Wine 的官方支持范围；`dosdevices` 符号链接/权限/大小写都可能出问题。本机它能跑，但不代表可复现。

## 修复步骤

```bash
# 启动器：虚拟桌面（三个按钮）
autocad2025                 # 默认 1600x1000 虚拟桌面 + Drawing1.dwg
AUTOCAD2025_DESKTOP=1792x1120 autocad2025

# 如果切布局卡住：先 Esc 取消当前命令，再 RIBBONCLOSE，或用命令行切
RIBBONCLOSE
TILEMODE 0    # 布局
TILEMODE 1    # 模型
```

- 尝试把 `zh-CN/AcContextualTabSelectorRules.xaml` 和 `acModelDocContextualTabSelectorRules.xaml` 复制到 AutoCAD 主程序根目录（本机测试后异常仍在，说明不只是路径问题；若根权限问题，注意备份）。
- 关闭重复的 `acad.exe` 实例，只保留一个。
- 若要修 Ribbon 求值器，下一步应把 `TEMP/TMP` 指到 ext4（`Z:\home\...`）再重启验证；仍不行则用 CUI 禁用上下文选项卡，或把 prefix 迁到 ext4。

## 验证

| 判据 | 命令/关键词 | 结果 |
|---|---|---|
| 启动 | `acad.exe` 进程 / 窗口 | 能启动 |
| 三按钮 | 虚拟桌面 1600x1000 | 可点 |
| 还原 | 最大化 ↔ 还原 | 一次生效 |
| Ribbon | 命令行异常 | 仍出现（未解决） |
| 布局切换 | 点击/`TILEMODE` | 可能卡死（未解决） |

## 边界与注意事项

- **不要把本 case 当作 AutoCAD 2025 全面可用**；只记录本机实测的启动/绘图/窗口行为。
- prefix 建议迁到 ext4；ntfs3 只是本机历史状态。
- **重测建议（2026-12）**：Neutron 上游已把 AutoCAD 2027 列为 Works，并提供 `neutron programs install`；本 case 是 2025 + ntfs3 + 手工启动器，结论已偏旧。重测时把 prefix 放 ext4，走 `neutron programs install` + `neutron doctor`，再按 acceptance 决定能否从 partial 升级。
- 产品专属 workaround 不要套到其它 Autodesk 产品。

## 相关

- `../../references/vendor-autodesk.md`
- `../../references/acceptance.md`
