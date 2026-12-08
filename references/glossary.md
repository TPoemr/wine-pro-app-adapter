# 术语表

> Wine 与 Windows 图形栈的术语对非专家基本是黑话。本表按"排查时会遇到"的顺序排列，每条给**一句话定义 + 为什么它会导致问题**。
> 遇到不认识的词先查这里，再往下读 references。

## 目录

- [A. Wine 基础](#a-wine-基础)
- [B. DLL 与运行库](#b-dll-与运行库)
- [C. 窗口与图形](#c-窗口与图形)
- [D. 会话与桌面集成](#d-会话与桌面集成)
- [E. 诊断术语](#e-诊断术语)

---

## A. Wine 基础

### Wine
不是模拟器，也不是虚拟机。它把 Windows API 调用实时翻译成 POSIX 系统调用，在 Linux 上直接跑 Windows 程序的**PE 二进制**。没有 Windows 内核，所以内核驱动、内核态反作弊、依赖内核对象的 DRM 天然做不了。

### prefix（前缀）
一个目录，装着"一个假装的 Windows 系统"：注册表（`user.reg`/`system.reg`）、`drive_c`（相当于 C 盘）、`drive_c/windows/system32`（系统 DLL）。**一应用一 prefix** 是本 skill 的硬原则——不同软件的 DLL 和注册表互相污染会让一个 prefix 坏一片。

### WINEARCH
prefix 的架构：`win64` 或 `win32`。**在 prefix 首次创建时确定，之后不可更改**。设错只能删了重建。验证：`grep '#arch' <prefix>/system.reg`。

### WoW64
Windows 的 32 位子系统，让 64 位 Windows 能跑 32 位程序。Wine 在 `win64` prefix 下靠它跑 32 位 exe。**WoW64 是访问违例（`0xc0000005`）的常见来源**——如果 32 位程序在 64 位 prefix 里崩，试试纯 `win32` prefix。

### wineboot
Wine 的"开机"程序，初始化 prefix。`wineboot -u` 是更新/修复 prefix 的常规操作。**★ 但在定制 Wine（如 Neutron）的 prefix 上禁止执行**——它会 revert 掉 patched natives（`dwrite`/`dcomp`/`dxcore`），图形栈退回原状。

### wineserver
Wine 的常驻服务进程，管理一个 prefix 下的所有 Wine 进程、共享内存、注册表。**它是长驻的，继承的是它自己被启动时的环境**——这决定了程序拿到的 locale。`wineserver -k` 会杀掉该 prefix 下**所有**进程，不要在启动器里调用。

### winetricks
社区维护的脚本工具，用来一键装运行库（`vcrun2022`、`dotnet48`）、字体（`corefonts`、`cjkfonts`）、组件（`msxml6`、`gdiplus`）。`winetricks alldlls=default` 是**修坏 prefix 的急救命令**（清空所有自定义 DLL override）。

---

## B. DLL 与运行库

### native / builtin
两种 DLL 来源：
- **native**：Windows 原版 DLL（微软真品，或软件自带）
- **builtin**：Wine 自己重新实现的同名 DLL

选择逻辑：应用自带 DLL 被 Wine 内置实现错误替换时用 `native`；Wine 有稳定实现时用 `builtin`。两处配置语法相似，约定写法不同（见下）。

### WINEDLLOVERRIDES（环境变量）
Wine 官方语法：`module[,module...]={native|builtin}[,{b|n}]`，**override 只首字母有效**（`n`=native、`b`=builtin），所以全单词也合法。约定用单字符：
- `=` 后逗号分隔**加载顺序**：`n,b` = 先试 native，失败回落 builtin
- 分号分隔**不同 DLL**：`comdlg32=n,b;shell32=b`；`=` 前逗号也可并列多 DLL（`shell32,shlwapi=b`）
- 空值 = **禁用**该 DLL

```bash
export WINEDLLOVERRIDES="mscoree=n;mshtml=b"
```

### DllOverrides（注册表）
位置：`HKCU\Software\Wine\DllOverrides`，实际存在 prefix 的 `user.reg`。
约定**全单词**：`"native,builtin"`（Wine 同样按首字母解析，但统一写全词便于区分）。

```text
"vcruntime140"="native,builtin"
```

**★ 真正的坑是同一 DLL 在两处设了不同策略**：环境变量优先，注册表改了会像没生效。这是本 skill 遇到最高频的坑。

### API set 转发器
Windows 10 起，许多系统 DLL 不再直接存在，而是通过 `api-ms-win-*.dll` 这类**转发器**间接指向真正的实现。微软真品的 VC++ 运行库重度依赖它们：
- `msvcp140.dll` 依赖 `VCRUNTIME140.dll` + 12 个 `api-ms-win-crt-*`
- `vcruntime140.dll` 依赖 5 个 `api-ms-win-crt-*`

**Wine 的 ntdll 不含这些映射**（`strings ntdll.dll | grep api-ms-win-crt` 为 0 次），部分定制 Wine（Neutron）还把 `ucrtbase` 换成精简版。转发器缺失 → `vcruntime140` 加载失败 → `msvcp140` 失败 → 业务 DLL 全级联失败 → 程序反复重试 → **内存每秒涨数百 MiB → OOM**。

### UCRT
Universal C Runtime，微软的 C 运行库（`ucrtbase.dll`）。VC++ 2015 及以后版本的运行库都建立在它之上。

### VC++ 运行库
`vcruntime140.dll`、`msvcp140.dll` 及一系列变体（`_1`、`_atomic_wait`、`_codecvt_ids`、`concrt140`、`vcomp140` 等）。专业软件几乎都依赖。**ext4 大小写敏感**：程序 import 表写 `VCRUNTIME140.dll`，磁盘上是 `vcruntime140.dll`，Wine 按精确大小写找不到。

---

## C. 窗口与图形

### DWM
Desktop Window Manager，Windows 的合成器。**它负责绘制窗口的非客户区**——也就是标题栏上的最小化/最大化/关闭三个按钮。Wine 没有 DWM，所以**自绘标题栏的应用（AutoCAD、Origin）在 Wine 下三按钮会消失**。解法是 Wine 虚拟桌面。

### 虚拟桌面（virtual desktop）
`wine explorer /desktop=Name,WxH app.exe`。让 Wine 自己扮演窗口管理器，给窗口套一层**真窗框**，三按钮由 Wine 绘制，绕开对 DWM 的依赖。

### 命中测试（hit test）
判断鼠标落在窗口的哪个区域（客户区 / 标题栏 / 按钮 / 边框）。Wine 的 `handle_nc_hit_test` 负责此逻辑。**虚拟桌面贴屏幕边缘时，坐标会算错**：点还原按钮被判定成标题栏 → 发 `WM_SYSCOMMAND f012`（SC_MOVE，拖动）而非 `f120`（SC_RESTORE，还原）→ 表现为"要点很多次才还原"。

### SC_RESTORE / SC_MOVE
`WM_SYSCOMMAND` 的参数。`f120` = `SC_RESTORE`（还原窗口），`f012` = `SC_MOVE + HTCAPTION`（拖动标题栏），`f030` = `SC_MAXIMIZE`（最大化）。**看日志里出现哪个，就知道点击被识别成了什么**。

### EGL
Embedded GL，现代 Linux 上 OpenGL ES 的接口层。Wine 的图形初始化走 EGL。Origin 的 3D 用自带 ANGLE（OpenGL ES → Vulkan），依赖 EGL。

### Mesa
Linux 上的开源 OpenGL 实现。**驱动选择由 Mesa 自动完成**：AMD 卡选 `radeonsi`，Intel 选 `iris`/`anv`。**手动设 `MESA_LOADER_DRIVER_OVERRIDE` 经常出错**——`radeon` 已从新版 Mesa 移除，`iris` 不支持 AMD Vega/Cezanne。

### llvmpipe
Mesa 的**软件光栅化**后备。当没有可用 GPU 驱动时，一切渲染走 CPU。识别：`glxinfo | grep "OpenGL renderer"` 显示 `llvmpipe`。**跑 3D 会慢到不可用**，必须确认没落到这里。

### DXVK / VKD3D
把 Direct3D 调用翻译成 Vulkan 的转换层。DXVK 管 D3D9/10/11，VKD3D-Proton 管 D3D12。需要可用的 Vulkan 驱动（`vulkaninfo` 验证）。**不要预设“专业软件一定不用 DXVK”**：有些 CAD 走 OpenGL/ANGLE，但 AutoCAD 2025、Audition 2025 在 Wine 下实测会走 DXVK；以日志里的 `DXVK` / `Found device` / `D3D11InternalCreateDevice` 为准。

### ANGLE
Almost Native Graphics Layer Engine，Chromium 项目的图形抽象层。把 OpenGL ES 翻译到 Vulkan/D3D。Origin 的 3D 图形走这条路径，**不经过 DXVK**。

### CSMT
Command Stream Multi-Threading，Wine 的多线程命令流优化。老版本需要手动开关，新版默认。遇到图形卡顿可作为排查项，但不是首选。

---

## D. 会话与桌面集成

### Wayland / X11
两种 Linux 显示协议。Wayland 是新协议，X11 是老的。Wine 两套驱动都有（`winewayland` / `winex11`），**行为不同**。Wayland 会话下应清除 `DISPLAY` 只留 `WAYLAND_DISPLAY`，否则 Wine 会同时尝试两套 → 各种怪问题。

### app_id
Wayland 下窗口的标识符。**桌面环境靠它把运行中的窗口匹配回 `.desktop` 条目**，从而决定任务栏图标和分组。Wine 用 `NEUTRON_WAYLAND_APP_ID` 设置它。三处必须一致（都等于 `.desktop` 文件名）：

```text
Icon=<id>
StartupWMClass=<id>
Exec=env NEUTRON_WAYLAND_APP_ID=<id> ...
```

不一致 → 任务栏图标错误、窗口被分到错误的组。

### locale
语言/区域设置。**Wine 程序的界面语言由 wineserver 启动时的环境决定**，不是启动器设的。wineserver 已在英文环境下起来，之后启动的程序就是英文界面——需要关闭软件后重启 wineserver。

### .desktop 文件
Linux 桌面的应用入口配置，放在 `~/.local/share/applications/`。`Icon=`、`StartupWMClass=`、`Exec=` 三个字段决定图标和窗口匹配。改完要重建缓存：

```bash
gtk-update-icon-cache -f ~/.local/share/icons/hicolor
update-desktop-database ~/.local/share/applications
```

---

## E. 诊断术语

### WINEDEBUG
控制 Wine 输出哪些调试日志。语法 `[class][+|-]channel[,...]`，class 取 `err`/`warn`/`fixme`/`trace`。常用：`+loaddll`（DLL 加载）、`+win,+user32`（窗口消息，本项目实测有效）、`+timestamp,+tid`（时序和线程）。X11 通道名是 `x11drv`（不是 `winex11`）；具体通道随 Wine 版本可能变化，用 `WINEDEBUG=+help` 查看当前构建的列表。

### import_dll
Wine 加载器解析 DLL 导入表的过程。日志 `err:module:import_dll Library X (which is needed by Y) not found` 表示**在依赖解析阶段就失败**，程序根本没起来。

### wchan
`/proc/<pid>/task/<tid>/wchan`，显示线程在内核里等待什么。`futex` = 等锁，`hrtimer_nanosleep` = 睡眠，空 = 在跑。

### voluntary_ctxt_switches
自愿上下文切换次数。**间隔数秒抓两次快照，这个值暴增 = 线程在自旋**（不是死锁）。本 skill 用它区分"卡死"的两种性质。

### OOM killer
Linux 内核在内存耗尽时杀进程的机制。日志在 `journalctl -k`。Wine 程序被 OOM 杀时，退出码也是非 0——**不要用退出码判断程序是否正常运行**。

### 陈旧 socket
`/tmp/.wine-<uid>/server-*/` 下的残留目录。wineserver 死后目录还在但没有 `socket` 文件，新启动的 Wine 会去连这个死 socket → 打不开。**只删没有 socket 文件的目录**（有 socket 说明 wineserver 还活着）。

### D-Bus 锁反转
Wine 的 `mountmgr.sys` 主线程持 `device_section` 临界区处理 MOUNTMGR 的 IOCTL；宿主 `udisks2` 线程同时在收 D-Bus 系统总线的属性变更信号（bluez/UPower/NetworkManager 都在刷事件）。两者互相等待 → 锁反转 → prefix 的"启动完成"事件永不置位 → **永远卡在"正在初始化"**。解法：用用户命名空间遮住 `/run/dbus`（`wine-nobus.sh`）。

---

## 相关文档

- 完整方法论：`methodology.md`
- 故障诊断：`diagnostics.md`
- 厂商专项：`references/vendor-*.md`
