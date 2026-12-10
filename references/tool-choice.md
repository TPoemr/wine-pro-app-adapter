# 工具选型：先选对运行方式，再谈适配

不同软件不该套同一套工具。先按下面的顺序分类，再进入五层流程。

## 决策顺序

1. **有 Linux 原生版吗？** 有 → 用原生版，本 skill 不适用。
2. **是 Steam/Proton 游戏吗？** 是 → 用 Proton / `umu-launcher`，本 skill 不适用。
3. **是 Adobe CC（Photoshop/Audition/Premiere/After Effects）吗？**
   - 有 Neutron + Mud Hut：有离线包用 `--method offline`，有 Windows 安装用 `--method windows`，都没有用 `--method download`；见 `vendor-adobe` §6.4。
   - 没有 Neutron：Bottles 建独立 bottle + winetricks；新版 CC 往往需要 patched Wine，预期会踩 IE9/登录白框，先做可行性判断。
4. **是 CAD/CAE/科研软件（AutoCAD、CATIA、Origin、SolidWorks…）吗？**
   - 优先独立 prefix + 系统 Wine/Staging + winetricks；按五层关卡排查。
   - 先查 `cases/` 和 vendor 文档；产品专属 workaround 不跨产品套用。
5. **是 32 位老软件/老安装器吗？**
   - 先跑 `probe-32bit.sh` 实跑；Wine 11 的新 WoW64 下 `win32` 纯 32 位 prefix 已弃用，优先 64 位 prefix + WoW64，必要时才用旧版/旧构建。
6. **只是安装包/依赖问题吗？** 先跑 `analyze-installer.sh` 预检，再决定装什么，不要先全量 winetricks。

## Neutron 运行时与 CLI

Neutron 不只是一个 Wine 运行时：`neutron` 本身管理 prefix、程序、插件和运行时版本。用到 Neutron 时按下面走，**不要绕开它手工操作**：

| 场景 | 命令 | 说明 |
|---|---|---|
| 安装/升级/卸载引擎 | `neutron setup` / `neutron update` / `neutron uninstall` | `update` 会迁移 prefix；这是唯一受支持的升级路径，**不要 `wineboot -u`** |
| 新建 prefix | `neutron prefix create <path>`（beta.47+） | 非 Adobe 程序也走它；仍要一应用一 prefix、ext4 |
| 让已有 prefix 可用 | `neutron prefix provision <path>` | 装 VC++/UCRT/字体/DXVK/NVIDIA；别再叠加手工脚本 |
| 体检/查看 | `neutron doctor --prefix <P>`、`prefix info`、`apps`、`display` | `--json` 可接进脚本；doctor 结果可写进验收 baseline |
| 装其它 Windows 程序 | `neutron programs install <安装包>`（普通 exe/msi）、`list`、`launch`、`dotnet` | `install` 只负责跑安装器并扫描 Start 菜单；ODIS 这类自带 bundle 的安装器不适用，见下节 |
| 装插件 | `neutron plugins install <file>...`、`list`、`folder` | `.aex/.prm/.zxp/.ccx/.vst3`、脚本、厂商安装器 |
| 运行时版本 | `neutron runtime list`、`install --version <v>`、`prune` | 验收前钉住版本；`prune` 只删无引用的运行时 |
| 干净收尾/提报告 | `neutron teardown [--app <id>]`、`neutron report` | 备份/换运行时前先 teardown；`report` 已脱敏，适合贴 issue/case |

★ **beta 通道移动很快**：测试构建期间 `neutron update` 可能把你降级回上一个正式版（例如 beta.49 时上游明确要求先别 update）。升级前用 `neutron runtime list` 确认当前版本；要固定就 `neutron runtime install --version <v>`。
★ **X11 仍是 Experimental**：官方正式支持 Wayland；beta.46/47 起在持续修 X11 窗口。本 skill 的实测结论只在 Wayland 成立，X11 需自行重跑验收。

### ODIS / 自带 bundle 的安装器（AutoCAD 2026）

**`neutron programs install` 不是 AutoCAD ODIS 的正确入口。** 它做的是“跑安装器 → 扫 Start 菜单 → 记录程序”，
而 ODIS 有自己的 bundle/DDA，CER 1627 还会触发整体回滚。正确顺序：

1. 按 `vendor-autodesk` §5.7 走 ODIS 安装（跳过 CER、处理 DDA）。
2. 在 `<prefix>/neutron-programs.json` 手工注册程序（id/exe/name/shortcut）。
3. 用 `neutron programs launch <id> --prefix <P>` 启动；它会带程序级 DXVK/override/app_id。

