---
app: "After Effects 2027"
slug: "after-effects-2027"
vendor: "Adobe"
version: "27.0.0.78 (win64)"
status: partial
confidence: tested
last_verified: 2026-12-11
environment: "Arch Linux 7.3.7 / Neutron 1.0.0-beta.45 / neutron-wine 11.10-240 / Wayland / NVIDIA GTX 1650 (DXVK) + AMD Cezanne, 13 GiB RAM"
wine_build: "11.10-240"
upstream: "Neutron 1.0.0-beta.45 / Mud Hut 0.3.13 / neutron-wine 11.10-240"
installer: "mudhut --method download (AEFT 27.0.0.78, 2.86 GiB)"
prefix: "~/.local/share/neutron/prefixes/ae2027"
signals:
  - installer:adobe-download
  - env:neutron
  - symptom:font-replacements
  - symptom:activation-login
  - symptom:ram-below-minimum
gotchas:
  - adobe-clean-font-missing
  - ae-2027-min-ram-warning
  - neutron-launch-detached
---

# After Effects 2027

<!-- auto:start -->
## 自动记录（evolve.sh 维护）

### 结论
- 状态：`partial`；来源 run-dir：`after-effects-2027-20261211-024257`。
- 自动冒烟：`partial`；A1 import_dll=0，A2 模块数=99，A3 斜率=32.93 MiB/s。

### 环境与产物
| 项 | 值 |
|---|---|
| Wine | wine-11.10.r0.gf45e84d7 ( TkG Staging NTsync ) |
| 内核 / 会话 | 7.3.7-arch1-1 / wayland |
| prefix | `~/.local/share/neutron/prefixes/ae2027` |
| 安装器 | ``（） |
| run-dir | `~/.local/state/wine-pro-app-adapter/runs/after-effects-2027-20261211-024257` |

### 验证
| 判据 | 值 | 结果 |
|---|---|---|
| `import_dll` 错误数 | 0 | pass |
| 模块数 | 99 | pass |
| RSS 斜率 (MiB/s) | 32.93 | 无法判定/待人工 |
| 进程存活 | True | pass |
| 窗口映射 | None | 无法判定/待人工 |
| app_id | neutron-aftereffects-ae2027 | pass |
| 退出码 | None | 无法判定/待人工 |

待人工确认：ui_language, titlebar_buttons, activation_page, core_function, save_export（脚本不代判视觉项）。
<!-- auto:end -->

## 症状

- **mudhut 安装成功，但 `neutron doctor` 报 `font-replacements` PROBLEM**：16 条字体替换
  全部指向 `Adobe Clean`，而 prefix 的 `windows/Fonts` 里没有该家族。按 Neutron 的说法，
  这与 Photoshop 启动死锁同源（dwrite 替换目标不存在）。
- **首次启动弹“系统兼容性报告”**：`属性: memory — 您的系统 RAM 未达到最低要求`。
  本机 13 GiB；AE 2027 的建议内存是 16 GiB。点「继续处理已知问题」可继续。
- **随后弹 Adobe 登录窗口**：内嵌浏览器，可直接输入邮箱；与 AutoCAD 2026 的 `clic://`
  不同，这一步在 Wine 内可操作。
- `neutron launch` 打印 `pid:` 后**立即返回**，进程组里只剩 neutron，自动采样会误判
  “进程未存活”；实际 AfterFX 仍在运行（`wine` 进程在另一进程组）。

## 根因

- AE 2027 把 Adobe Clean 字体放在 CEP 资产目录：
  `Program Files/Adobe/Adobe After Effects 2027/Support Files/com.adobe.LABOR.LearningPanel/panel/assets/assets/AdobeClean-*.otf`。
  Neutron 的 `_adobe_clean_sources()` 只遍历 `Program Files/Adobe` 下 4 层，且有意跳过 CEP
  网页资产，因此 `seed_adobe_clean` 没找到它（`present=False`）。
- 字体本身是 CFF 轮廓的 OTF，家族名 `Adobe Clean`，复制到 `windows/Fonts` 后
  `neutron fonts repair` 能正常注册，替换检查随之变 GOOD。
