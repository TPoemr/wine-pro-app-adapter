---
app: "Autodesk AutoCAD"
slug: "autocad-2026"
vendor: "Autodesk"
version: "2026 25.1.60.0 (简体中文)"
status: partial
confidence: tested
last_verified: 2026-12-11
environment: "Arch Linux 7.3.7 / Neutron Wine 11.10-240 / Wayland / NVIDIA GTX 1650 (DXVK) + AMD Cezanne, 13 GiB RAM"
wine_build: "11.10-240"
upstream: "Neutron 1.0.0-beta.45 / Mud Hut 0.3.13 / neutron-wine 11.10-240（快照 2026-12-10）"
installer: "Autodesk ODIS 25.1.60.0 offline (Setup.exe, Setup 目录)"
prefix: "~/.local/share/neutron/prefixes/autocad2026 (ext4, ~9.8 GB)"
signals:
  - installer:autodesk-odis
  - env:neutron
  - symptom:install-rollback
  - symptom:activation-protocol
  - err:cer-1627
gotchas:
  - cer-1627
  - dda-download-stall
  - webview2-memory
  - clic-auth
  - saveas-wayland-spin
  - neutron-program-launch
---

# Autodesk AutoCAD 2026

## 结论

能装、能启动、能直接打开 `.dwg` 并操作绘图区；界面简体中文。**状态：partial**，
因为账号激活尚未在本文环境完成，且打印/云/3D 未验证。

完整实测记录（安装命令、日志、内存/GPU 数字、认证限制）见
`https://github.com/TPoemr/autocad-for-linux/blob/main/docs/autocad-2026.md`。

## 症状

- 首次安装到 `Autodesk CER Service` 时 ODIS 整体回滚，AutoCAD 刚装完又被卸载。
- 直接调用已安装的 `AdODIS/V1/Installer.exe -i install` 会停在 `Preparing...`，
  `DownloadManager` 网络速度为 0。
- 起始页/许可页是 WebView2，内存占用很大；6G cgroup 硬上限会被 OOM 杀掉。
- 宿主浏览器打开认证页后，点“使用 Autodesk ID 登录”会弹 `clic://` 无可用应用。

## 根因

1. **CER 1627**：`x64/acadprivate/pkg.acadprivate.xml` 把 `x64/CER/pkg.cer.xml`
   列为包依赖；CER 服务在 Wine 下安装服务失败（MSI 1627），ODIS 认为安装失败并整体回滚。
2. **DDA 下载卡死**：已安装的 ODIS Installer 会去下载 DDA-Core（`DownloadManager`），
   在 Wine 下可能一直停在 `Preparing...`。真正能跑的是 `Setup.exe` 引导出的临时
   DDA Installer，或让 `Setup.exe` 的 DDA 子进程跑完。
3. **WebView2**：起始页和 AdskLicensingAgent 都用 WebView2；AutoCAD 本体约 1.5G，
   WebView2 一组可达 5.6G RSS。
4. **`clic://`**：认证页的登录按钮把 `StartNW` 交给 Windows 宿主；
   Linux 浏览器没有 handler，必须由 AutoCAD 内嵌 WebView2 接住。

## 修复步骤

```bash
PREFIX="$HOME/.local/share/neutron/prefixes/autocad2026"
RT="$NEUTRON_ROOT/xdg/data/neutron/runtimes/neutron-wine-11.10-240/bin"

# 1. 建 prefix + provision（provision 只改造已存在的 prefix）
WINEPREFIX="$PREFIX" WINEARCH=win64 "$RT/wine" wineboot -i
neutron prefix provision "$PREFIX"

# 2. 复制介质到可写/ASCII 路径，删掉 CER 依赖
WORK="$HOME/.cache/autocad2026-media"
cp -a "/path/to/CAD2026 V60/Setup/." "$WORK/"
python3 - "$WORK/x64/acadprivate/pkg.acadprivate.xml" <<'PY'
import sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().splitlines(True)
open(p, "w", encoding="utf-8").writelines(ln for ln in lines if "pkg.cer.xml" not in ln)
PY

# 3. 安装（路径 A：Setup.exe --silent；卡住时按 docs 的路径 B 用临时 DDA Installer）
cd "$WORK"
WINEPREFIX="$PREFIX" "$RT/wine" ./Setup.exe --silent

# 4. 校验
ls "$PREFIX/drive_c/Program Files/Autodesk/AutoCAD 2026/acad.exe"

# 5. 注册为 Neutron 程序并用程序模式启动（会带程序级 DXVK/WebView2 配置）
neutron programs launch --prefix "$PREFIX" --log "AutoCAD 2026" "$HOME/Documents/Drawing1.dwg"
```

