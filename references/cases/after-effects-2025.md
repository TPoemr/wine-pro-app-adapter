---
app: "After Effects 2025"
slug: "after-effects-2025"
vendor: "Adobe"
version: "25.6.0.101 (win64)"
status: partial
confidence: tested
last_verified: 2026-12-11
environment: "Arch Linux 7.3.7 / Neutron 1.0.0-beta.45 / neutron-wine 11.10-240 / Wayland / NVIDIA GTX 1650 (DXVK) + AMD Cezanne, 13 GiB RAM"
wine_build: "11.10-240"
upstream: "Neutron 1.0.0-beta.45 / Mud Hut 0.3.13 / neutron-wine 11.10-240"
installer: "mudhut --method offline (Ae2025v25.6 zip, 4.5 GB)"
prefix: "~/.local/share/neutron/prefixes/ae2025"
signals:
  - installer:adobe-offline
  - env:neutron
  - symptom:font-replacements
  - symptom:activation-login
  - symptom:launcher-crash
  - symptom:ram-below-minimum
gotchas:
  - manifest-lowercase
  - adobe-clean-font-missing
  - neutron-launch-c0000005
  - halide-runtime-first-load

---

# After Effects 2025

<!-- auto:start -->
## 自动记录（evolve.sh 维护）

### 结论
- 状态：`partial`；来源 run-dir：`after-effects-2025-20261211-0336`。
- 自动冒烟：`partial`；A1 import_dll=0，A2 模块数=102，A3 斜率=3.77 MiB/s。

### 环境与产物
| 项 | 值 |
|---|---|
| Wine | wine-11.10.r0.gf45e84d7 ( TkG Staging NTsync ) |
| 内核 / 会话 | 7.3.7-arch1-1 / wayland |
| prefix | `~/.local/share/neutron/prefixes/ae2025` |
| 安装器 | ``（） |
| run-dir | `~/.local/state/wine-pro-app-adapter/runs/after-effects-2025-20261211-0336` |

### 验证
| 判据 | 值 | 结果 |
|---|---|---|
| `import_dll` 错误数 | 0 | pass |
| 模块数 | 102 | pass |
| RSS 斜率 (MiB/s) | 3.77 | 无法判定/待人工 |
| 进程存活 | True | pass |
| 窗口映射 | None | 无法判定/待人工 |
| app_id | neutron-aftereffects-ae2025 | pass |
| 退出码 | None | 无法判定/待人工 |

待人工确认：ui_language, titlebar_buttons, activation_page, core_function, save_export（脚本不代判视觉项）。
<!-- auto:end -->

## 症状

- **offline dry-run 直接拒绝**：
  `error: ... is not an offline package (no <SAP>/Application.json found)`。
  包内实际是 `products/AEFT/application.json`（小写）。
- **provision 后 `neutron doctor` 报 font-replacements PROBLEM**：与 AE 2027 相同，
  16 条替换指向 Adobe Clean，而 windows/Fonts 里没有该家族。
- **`neutron launch ... aftereffects` 启动 AE 2025 会崩**：窗口创建阶段
  `Unhandled exception code c0000005`（`addr 0x6ffff4a9f09e`），第二次复现时弹出
  “AfterFX.exe 遇到问题需要关闭”的 Wine 崩溃对话框。直接 `wine AfterFX.exe` 稳定。
- **第一次直接启动的 A1=1**：`HalideRuntime.dll`（`HalideBottlenecks.8BX` 需要）缺失；
  第二次启动同命令 A1=0，插件加载结果被缓存为忽略。
- **每次启动**都弹“系统兼容性报告：memory”（选择未持久化）；13 GiB 低于 AE 2025 的最低 16 GiB。
- 登录窗口可正常输入邮箱（内嵌 WebView2/CEF），需用户自己的 Adobe 账号。

## 根因

- **manifest 大小写**：ext4 区分大小写，Mud Hut 的 offline 解析要求 `<SAP>/Application.json`
  首字母大写。七个产品目录（AEFT/ACR/CCXP/COMP/CORG/UNPP/VC14win64）的
  `application.json` 全部需要改名。这是打包工具在大小写不敏感文件系统上生成的典型坑。
- **Adobe Clean 扫描边界**：同 AE 2027，字体藏在
  `Support Files/com.adobe.LABOR.LearningPanel/panel/assets/assets/`，Neutron 的扫描只到
  `Program Files/Adobe` 下 4 层且跳过 CEP 资产。
- **`neutron launch` 崩溃**：崩溃点在主窗口创建（hwnd 从 SUBSURFACE 提升为 TOPLEVEL 之后），
  紧跟 `*** GPU Warning: GPU3 failed (previous) sanity test ***`。AE 2027 在同样路径下
  不崩，说明是 AE 2025 与 Neutron 的窗口/合成 gates 组合问题，而不是 prefix 缺依赖。
  直接起 neutron-wine 不经 launch 的 gate 封装即可稳定运行。
