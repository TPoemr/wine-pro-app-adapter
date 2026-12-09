# 社区高频问题速查（症状 → 层 → 处置）

> 来源：WineHQ 论坛/Bugzilla、Arch Wiki、winetricks issue 与 2025–2026 社区讨论。
> 本页只收录**可复现、可判定、对专业软件有影响**的问题；游戏反作弊、帧率调优、DRM 绕过不在范围内。
> 对应的机器可读条目在 `scripts/data/error-signatures.json`、`scripts/data/patches.json`、`scripts/data/plan-rules.json`。

## 目录

- [1. 32/64 位与新 WoW64](#1-3264-位与新-wow64)
- [2. prefix 损坏与文件系统](#2-prefix-损坏与文件系统)
- [3. DLL / 运行库](#3-dll--运行库)
- [4. .NET Framework](#4-net-framework)
- [5. WebView2 / 内嵌浏览器](#5-webview2--内嵌浏览器)
- [6. 图形驱动](#6-图形驱动)
- [7. 音频](#7-音频)
- [8. 字体 / CJK / DPI](#8-字体--cjk--dpi)
- [9. TLS / 网络](#9-tls--网络)
- [10. 安装器 / 16 位 / UAC](#10-安装器--16-位--uac)
- [11. 结构性无解（尽早止损）](#11-结构性无解尽早止损)
- [12. 判读纪律](#12-判读纪律)

## 1. 32/64 位与新 WoW64

| 症状 | 判据 / 处置 |
|---|---|
| `WINEARCH is set to 'win32' but this is not supported in wow64 mode` | Wine 11+ 的新 WoW64 废弃纯 32 位 prefix。删除旧 win32 prefix，重建 64 位（应用需重装）；64 位 prefix 可直接跑 32 位 PE |
| `Bad EXE format` / `starting 64-bit process not supported in 32-bit wineprefix` | `file app.exe` 看 PE32/PE32+，`grep '#arch' <prefix>/system.reg` 看 prefix 位数；两者必须匹配 |
| `0xc000007b` (INVALID_IMAGE_FORMAT) | DLL 位数/版本不对或文件损坏。装与程序同位数的 VC++ redist；不要互拷 System32/SysWOW64 |
| 旧 32 位 prefix 升级 Wine 后全部失效 | 备份 `user.reg`/`system.reg` → 新建 64 位 prefix → 重装应用；不要 `wineboot -u` 硬升 |
| 真正需要 32 位环境（IE6/MDAC 2.8/老 VB6） | 新 WoW64 跑不了；改用 split `wine32` 构建或 32 位 Wine，并接受生态停滞 |

**Gate 检查**：`wow64_prefix`（win32 prefix + 无 `wine64` = fail）。

## 2. prefix 损坏与文件系统

| 症状 | 判据 / 处置 |
|---|---|
| `could not load kernel32.dll c0000135` | 常见 0 字节 DLL、root/sudo 创建、NTFS、磁盘写满。先用全新临时 prefix 验证应用本身 |
| `nodrv_CreateWindow ... no driver could be loaded` | 常与图形驱动缺失同时出现；见 §6。也可能是 prefix 不完整 |
| prefix 在 NTFS / noexec 挂载点 | NTFS：大小写 + exec 语义不可靠；noexec：DLL/启动器无法执行。移到 ext4，或重挂 `exec` |
| 重建 prefix | 备份 → 新建 → 重装；定制 prefix **禁止** `wineboot -u`（revert patched builtin） |

**Gate 检查**：`prefix_fs`、`mount_noexec`。

## 3. DLL / 运行库

| 症状 | 判据 / 处置 |
|---|---|
| `import_dll` 刷屏 / `0xc0000135` | 先看缺的具体库：`api-ms-win-crt-*` → UCRT 转发器；`vcruntime140/msvcp140/mfc140` → VC++；大小写不符 → 大写硬链接 |
| OOM 线性增长 | 多为级联加载失败导致反复重试，不是真泄漏；先修第 1 层再看 RSS |
| 32 位程序缺 x86 运行库 | VC++ redist 的位数必须跟**程序**走，不是跟系统走；64 位系统也要 x86 redist |

脚本：`install-ucrt-fwd.sh`、`fix-dll-case.sh`；数据：`error-signatures.json` 的 `import-dll-missing` / `dll-not-found`。

## 4. .NET Framework

| 症状 | 判据 / 处置 |
|---|---|
| `mscoree.dll not found` / CLR 初始化失败 | 先卸 Wine Mono；用干净/克隆 prefix；`dotnet40` → `dotnet48` 顺序装；设 `*mscoree=native` |
| dotnet48 安装卡住/无输出 | 正常现象，8–12 分钟；不要中断，不要并发装第二个 verb |
| 装完仍报 .NET 版本不对 | 检查程序要求的 CLR 版本与 prefix 位数；32 位应用要 x86；必要时 `winetricks --force dotnet48` |
| `0xc000007b` 与 .NET 同时出现 | 优先怀疑位数混用/坏 DLL，而不是“缺 .NET” |

**注意**：.NET 安装会长时间写 prefix；装之前关闭该 prefix 下所有 Wine 进程。脚本只给 manual 配方，不自动装。

## 5. WebView2 / 内嵌浏览器

| 症状 | 判据 / 处置 |
|---|---|
| 登录页/内嵌面板白屏、黑洞 | 日志常见 `DCompositionCreateDevice failed (0x80004001)`；mainline Wine 的 dcomp 是 stub（Bug 58921） |
| WebView2 已装但仍白屏 | 对 **msedgewebview2.exe** 单独设 Win7（`HKCU\Software\Wine\AppDefaults\msedgewebview2.exe` → `Version=win7`）；补丁 `webview2-win7` |
| 运行时装不上 | 用 Evergreen **Standalone** Installer，不用 Bootstrapper；检查 `C:\Program Files (x86)\Microsoft\EdgeWebView\Application` |
| `--disable-gpu` 无效 | 该问题在 DComp 层，不是 GPU 层；不要在这上面反复试 |

## 6. 图形驱动

| 症状 | 判据 / 处置 |
|---|---|
| 黑屏/花屏/`nodrv_CreateWindow` | 检查 32 位 OpenGL/Vulkan：`lib32-mesa` 或 `lib32-nvidia-utils`；Wayland 下不要强设 `DISPLAY` |
| 默认落到 llvmpipe | `vulkaninfo` 看 deviceType；必要时 `patch prefer-discrete-gpu`；不要手设 `MESA_LOADER_DRIVER_OVERRIDE` |
| Optimus 双显卡 | 用 `prime-run`，不要 Bumblebee/optirun；确认选中的是独显 |

## 7. 音频

| 症状 | 判据 / 处置 |
|---|---|
| 完全无声 | 先确认 32 位 `libpulse` + `pipewire-pulse` 已装；`winecfg` 里只能选一个输出设备 |
| winecfg 显示 driver 为空 | `HKCU\Software\Wine\Drivers` 的 `Audio` 设为 `pulse`（补丁 `audio-pulse-driver`） |
| Test Sound 无声但应用有声 | Wine 10.18 的已知回归，11.0-rc1 已修；升级 Wine 即可 |

**Gate 检查**：`lib32_runtime`（缺 libpulse/gnutls/GL 会给 warning）。

## 8. 字体 / CJK / DPI

| 症状 | 判据 / 处置 |
|---|---|
| 中文方框/乱码 | 装 `noto-fonts-cjk`/`fonts-noto-cjk`，`fc-list :lang=zh` 确认；用 `Fonts\Replacements` 映射 SimSun/微软雅黑/MS Shell Dlg → Noto Sans CJK SC（补丁 `fonts-cjk-substitutes`） |
| 字发虚/发糊 | 开 ClearType：`FontSmoothing=2`、`FontSmoothingType=2`（补丁 `fontsmooth-rgb`） |
| 高 DPI 下 UI 太小 | `LogPixels=0x78`（120 DPI，补丁 `dpi-120`）；一次只改一个缩放项，改完重启应用 |
| 缺西文字体 | `winetricks corefonts`；allfonts 是最后手段 |

**Gate 检查**：`cjk_fonts`。

## 9. TLS / 网络

| 症状 | 判据 / 处置 |
|---|---|
| `Failed to load libgnutls, secure connections will not be available` | 装 32 位 GnuTLS：Arch `lib32-gnutls`，Debian `libgnutls30:i386`；装完确认 `ldconfig` 能查到 |
| 登录/更新失败但浏览器正常 | 同上；也可能是应用强制 TLS 1.3/证书固定，Wine 版本过旧 |
| 代理/证书 | 用 `WINHTTP` 相关日志定位；不要往 prefix 里塞随机 DLL |

## 10. 安装器 / 16 位 / UAC

| 症状 | 判据 / 处置 |
|---|---|
| 16 位安装器崩溃 | Wine 11 新 WoW64 的 16 位 thunk 有已知回归（Bug 60389）；换经典 WoW64/32 位构建或等修复 |
| 安装器要求管理员 | 不要用 `sudo wine`；用普通用户运行，必要时在 prefix 内用 `winecfg` 调 Windows 版本 |
| 安装器静默退出无日志 | `bash -x` 包启动器；`set -e` 是常见元凶（本 skill 脚本禁用） |

## 11. 结构性无解（尽早止损）

- 内核态反作弊、内核驱动、加密狗/硬件 DRM。
- 依赖 Hyper-V/WSL/特定 Windows 内核服务的软件。
- 纯 MSIX/APPX 且无 win32 入口。
- AppDB 明确 Garbage 且无社区 workaround。

遇到这些：`gate.sh` 判 no-go → `evolve.sh --status blocked` 留止损判据，不要反复试。

## 12. 判读纪律

1. **先证据后动作**：日志关键词 → `error-signatures.json` → 层 → 补丁/手动步骤。
2. **AppDB 会过期**：所有远端结论标来源等级，跨 Wine 版本复用前重验。
3. **一次只改一层**：改完立刻 `verify-app.sh`，没改善就回滚。
4. **不自动装宿主包**：lib32 运行库、字体、内核模块需要用户/包管理器完成，脚本只报告缺什么。
5. **失败也是资产**：结构性无解写 `blocked` case，附 5 分钟止损判据。

## 来源

- WineHQ Bug 58921（WebView2 / dcomp）：https://bugs.winehq.org/show_bug.cgi?id=58921
- WineHQ Bug 58949（声音回归，11.0-rc1 修复）：https://bugs.winehq.org/show_bug.cgi?id=58949
- WineHQ Bug 60389（新 WoW64 16 位安装器）：https://bugs.winehq.org/show_bug.cgi?id=60389
- WineHQ Bug 32479（32 位 GnuTLS）：https://bugs.winehq.org/show_bug.cgi?id=32479
- WineHQ 论坛：WINEARCH=win32 被新 WoW64 拒绝：https://forum.winehq.org/viewtopic.php?p=143147
- WineHQ 论坛：Application could not be started / Bad EXE format：https://forum.winehq.org/viewtopic.php?p=134832
- Arch Wiki Wine（WoW64/音频/字体）：https://wiki.archlinux.org/title/Wine
- Arch BBS：nodrv_CreateWindow + kernel32 c0000135：https://bbs.archlinux.org/viewtopic.php?pid=2119629
- Wine 11.21 发布说明（WoW64/32 位 OpenGL）：https://www.phoronix.com/news/Wine-11.21-Released
