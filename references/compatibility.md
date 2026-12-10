# 版本兼容性矩阵

> **本文件的时间敏感性说明**：AppDB 评级和厂商立场会随时间变化。表中标注了核对时间，**超过 6 个月的结论请回 AppDB 复核**再做决策。
> 最后核对：2026-12（数据来自 WineHQ AppDB、Wine Bugzilla、CodeWeavers Compatibility Center 与本项目实测）

## 目录

- [1. 本 skill 验证过的环境快照](#1-本-skill-验证过的环境快照)
- [2. Wine 版本 × 软件版本矩阵](#2-wine-版本--软件版本矩阵)
- [3. 已知回归版本（避开）](#3-已知回归版本避开)
- [4. 升级 Wine 前的检查步骤](#4-升级-wine-前的检查步骤)
- [5. 如何自己补充本表](#5-如何自己补充本表)

---

## 1. 本 skill 验证过的环境快照

脚本和 workaround 在该环境下实测通过：

| 项 | 值 |
|---|---|
| Wine 构建 | Neutron Wine **11.10-240**（Wine 11.10 staging + 补丁集，带 patched natives：`dwrite`/`dcomp`/`dxcore`） |
| 会话 | Wayland（`XDG_SESSION_TYPE=wayland`，`winewayland.drv`） |
| GPU | AMD Cezanne 集显（`1002:1638`，Mesa `radeonsi`）+ NVIDIA GTX 1650 Mobile（DXVK，Audition 2025 实测） |
| 内核 | Linux 7.3.6，ext4 文件系统（**大小写敏感**，这是 DLL 大小写问题的前提） |
| 实测软件 | Origin 2025b、AutoCAD 2025、Adobe Audition 2025 |
| 实测结果 | Origin：`import_dll` 13175→0、模块 40→116、RSS 10.4 GiB→533 MiB；AutoCAD：三按钮恢复、还原一次生效；Audition：mudhut offline、`import_dll=0`、DXVK/NVIDIA、app_id 生效 |

**未验证**：标准 Wine（upstream）、Wine-Staging、Proton、X11 会话。NVIDIA 独显只在 Audition 2025 上实测（DXVK）；Origin/AutoCAD 的 AMD 结论不要直接外推到 NVIDIA。Neutron 官方只把 Wayland 列为正式支持，X11 为 Experimental（beta.46/47 起持续修窗口）。

> **支持矩阵**：`scripts/support-matrix.py` 从 case 生成“软件 × 运行时”矩阵；`--check` 要求 `tested_baseline` 有版本匹配、未过期的 `working|partial` case 作证据（`validate.sh` 会跑）。支持声明不能脱离 case。

> **Wine 11 变化**：新 WoW64 完成（没有 `wine64` loader；`WINEARCH=win32` 被拒绝，旧 win32 prefix 必须重建并重装；64 位 prefix 可直接跑 32 位 PE）、NTSync 需要内核 ≥6.14 与 `/dev/ntsync`、Wayland 驱动仍属实验性。**16 位程序的 WoW64 thunk 仍有已知回归（Bug 60389）**。升级前按 §4 备份/克隆 prefix；迁移细节见 `community-issues` §1。

---

## 2. Wine 版本 × 软件版本矩阵

评级含义：Platinum/Gold = 开箱可用；Silver = 有小问题；Bronze = 需大量 workaround；Garbage = 不可用。

### Autodesk AutoCAD

| 软件版本 | 评级 | 最低/测试 Wine 版本 | 备注 | 核对 |
|---|---|---|---|---|
| R13 | Silver | 1.1.32 | 最后一代支持 UNIX 的版本（非 Linux） | 2026-12 |
| R14 MDT | Gold | 4.13-staging | | 2026-12 |
| 2000 | Gold | 1.7.43 | | 2026-12 |
| 2000i | Silver | 1.3.24 | | 2026-12 |
| 2002 | Gold | 1.9.11 | | 2026-12 |
| 2004 | Gold | 5.9 | **需设 Windows XP + 虚拟桌面**（AppDB 明确） | 2026-12 |
| 2005 | Gold | 9.2 | | 2026-12 |
| 2006 | Gold | 1.4.1 | | 2026-12 |
| LT 97 / LT 98 | Bronze / Gold | 1.1.9 / 1.4.1 | | 2026-12 |
| 2007–2012 | **Garbage** | 1.2–9.12 | 全系不可用 | 2026-12 |
| 2014 SP1 | Silver | 11.2-staging | | 2026-12 |
| 2015 | Garbage | 11.0-staging | | 2026-12 |
| 2018–2022 | **Garbage** | 6.13–10.16 | 安装器即失败 | 2026-12 |
| 2024 | Garbage | 11.0-staging | | 2026-12 |
| **2025** | **无评级** | Wine 10.0–10.12 均失败 | Bug 57745（ODIS 安装器 7z 失败、MSIX 错误）；Bug 58554 曾被引用，但**已按配置问题关闭（INVALID）**，不能作为 2025 不可用的证据 | 2026-12 |
| LT 2020 | Garbage | 4.0.3 | | 2026-12 |
| **2026** | **Bronze** | **11.17** | 「费很大功夫才跑起来，仍在稳定化」——**目前最新可用的版本** | 2026-12 |

**结论**：想要现代 AutoCAD，2026 是唯一有 Bronze 评级的版本，但需大量手工 workaround；2025 及以下全系在 AppDB 上无成功案例。**本项目的 AutoCAD 2025 是自己适配跑通的，不在 AppDB 记录中。**

### Adobe Photoshop

| 软件版本 | 评级 | 测试 Wine 版本 | 备注 | 核对 |
|---|---|---|---|---|
| 7.0 | **Gold** | 10.0（59 个测试） | 最稳的经典版 | 2026-12 |
| CS2 | Gold | 3.9-staging | | 2026-12 |
| CS6 (13.0) | **Silver** | **11.0**（250 票，社区最热） | 绘画/图层/滤镜/PSD 存取/字体/显卡检测均正常 | 2026-12 |
| CC 2015 | Gold | 4.0 | 需 `gdiplus`；关闭时崩溃 | 2026-12 |
| CC 2017 | Gold | 9.19 | | 2026-12 |
| CC 2018 | Bronze | 8.19-staging | | 2026-12 |
| CC 2019 | **Garbage** | 10.5 | | 2026-12 |
| CC 2020–2024 | Silver | 各版本 | | 2026-12 |
| 2021 / 2025 | 需打补丁 | 自行编译 patched Wine | PhialsBasement 补丁：修 IE9 事件模拟、XML CDATA、ID 处理 | 2026-12 |
| **Audition 2025 v25.6** | **本项目实测** | Neutron 11.10-240 | `mudhut install --method offline`（也支持 `windows`/`download`）；DXVK/NVIDIA；`import_dll=0`；激活在 App 内，不用 UNPP | 2026-12 |

**结论**：CS6 是性价比最高的选择（Silver + 250 个测试）。要新版 CC 必须自行编译打过补丁的 Wine；Audition 2025 在 Neutron/mudhut 离线路径上已实测跑通。

### Dassault CATIA

| 软件版本 | 评级 | 测试 Wine 版本 | 备注 | 核对 |
|---|---|---|---|---|
| V5R19 | Silver | 6.0.1 | 零件/装配可用；**需 `ulimit -n 16384`**（Bug 22230） | 2026-12 |
| V5R19（老测试） | Gold | 1.3.13 / 1.1.35 | 老版本反而更好 | 2026-12 |
| **V5-6R2020** | **Gold** | **10.15-staging**（Fedora 42） | 大学许可服务器场景，Part Design/Assembly 可用 | 2026-12 |
| V5-6R2020 | Platinum | 10.4（Fedora 41） | | 2026-12 |

**结论**：CATIA 是三家厂商里 Wine 支持最好的——V5-6R2020 有 Gold/Platinum。**SolidWorks 不在本表内**（未覆盖，需自行查 AppDB）。

### OriginLab Origin

| 软件版本 | 状态 | 环境 | 备注 |
|---|---|---|---|
| 2025b | **本项目实测跑通** | Neutron Wine 11.10-240 | 需 UCRT 三件套 + 虚拟桌面 + wine-nobus；见 `vendor-originlab.md` |

**结论**：Origin 在 AppDB 缺少近期系统测试。本项目是完整实测案例，可作为模板。

---

## 3. 已知回归版本（避开）

| Wine 版本 | 问题 | 影响 | 处置 |
|---|---|---|---|
| **1.1.19 – 1.1.23** | 回归导致 CATIA V5 无法安装 | CATIA | 完全避开这段版本 |
| **1.1.34+** | CATIA V5R19 启动挂起 | CATIA | `ulimit -n 16384` 或改 `/etc/security/limits.conf`（Bug 22230） |
| **10.0** | AutoCAD 2025 ODIS 安装器 7z 自解压失败 | AutoCAD 2025 | Bug 57745，绕过后卡在 3% |
| **10.11 / 10.12** | AutoCAD 2025 `RpcSs` 服务启动失败 | AutoCAD 2025 | 早期归因于 Bug 58554，但该 bug **已按配置问题关闭（INVALID）**；实际更可能是缺失系统组件，回 AppDB 现查 |
| **10.16** | AutoCAD 2018 不可安装 | AutoCAD 2018 | AppDB Garbage |
| **3.0** | Photoshop 3.0 Garbage | Photoshop | — |
| **11.0** | 新 WoW64 移除 `wine64`，`WINEARCH=win32` 被拒绝 | 所有旧 win32 prefix | 备份后重建 64 位 prefix 并重装；真 32 位环境改用 split/32 位构建 |
| **11.17–11.18** | 新 WoW64 的 16 位安装器 thunk 崩溃（固定偏移空指针） | 16 位安装器 | Bug 60389；换经典 WoW64/32 位构建或升到含修复的版本 |
| **11.20** | 启动即崩溃/段错误回归 | 全应用 | 升到 11.21+ |
| **11.21** | 修复 11.20 启动崩溃；改进 32 位 OpenGL | 32 位 3D 应用 | 可作为 11.x 收尾版本 |
| **12.0-rc1** | 当前开发版；NVIDIA Vulkan 下 DX11 性能回归已修 | — | 生产环境优先 11.21 稳定分支 |

---

## 4. 升级 Wine 前的检查步骤

升级 Wine 会**自动升级 prefix**，降级使用已升级的 prefix 会出错。按此顺序做：

1. **备份**（必须）
   ```bash
   P=<prefix>
   cp -a "$P/user.reg" "$P/user.reg.bak-$(date +%Y%m%d)"
   cp -a "$P/system.reg" "$P/system.reg.bak-$(date +%Y%m%d)"
   ```

2. **记录当前基线**——填充你自己的表格：
   | 指标 | 升级前 | 升级后 |
   |---|---|---|
   | Wine 版本 | | |
   | 模块数 | | |
   | `import_dll` 错误数 | | |
   | RSS 峰值 | | |
   | 三按钮是否正常 | | |

3. **查回归清单**——对照第 3 节，确认目标版本不在已知回归区间。

4. **用克隆 prefix 先试**（不要直接动生产 prefix）：
   ```bash
   cp -a "$P" "$P.test-$(date +%Y%m%d)"
   WINEPREFIX="$P.test-..." wine app.exe
   ```

5. **确认后再升级生产 prefix**，重跑 `scripts/wine-env-probe.sh` 和验收清单（SKILL.md 阶段 5）。

6. **退化就回滚**——恢复备份的 `user.reg`/`system.reg`，或整体换回旧 prefix 目录。

### 4.1 使用 Neutron 运行时

- 升级只走 `neutron update`（会迁移 prefix）；**不要** `wineboot -u`，它会 revert patched natives。
- beta 通道移动快：测试构建期间 `neutron update` 可能降级到上一个正式 beta。先 `neutron runtime list` 看实际版本，必要时 `neutron runtime install --version <v>` 钉住；`runtime prune` 只清无引用项。
- 升级前 `neutron teardown` + `mudhut snapshots --prefix <P>`；升级后重跑 `neutron doctor`、`verify-app.sh` 与 acceptance 清单。
- 不想跟 beta 就固定运行时：同一 prefix 不要混用不同 neutron-wine 版本。

---

## 5. 如何自己补充本表

跑通一个新组合后，按这个格式加一行，并更新"核对"日期：

```markdown
| 软件版本 | 评级 | Wine 版本 | 关键 workaround | YYYY-MM |
```

**判断评级的实用标准**（比 AppDB 的模糊定义更可操作）：

| 评级 | 判据 |
|---|---|
| Platinum | 开箱即用，无需任何 override/winetricks |
| Gold | 装 1-2 个 winetricks 组件即可，功能完整 |
| Silver | 需手工 override/注册表/虚拟桌面，主要功能可用 |
| Bronze | 需大量 workaround，部分功能缺失或不稳定 |
| Garbage | 安装或启动即失败，无可行的绕法 |

**重要**：AppDB 评级是"某人某环境的测试结果"，不是保证。同一版本在不同发行版、GPU、桌面环境下可能差一个档位。**以你自己的验收清单结果为准。**

---

## 相关文档

- 方法论：`methodology.md`
- 诊断手册：`diagnostics.md`
- 厂商专项：`references/vendor-*.md`
