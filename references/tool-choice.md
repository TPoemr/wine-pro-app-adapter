# 工具选型：先选对运行方式，再谈适配

不同软件不该套同一套工具。先按下面的顺序分类，再进入五层流程。

## 决策顺序

1. **有 Linux 原生版吗？** 有 → 用原生版，本 skill 不适用。
2. **是 Steam/Proton 游戏吗？** 是 → 用 Proton / `umu-launcher`，本 skill 不适用。
3. **是 Adobe CC（Photoshop/Audition/Premiere/After Effects）吗？**
   - 有 Neutron + Mud Hut：优先 `mudhut install --method offline|download`，见 `vendor-adobe`。
   - 没有 Neutron：Bottles 建独立 bottle + winetricks；新版 CC 往往需要 patched Wine，预期会踩 IE9/登录白框，先做可行性判断。
4. **是 CAD/CAE/科研软件（AutoCAD、CATIA、Origin、SolidWorks…）吗？**
   - 优先独立 prefix + 系统 Wine/Staging + winetricks；按五层关卡排查。
   - 先查 `cases/` 和 vendor 文档；产品专属 workaround 不跨产品套用。
5. **是 32 位老软件/老安装器吗？**
   - 先跑 `probe-32bit.sh` 实跑；Wine 11 的新 WoW64 下 `win32` 纯 32 位 prefix 已弃用，优先 64 位 prefix + WoW64，必要时才用旧版/旧构建。
6. **只是安装包/依赖问题吗？** 先跑 `analyze-installer.sh` 预检，再决定装什么，不要先全量 winetricks。

## 工具对照

| 工具 | 适合 | 优点 | 注意 |
|---|---|---|---|
| Neutron + Mud Hut | Adobe CC 离线/在线包 | 已处理 VC++/UCRT/字体/webview2/mshtml/DXVK；mudhut 直接吃 ESD 包 | beta；要求 64 位/glibc 2.39+/Wayland；prefix 必须 ext4；上游 Nico-LaFoucate/Neutron |
| 系统 Wine + winetricks | 大多数专业软件、可控性优先 | 透明、可复现、社区资料多 | 一应用一 prefix；不要 sudo；按报错逐个装 verb |
| Wine-Staging/TkG/GE | 需要 staging 补丁或新特性 | 修复/性能更好 | 版本回归多；升级前备份/克隆 prefix |
| Bottles | 想要图形化 prefix 管理 | 快照/回滚、依赖安装、每 bottle 隔离 | 默认 Soda/Wine 不一定适合专业 CAD；仍要看日志 |
| Proton/umu-launcher | 游戏 | Steam 运行时、DXVK/VKD3D 开箱 | 本 skill 不覆盖游戏；不要硬套专业软件流程 |
| Windows VM/双系统 | 许可/稳定性要求高、Wine 明确不支持 | 兼容性最好 | 需要 Windows 许可；不是 Wine 适配 |

## 常见软件族的默认路径

| 软件族 | 默认运行方式 | 先看 |
|---|---|---|
| AutoCAD / Revit / 3ds Max | 独立 prefix + 系统 Wine/Staging；虚拟桌面 | `vendor-autodesk`、`cases/autocad-2025.md` |
| Adobe CC（PS/Au/Pr/AE） | Neutron/mudhut（有则用）；否则 Bottles/winetricks + patched Wine | `vendor-adobe`、`cases/audition-2025.md` |
| CATIA | 系统 Wine/Staging；注意句柄上限 | `vendor-dassault` |
| Origin | Neutron/系统 Wine；UCRT + 虚拟桌面 + `wine-nobus` | `vendor-originlab`、`cases/origin-2025b.md` |
| SolidWorks | 只复用通用项；专属结论回 AppDB | `vendor-dassault` 的通用部分 |

## Wine 11 注意

- 新 WoW64 已完成：64 位 prefix 可用 `WINEARCH=wow64`；纯 `win32` 已弃用。32 位能力仍要 `probe-32bit.sh` 实跑。
- NTSync 需要内核 ≥6.14 和 `/dev/ntsync`；缺了可能静默挂死。
- Wayland 驱动仍属实验性；app_id/剪贴板/输入法在改善，但不要把 GUI 结论只建立在“窗口出现”上。
- X11 下 EGL 成为默认 OpenGL 后端，GLX 逐步弃用；图形诊断以日志为准。