`neutron prefix create` 只存在于 beta.47+。beta.45 及更早的部署用：

```bash
WINEPREFIX=<P> WINEARCH=win64 <runtime>/bin/wine wineboot -i
neutron prefix provision <P>
```

★ **认证页不能只靠宿主浏览器**：2026 的登录按钮走 `clic://`，Linux 浏览器没有 handler；
宿主浏览器只能“看页面”，完成认证必须在 AutoCAD 内嵌 WebView2。

### 上游跟进（2.8）

Neutron 的事实（命令、安装方法、运行时版本、X11 状态）有保质期，文档不能靠手工追：

- `scripts/upstream-check.sh` 只读核对 3 个仓库的 latest release/tag；12h 缓存，支持 `--offline` / `--refresh` / `--json`；还会 diff 上游 README 与 release notes，生成命令面/章节变更摘要（`--no-delta` 可关）。
- 漂移时按输出重读 `vendor-adobe` §6.4、`compatibility` §4.1，并重跑受影响 case；确认行为后才更新 `scripts/data/upstreams.json`。
- `route.sh` / `plan.sh` 只读缓存：缓存超过 7 天或检测到漂移会提示；`validate.sh` 永不联网。
- **基线只认实测**：`tested_baseline` 必须来自跑通并验收过的运行时，不能把 `observed`（最新版）当成已支持。`scripts/support-matrix.py --check` 会在 `validate.sh` 里强制这一点。
- 补丁会过时：`patches.json` 支持 `status: retired` 与 `applies_to.runtime_min/max`；超出范围的补丁默认拒绝应用（见 `patching` §7）。
- 仓库的 GitHub Actions 每周跑一次漂移检查并开/更新 issue；它不会自动改文档、推基线或升级 prefix。

## 工具对照

| 工具 | 适合 | 优点 | 注意 |
|---|---|---|---|
| Neutron + Mud Hut | Adobe CC 离线/在线包 | 已处理 VC++/UCRT/字体/webview2/mshtml/DXVK；mudhut 直接吃 ESD 包 | beta；要求 64 位/glibc 2.39+/Wayland；prefix 必须 ext4；Neutron / Mud-Hut / neutron-wine 三个仓库独立发版 |
| 系统 Wine + winetricks | 大多数专业软件、可控性优先 | 透明、可复现、社区资料多 | 一应用一 prefix；不要 sudo；按报错逐个装 verb |
| Wine-Staging/TkG/GE | 需要 staging 补丁或新特性 | 修复/性能更好 | 版本回归多；升级前备份/克隆 prefix |
| Bottles | 想要图形化 prefix 管理 | 快照/回滚、依赖安装、每 bottle 隔离 | 默认 Soda/Wine 不一定适合专业 CAD；仍要看日志 |
| Proton/umu-launcher | 游戏 | Steam 运行时、DXVK/VKD3D 开箱 | 本 skill 不覆盖游戏；不要硬套专业软件流程 |
| Windows VM/双系统 | 许可/稳定性要求高、Wine 明确不支持 | 兼容性最好 | 需要 Windows 许可；不是 Wine 适配 |

## 常见软件族的默认路径

| 软件族 | 默认运行方式 | 先看 |
|---|---|---|
| AutoCAD / Revit / 3ds Max | 独立 prefix；Neutron 可注册为程序；虚拟桌面按运行时实测 | `vendor-autodesk`、`cases/autocad-2025.md`、`cases/autocad-2026.md` |
| Adobe CC（PS/Au/Pr/AE） | Neutron/mudhut（有则用）；否则 Bottles/winetricks + patched Wine | `vendor-adobe`、`cases/audition-2025.md` |
| CATIA | 系统 Wine/Staging；注意句柄上限 | `vendor-dassault` |
| Origin | Neutron/系统 Wine；UCRT + 虚拟桌面 + `wine-nobus` | `vendor-originlab`、`cases/origin-2025b.md` |
| SolidWorks | 只复用通用项；专属结论回 AppDB | `vendor-dassault` 的通用部分 |

## Wine 11 注意

- 新 WoW64 已完成：64 位 prefix 可用 `WINEARCH=wow64`；纯 `win32` 已弃用。32 位能力仍要 `probe-32bit.sh` 实跑。
- NTSync 需要内核 ≥6.14 和 `/dev/ntsync`；缺了可能静默挂死。
- Wayland 驱动仍属实验性；app_id/剪贴板/输入法在改善，但不要把 GUI 结论只建立在“窗口出现”上。
- X11 下 EGL 成为默认 OpenGL 后端，GLX 逐步弃用；图形诊断以日志为准。
