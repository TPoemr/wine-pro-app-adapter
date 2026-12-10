---
app: "Adobe Audition"
slug: "audition-2025"
vendor: "Adobe"
version: "2025 v25.6.0.097 (win64)"
status: working
confidence: tested
last_verified: 2026-12-08
environment: "Arch Linux 7.3.6 / Neutron Wine 11.10-240 / Wayland / NVIDIA GTX 1650 (DXVK) + AMD Cezanne"
wine_build: "11.10-240"
installer: "Adobe CC offline package via mudhut install --method offline"
prefix: "~/.local/share/neutron/prefixes/au2025 (ext4, ~3.3 GB)"
signals:
  - installer:offline-dir
  - env:neutron
  - symptom:missing-icons
  - symptom:launcher-exit
  - err:stale-mount
gotchas:
  - neutron-xdg-redirect
  - hicolor-index-theme
  - desktop-exec-target
  - ntfs3-prefix
  - adobe-offline-mudhut
  - mount-drift
---

# Adobe Audition 2025

## 结论

在 Arch + Neutron 11.10-240 上，用 `mudhut install --method offline` 装成并启动；程序目录约 2.1 GB，prefix 约 3.3 GB，`import_dll` 错误 0，RSS 约 920 MB。激活在应用内登录 Adobe 账号完成。

## 症状

- 直接跑 32 位 `Set-up.exe` 会卡在引导器；但 **mudhut offline 不跑它**，所以 32 位不是这条路径的前置条件。
- 启动后窗口/图标不出现：Neutron 生成的 `.desktop` 落在 `$NEUTRON_ROOT/xdg/data/applications`，且 `Exec` 缺 `env.sh` 环境。
- 图标空白 / DING `Theme directory ... has no size field`：用户 hicolor `index.theme` 缺失或只列了 apps/mimetypes。
- DING `Couldn't parse X.desktop as a desktop file`：`Exec=` 目标不存在（例如 APM 卸载后 `apm` 消失）。

## 根因

- Neutron 的 `XDG_DATA_HOME` 重定向到外挂盘，桌面会话不读那里；必须在家目录自建 `.desktop`。
- Wine prefix 必须在 ext4；外挂盘是 ntfs3，`dosdevices` 符号链接不可靠。
- 图标问题不在 PNG 本身，而在用户 hicolor 索引不完整；用系统完整 `index.theme` 覆盖。
- mudhut 的 provision 已处理 VC++/UCRT、字体、webview2/gecko/mshtml、DXVK，不要再叠加手工 UCRT/大小写脚本。

## 修复步骤

```bash
export NEUTRON_ROOT=/path/to/neutron-deploy
export SRC="/path/to/Au2025v25.6(64bit)"
export PREFIX="$HOME/.local/share/neutron/prefixes/au2025"

source "$NEUTRON_ROOT/env.sh"
mudhut doctor --prefix "$PREFIX"
mudhut apps --source "$SRC"
mudhut install --method offline --source "$SRC" --prefix "$PREFIX" --dry-run audition
mudhut install --method offline --source "$SRC" --prefix "$PREFIX" audition
mudhut inventory --prefix "$PREFIX"

# 桌面入口（路径按实际替换）
cp contrib/neutron-audition-au2025.desktop ~/.local/share/applications/
# Icon=/StartupWMClass=/NEUTRON_WAYLAND_APP_ID 都等于 neutron-audition-au2025
update-desktop-database ~/.local/share/applications
gtk-update-icon-cache -f -t ~/.local/share/icons/hicolor
```

## 验证

| 判据 | 命令/关键词 | 结果 |
|---|---|---|
| `import_dll` | Neutron session log | 0 |
| 崩溃 | `unhandled/exception/crash/segfault` | 无 |
| 图形 | DXVK / `Found device` | NVIDIA GTX 1650 |
| 窗口 | `dcomp first read 888x631` | 呈现 |
| app_id | `launcher-supplied Wayland app_id` | `neutron-audition-au2025` |
| RSS | 启动后趋势 | ~920 MB 稳定 |

## 边界与注意事项

- 本结论只覆盖这套 Arch/Neutron/NVIDIA 环境；换 Wine/GPU/发行版要重跑验收。
- 激活必须在 Audition 内登录 Adobe 账号；**不要使用 products/UNPP 或任何绕过工具**。
- 离线包在安装后已从本机删除；不要假设 `/home/ZY/Downloads/资料/Au2025...` 还在。
- 图标修复见 `../../references/vendor-adobe.md` §6.6；用户 hicolor 索引要用系统完整版。

## 相关

- `../../references/vendor-adobe.md` §6.3–6.7
- `../../references/acceptance.md`