- 内存警告来自 AE 自身的最低内存检测，读的是 prefix 报告的宿主 RAM，不是 Wine 缺陷。
- 启动器误判是 `verify-app.sh` 的采样模型问题：它按启动命令的进程组统计 RSS/存活，
  `neutron launch` 把 wine 交给后台后父进程退出，采样自然看不到子进程。

## 修复步骤

```bash
# 1) 安装（无需离线包/CC desktop；Adobe 官方 HDPIM）
source /mnt/data/winer/neutron-deploy/env.sh
PREFIX="$HOME/.local/share/neutron/prefixes/ae2027"
mudhut doctor --prefix "$PREFIX"
mudhut install --method download --version 27 --prefix "$PREFIX" aftereffects

# 2) 补 Adobe Clean（从 AE 自带资产复制，文件名去掉哈希后缀）
S="$PREFIX/drive_c/Program Files/Adobe/Adobe After Effects 2027/Support Files/com.adobe.LABOR.LearningPanel/panel/assets/assets"
for f in "$S"/AdobeClean-*.otf; do
  b=$(basename "$f"); cp -n "$f" "$PREFIX/drive_c/windows/Fonts/$(printf '%s' "$b" | sed -E 's/-[0-9a-f]{32}\.otf$/.otf/')"
done
neutron fonts repair --prefix "$PREFIX"   # 注册后再看 doctor
neutron doctor --prefix "$PREFIX"

# 3) 启动器走 Neutron（自动带 app_id 与缩放）
neutron launch --prefix "$PREFIX" --log aftereffects
```

自动验收要绕过 `neutron launch` 的 detach，直接起 wine：

```bash
NEUTRON_WAYLAND_APP_ID=neutron-aftereffects-ae2027 \
scripts/verify-app.sh --prefix "$PREFIX" \
  --exe "$PREFIX/drive_c/Program Files/Adobe/Adobe After Effects 2027/Support Files/AfterFX.exe" \
  --env-file /mnt/data/winer/neutron-deploy/env.sh \
  --wine /mnt/data/winer/neutron-deploy/xdg/data/neutron/runtimes/neutron-wine-11.10-240/bin/wine \
  --app-id neutron-aftereffects-ae2027 --samples 18 --interval 5
```

实测 A1=0、A2=155（90s 窗口）、A4 存活、A6=1；RSS 前 20s 爬升到约 4.5 GiB 后 70s 持平
（558→4568 MiB，plateau 4564±4），因此 A3 斜率被启动爬坡拉高但判为“无法判定”。

## 边界与注意事项

- **未激活**：登录窗口已出现且可输入，但完成登录需要用户自己的 Adobe 账号；没有走任何
  破解/UNPP。M1（核心功能）、M2（保存/导出）、M3（三按钮）、M5（任务栏）、M6（长期稳定）
  仍待登录后确认。
- 13 GiB 内存低于 AE 2027 建议的 16 GiB；空项目驻留约 4.5 GiB，复杂合成会更高。
- 本 case 的 GPU 是 GTX 1650 + DXVK；AE 的处理走 bridge device，日志可见
  `NVIDIA GeForce GTX 1650`。核显默认设备警告未处理（`prefer-discrete-gpu` 需人工确认）。
- **不要套虚拟桌面**：新 Neutron 的 Wayland 驱动已给真标题栏；AutoCAD 2026 上 vdesk 实测黑屏。
- 桌面图标暂用 `Icon=wine` 占位：本机没有 `icoutils`/ImageMagick，未从 PE 提取 AE 图标。
- 数据盘必须挂载：Neutron 部署在 `/mnt/data/winer/neutron-deploy`，未挂载时启动器会提示退出。
- 结论不能外推到旧版 Neutron/旧 Wine：字体扫描层级与 `neutron launch` 的行为都是版本相关。

## 相关

- 自动化流程：`scripts/route.sh`、`scripts/verify-app.sh`、`scripts/evolve.sh`
- 总入口：`../../SKILL.md`

## 更新记录
- 2026-12-11：`evolve.sh` 根据 run-dir: after-effects-2027-20261211-024257 自动更新（status=partial）。