## 验证

| 判据 | 命令/关键词 | 结果 |
|---|---|---|
| 安装 | `acad.exe` 存在 | ✅ 25.1.60.0 |
| 自动冒烟 | `import_dll` 错误数 | 0 |
| 模块数 | `verify-app.sh` | 153 |
| 内存 | 90s 采样 | 起始页峰值约 9.5G app RSS；直接开图约 6.7G |
| 窗口 | 直接开图 | Ribbon/命令行/绘图区正常 |
| GPU | DXVK 日志 / `nvidia-smi` | NVIDIA GTX 1650；空闲约 363 MiB 显存 |
| 许可服务 | `AdskLicensingService.log` | `127.0.0.1:37757` |
| 账号激活 | 内嵌 WebView2 | **未完成**；宿主浏览器被 `clic://` 阻断 |

### 验收（2026-12-11，FILEDIA=0）

自动 `verify-app.sh` 为 `partial`：A1 模块数 0（应用启动后采样点未命中 `acad.exe`）、A2 `import_dll` 错误 163、A3 内存斜率 20.52 MiB/5s 且出现 1641.2 MiB plateau、A4 进程存活、A5 窗口检查跳过、A6 app_id `neutron-program-autocad-2026-autocad2026` 通过。为补足功能面，改用脚本化命令验收（`FILEDIA=0` + `.scr`），证据在 `/tmp/ac2026-verify/accept/`：

| 项 | 操作 | 结果 |
|---|---|---|
| M1 绘图 | `_.LINE` 0,0 → 100,100，`_.ZOOM E` | ✅ 命令执行；导出 DXF 含 68 个 `LINE` / 71 个 `AcDbLine` |
| M2 存盘往返 | `_.QSAVE` 写 DWG，`_.SAVEAS 2018` 另存，`_.DXFOUT` 导出，关闭后重开 DWG | ✅ `Drawing1_accept.dwg` 44K，重开标题 `Autodesk AutoCAD 2026 - Drawing1_accept.dwg`，图形正常 |
| M3 原生对话框 | 另存为对话框改文件名 | ❌ 主线程在 `surface has no xdg role yet` 上自旋（vol 8.2M→14M，state=R），只能强杀 |
| M5 任务栏 | 与其它窗口并排 | 未测 |
| M6 稳定性 | 长时间多窗口 / 休眠唤醒 | 未测 |
| 激活 | 内嵌 WebView2 登录 | 未完成（`clic://`） |

**结论**：绘图、DWG/DXF 读写往返在命令行路径下可用；图形界面的文件对话框路径仍会卡死，用户需用 `FILEDIA=0` 规避。虚拟桌面（`wine explorer /desktop`）在本环境黑屏且无 Ribbon，不可作为替代。

## 边界与注意事项

- **不要把本 case 当成“完全可用”**；激活、打印、云、3D 都未完成。
- 宿主浏览器的认证页只能查看，不能完成登录；`clic://` 必须由内嵌 WebView2 接。
- 起始页 WebView2 重；优先带 `.dwg` 启动。
- `--disable-gpu` 会让 WebView2 起始页黑屏，不要用。
- 6G 硬上限会杀 CAD；8G 可活但起始页在 7.4G 时已卡；建议带图 + 保证 3–4G 可用内存。
- **原生“另存为”对话框会自旋**（2026-12-11 实测）：主线程 `state=R`、
  `voluntary_ctxt_switches` 到 1400 万，日志反复出现
  `wayland_window_surface_flush ... surface has no xdg role yet`。
  绕过：`FILEDIA 0` 后用 `QSAVE` / `SAVEAS` 命令行保存；实测脚本成功生成新文件。
  **虚拟桌面不可用**：本环境下 `wine explorer /desktop` 启动后窗口黑屏/无 Ribbon，不推荐。
  强制结束前先备份 `Drawing1.dwg` / `.bak` / `%TEMP%/*.sv$`。
- 手工 `wineboot -u` 禁止；`neutron prefix provision` 内部的 wineboot 是受支持路径。
- 产品专属 workaround 不要套到 2025 或其它 Autodesk 产品。

## 相关

- 详细记录：`https://github.com/TPoemr/autocad-for-linux/blob/main/docs/autocad-2026.md`
- 2026 安装/启动脚本：`https://github.com/TPoemr/autocad-for-linux/tree/main/scripts`
- `../../references/vendor-autodesk.md`
- `../../references/acceptance.md`