- **HalideRuntime.dll**：包内两个 payload zip 都没有该 DLL；它是 PSL/Camera Raw 扩展的
  可选依赖，首次加载失败后 AE 将其标记为忽略，第二次启动不再报错。

## 修复步骤

```bash
# 1) 解压后修正 manifest 大小写（在解压目录内，不运行任何包内脚本）
cd "<解压目录>"
for f in products/*/application.json; do
    [ -f "$f" ] && mv "$f" "$(dirname "$f")/Application.json"
done

# 2) 安装（offline，不走网络）
source /mnt/data/winer/neutron-deploy/env.sh
PREFIX="$HOME/.local/share/neutron/prefixes/ae2025"
mudhut install --method offline --source "<解压目录>" \
  --prefix "$PREFIX" aftereffects --dry-run      # 先看 resolve
mudhut install --method offline --source "<解压目录>" --prefix "$PREFIX" aftereffects

# 3) 补 Adobe Clean（同 AE 2027）
S="$PREFIX/drive_c/Program Files/Adobe/Adobe After Effects 2025/Support Files/com.adobe.LABOR.LearningPanel/panel/assets/assets"
for f in "$S"/AdobeClean-*.otf; do
    b=$(basename "$f")
    cp -n "$f" "$PREFIX/drive_c/windows/Fonts/$(printf '%s' "$b" | sed -E 's/-[0-9a-f]{32}\.otf$/.otf/')"
done
neutron fonts repair --prefix "$PREFIX"
neutron doctor --prefix "$PREFIX"

# 4) 启动器：不要用 neutron launch，直接起 wine
export WINEPREFIX="$PREFIX"
export NEUTRON_WAYLAND_APP_ID=neutron-aftereffects-ae2025
"<NR>/xdg/data/neutron/runtimes/neutron-wine-11.10-240/bin/wine" \
  "$PREFIX/drive_c/Program Files/Adobe/Adobe After Effects 2025/Support Files/AfterFX.exe"
```

脚本化验收（M1/M2）用的 JSX：

```javascript
var comp = app.project.items.addComp("accept-comp", 1920, 1080, 1, 5, 25);
comp.layers.addSolid([0.1,0.2,0.9], "bg", 1920, 1080, 1);
comp.layers.addText("After Effects 2025 on Arch Linux");
app.project.save(new File("C:/users/<你>/Documents/ae2025-accept.aep"));
```

`AfterFX.exe -r Z:\tmp\script.jsx` 可执行；实测生成 85 KB 的 `.aep`，关闭后重新打开，
项目面板出现 `accept-comp`，标题显示项目完整路径。

## 边界与注意事项

- **未激活**：登录窗口可输入，但需要用户自己的 Adobe 账号；没有走任何破解/UNPP。
- 验收进度（2026-12-11）：
  - M1 ✅ 脚本创建 `accept-comp`（1920×1080/25fps）+ 纯色层 + 文字层；用
    `comp.openInViewer()` 保存后重开，合成查看器正常渲染（蓝底 + 文字），时间线显示两层。
  - M2 ✅ 保存 85→89 KB `.aep`，关闭后重开项目面板出现 `accept-comp`；重新打开合成视图正常。
  - M3 ✅ 三按钮可见；`Alt+F10` 最大化 ↔ 还原可切换（未逐一点击按钮本体）。
  - M4 ✅ 中文菜单与中文对话框。
  - M5 ⚠️ 运行中 dock 有图标，但未能在 Wayland 下自动确认 app_id 与分组（GNOME 不暴露窗口列表）。
  - M6 ⚠️ `Super+H` 最小化成功、进程存活；恢复通过重启验证；未做休眠唤醒与 >10 分钟长跑。
  - 导出媒体、激活登录仍待测。
- 每次启动都会弹“系统兼容性报告：memory”，需点一次“继续处理已知问题”；该选择没有持久化。
  对话框获得焦点时 `Enter` 可确认，焦点不在时无效。
- **启动器必须绕过 `neutron launch`**：本环境下它会稳定触发 c0000005。若未来 Neutron
  更新后该问题消失，可以再换回 `neutron launch` 以获得统一的缩放与 gates。
- 13 GiB 低于 AE 2025 最低 16 GiB；空项目 RSS 约 4.8→5.3 GB 后持平。
- 包来自第三方 repack（含“下载声明”等文件），只使用其中的 Adobe payload，未运行
  `Set-up.exe` 或任何包内脚本；Mud Hut 会校验 manifest 并走 HDPIM。
- 虚拟桌面（`wine explorer /desktop`）不要套；新 Neutron 的 Wayland 驱动已给真标题栏。
- 结论与版本相关：Neutron beta.45 / Mud Hut 0.3.13 / neutron-wine 11.10-240。

## 相关

- 自动化流程：`scripts/route.sh`、`scripts/verify-app.sh`、`scripts/evolve.sh`
- 总入口：`../../SKILL.md`

## 更新记录
- 2026-12-11：`evolve.sh` 根据 run-dir: after-effects-2025-20261211-0336 自动更新（status=partial）。
