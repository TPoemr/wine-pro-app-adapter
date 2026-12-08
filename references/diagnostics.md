# Wine 故障诊断手册

> **本文档定位**：Wine 故障诊断手册，按「症状 → 根因 → 处置」组织，**自包含**——排障时只看本文件即可。
> 通用安装与适配方法（构建选择、prefix 管理、DLL override、图形栈、安全边界）见本 skill 的 `methodology.md`；各厂商专属细节见本 skill 的 `vendor-<厂商>.md`。

> 组织方式：**症状 → 根因 → 处置**。
> 来源标注：【官方】= Wine 官方文档 / man page；【社区】= 社区经验或本项目实测。

相关来源链接：

- man wine：https://manpages.debian.org/testing/wine/wine.1.en.html
- WineHQ Wiki（已知问题）：https://wiki.winehq.org/Known_Issues
- Wine-Staging：https://wiki.winehq.org/Wine-Staging
- ArchWiki 中文 Wine：https://wiki.archlinuxcn.org/zh-cn/Wine

---

## 目录

- [0. 诊断总原则](#0-诊断总原则)
  - [0.1 ★ `pgrep -f` 会匹配到你自己的那条命令行](#01-pgrep-f-会匹配到你自己的那条命令行)
- [1. WINEDEBUG 语法](#1-winedebug-语法)
  - [1.1 class（消息级别）](#11-class消息级别)
  - [1.2 channel（通道名）](#12-channel通道名)
  - [1.3 调试常用组合](#13-调试常用组合)
  - [1.4 `+relay` 输出爆炸时的处理](#14-relay-输出爆炸时的处理)
- [2. 错误码速查](#2-错误码速查)
  - [2.1 `0xc0000005` — STATUS_ACCESS_VIOLATION（访问违例）](#21-0xc0000005--status_access_violation访问违例)
  - [2.2 `0xc000001d` — STATUS_ILLEGAL_INSTRUCTION（非法指令）](#22-0xc000001d--status_illegal_instruction非法指令)
  - [2.3 `0xc0000135` — STATUS_DLL_NOT_FOUND（缺 DLL）](#23-0xc0000135--status_dll_not_found缺-dll)
- [3. 死锁诊断](#3-死锁诊断)
  - [3.1 必须加的三个通道](#31-必须加的三个通道)
  - [3.2 ★ 识别特征串](#32--识别特征串)
  - [3.3 处置](#33-处置)
- [4. 崩溃分析（winedbg + /proc/pid/maps）](#4-崩溃分析winedbg--procpidmaps)
  - [4.1 winedbg attach 与 bt](#41-winedbg-attach-与-bt)
  - [4.2 把地址映射到模块偏移（`/proc/<pid>/maps`）](#42-把地址映射到模块偏移procpidmaps)
- [5. 无 ptrace 的线程快照法（★ 本项目实测有效的土办法）](#5-无-ptrace-的线程快照法-本项目实测有效的土办法)
  - [5.1 快照脚本](#51-快照脚本)
  - [5.2 一行版（快速看）](#52-一行版快速看)
  - [5.3 ★ 判读规则](#53--判读规则)
  - [5.4 配合 relog 定位自旋函数](#54-配合-relog-定位自旋函数)
- [6. OOM 诊断](#6-oom-诊断)
  - [6.1 确认 RSS 是线性暴涨（而不是一次性大分配）](#61-确认-rss-是线性暴涨而不是一次性大分配)
  - [6.2 ★ 用 `WINEDEBUG=+loaddll` 统计同一 DLL 被加载次数](#62--用-winedebugloaddll-统计同一-dll-被加载次数)
  - [6.3 处置](#63-处置)
- [7. DLL 加载日志判读](#7-dll-加载日志判读)
  - [7.1 两种关键日志行](#71-两种关键日志行)
  - [7.2 ★ 必须按 PID 分组统计](#72--必须按-pid-分组统计)
  - [7.3 判读清单](#73-判读清单)
- [8. 启动脚本静默退出](#8-启动脚本静默退出)
  - [8.1 ★ 根因：`set -euo pipefail` + 命令返回非零](#81--根因set--euo-pipefail--命令返回非零)
  - [8.2 处置：给可能返回非零的命令加保护](#82-处置给可能返回非零的命令加保护)
  - [8.3 ★ 定位方法：`bash -x` + tail](#83--定位方法bash--x--tail)
  - [8.4 稳妥的启动脚本骨架](#84-稳妥的启动脚本骨架)
- [9. 陈旧 wineserver socket](#9-陈旧-wineserver-socket)
  - [9.1 诊断](#91-诊断)
  - [9.2 ★ 处置：只删没有 socket 文件的目录](#92--处置只删没有-socket-文件的目录)
  - [9.3 首选正规做法（能停掉就停掉）](#93-首选正规做法能停掉就停掉)
- [10. locale 问题](#10-locale-问题)
  - [10.1 ★ 根因：locale 由 wineserver 启动时的环境决定](#101--根因locale-由-wineserver-启动时的环境决定)
  - [10.2 处置](#102-处置)
  - [10.3 ★ 绝对不要在启动器里调 `wineserver -k`](#103--绝对不要在启动器里调-wineserver--k)
  - [10.4 相关：字体导致的"看起来像 locale 问题"](#104-相关字体导致的看起来像-locale-问题)
- [11. D-Bus 锁反转死锁](#11-d-bus-锁反转死锁)
  - [11.1 ★ 根因：mountmgr.sys 与 udisks2 互相等待](#111--根因mountmgrsys-与-udisks2-互相等待)
  - [11.2 诊断](#112-诊断)
  - [11.3 ★ 处置：用用户命名空间遮住 `/run/dbus`](#113--处置用用户命名空间遮住-rundbus)
- [12. 重建 prefix（终极手段）](#12-重建-prefix终极手段)
  - [12.1 备份](#121-备份)
  - [12.2 重建](#122-重建)
  - [12.3 切换与回退](#123-切换与回退)
- [13. 窗口 / 三按钮 / 虚拟桌面诊断](#13-窗口--三按钮--虚拟桌面诊断)
  - [13.1 ★ 根因：自绘标题栏 + Wine 没有 DWM 合成器](#131--根因自绘标题栏--wine-没有-dwm-合成器)
  - [13.2 ★ 虚拟桌面不要铺满屏幕（症状 B 的根因）](#132--虚拟桌面不要铺满屏幕症状-b-的根因)
  - [13.3 诊断工具](#133-诊断工具)
- [附：症状 → 章节速查表](#附症状--章节速查表)

---

## 0. 诊断总原则

1. **先看有没有日志，再猜。** 一切"启动了但没反应"的问题，第一步都是加 `WINEDEBUG` 抓日志。
2. **一次只改一个变量。** 改 override、换渲染器、装运行库三件事不要一次做完。
3. **在可复现的最小 prefix 上重现。** 污染的 prefix 会让日志里充满无关噪声（见 §12）。
4. **进程是多个的。** wineserver + services.exe + 你的程序，日志要按 PID 分组（见 §7）。

```bash
# 通用抓日志骨架
export WINEPREFIX="$HOME/wineprefixes/app"
export WINEDEBUG="err+all,warn+all"
wine app.exe 2>app.log; echo "exit=$?"
wc -l app.log
grep -iE 'err:|fixme:.*(fail|error)' app.log | head -40
```

### 0.1 ★ `pgrep -f` 会匹配到你自己的那条命令行

【本项目实测】用 `pgrep -af wine` 查进程，输出里出现一个**巨大**的、命令行长达几千字符的进程 —— 那不是 wine，那是**正在执行这条 pgrep 的外层 shell**（`bash -c '... pgrep -af wine ...'`）。它的命令行里含 "wine"，自然被 `-f`（匹配完整命令行）命中。

后果：① 输出被噪声淹没，看起来"wine 在跑"；② 拿这个 PID 去 `kill` / `cat /proc/<pid>/environ` / 读 `/proc/<pid>/status`，读的是自己的 shell，结论全错。**这类误判会让人以为"进程还在、只是没界面"，从而放弃真正的排查方向。**

```bash
# ✗ 会自匹配（外层 shell 的命令行含 wine）
pgrep -af wine

# ✓ 办法 1：字符类打断自匹配（模式串 "[w]ine" 不等于命令行里的 "wine"）
pgrep -af '[w]ine'

# ✓ 办法 2：按进程名精确匹配（不含参数，最稳）
pgrep -ax wineserver
pgrep -ax wine64-preloader

# ✓ 办法 3：自己起进程时存 PID，之后用 PID 判断存活
"$WINE" app.exe & pid=$!
kill -0 "$pid" 2>/dev/null && echo "还活着"
```

★ 同理适用于 `ps aux | grep wine`（要写 `| grep '[w]ine'`）和 `grep -c` 统计。**诊断脚本里凡是按名字找进程的地方，都要用 `-x` 或字符类打断。**

---

## 1. WINEDEBUG 语法

【官方】man wine：`WINEDEBUG` 的格式为 `[class][+|-]channel[,channel2,...]`，可以多次出现并用空格分隔。

### 1.1 class（消息级别）

| class | 含义 | 用途 |
|---|---|---|
| `err` | 错误 | ★ 排障默认必开，噪声最小 |
| `warn` | 警告 | 常用来定位"能跑但不对" |
| `fixme` | 未实现/部分实现提示 | 大量出现说明程序用到了 Wine 没做完的 API |
| `trace` | 每条调用跟踪 | 噪声巨大，只在缩小范围后开 |

### 1.2 channel（通道名）

常用通道：`loaddll`（DLL 加载）、`module`（模块/导入解析）、`relay`（所有 API 调用转发）、`seh`（异常分发）、`tid`（线程 ID 前缀）、`process`（进程创建）、`ntdll`、`kernel32`、`msi`（安装器）、`wininet`（网络）、`gdi`、`wined3d`、`dinput`、`mountmgr`（挂载/设备）、`server`（wineserver 通信）。

★ **`+tid` 是让日志可用的关键**：没有它你无法区分是哪个线程/进程打的日志。

### 1.3 调试常用组合

```bash
# 组合 1：日常排障（★ 默认起点，噪声小）
export WINEDEBUG="err+all,warn+all"
# 等价写法
export WINEDEBUG="+err,+warn"

# 组合 2：缺 DLL / 加载失败
export WINEDEBUG="err+module,err+loaddll,fixme+module"

# 组合 3：死锁 / 挂起
export WINEDEBUG="err+all,+tid,+seh,+process"

# 组合 4：安装器（MSI）问题
export WINEDEBUG="err+all,fixme+msi,fixme+ole,fixme+advapi"

# 组合 5：网络/许可校验
export WINEDEBUG="err+all,fixme+wininet,fixme+ws2_32,fixme+crypt"

# 组合 6：图形问题
export WINEDEBUG="err+all,fixme+wined3d,fixme+d3d,fixme+opengl,err+gdi"

# 组合 7：静默所有输出（★ 确认程序能跑起来时用，日志被压掉）
export WINEDEBUG="-all"

# 组合 8：只留某类，其余全关（★ 推荐，比 +all 干净得多）
export WINEDEBUG="-all,+loaddll,+module,+tid"

# 临时单次运行
WINEDEBUG="err+all,+tid" wine app.exe 2>run.log
```

★ **注意 `WINEDEBUG=-all` 会把 err 也关掉。** 排障时不要用 `-all`；若必须用（比如程序把 stderr 撑爆），改成 `WINEDEBUG="-all,+err"`。

### 1.4 `+relay` 输出爆炸时的处理

★ `+relay` 会为**每一次** API 调用打一行，几十秒就能产生几十 GB 日志，直接把磁盘写满、把排查拖死。**不要直接开着跑完整个流程。**

正确做法：**先限时跑一分钟存日志，再用 awk 聚合找高频调用。**

```bash
# 步骤 1：限时跑 60 秒，只开 relay + tid，输出到文件（不是终端！）
export WINEPREFIX="$HOME/wineprefixes/app"
timeout 60 env WINEDEBUG="relay,tid" wine app.exe > relay.log 2>&1
#   ★ 用 timeout 防止无限跑；重定向到文件避免终端卡死
ls -lh relay.log     # 观察体积，60 秒通常几百 MB 到几 GB

# 步骤 2：用 awk 聚合出高频调用（★ 核心技巧）
# 提取 relay 行里的 "模块:函数" 部分，统计次数
awk '/^[0-9a-f]+:trace:relay:/ {
        line=$0
        sub(/^[0-9a-f]+:trace:relay:/, "", line)
        # relay 行形如:  Module:Function (args...) retval=... ret=...
        n=index(line, " ")
        key=(n>0)?substr(line,1,n-1):line
        cnt[key]++
     }
     END { for (k in cnt) printf "%10d  %s\n", cnt[k], k }' relay.log \
  | sort -rn | head -50
#   → 最高频的调用通常就是死循环/自旋的元凶

# 步骤 3：如果是某个函数反复调用，看它的调用参数分布
grep -F 'ntdll:RtlAllocateHeap' relay.log | head -20

# 步骤 4：只看某个模块（缩小范围再跑一次）
timeout 60 env WINEDEBUG="-all,+relay,+tid" \
  sh -c 'wine app.exe' 2>relay2.log
#   无法按模块过滤 relay，只能事后 grep：
grep -F 'gdi32:' relay2.log | awk '{print $2}' | sort | uniq -c | sort -rn | head

# 步骤 5：清掉大日志（★ 别留着占磁盘）
rm -f relay.log relay2.log
```

★ **判读**：如果最高频的调用是同一个函数（如 `RtlEnterCriticalSection`、`WaitForSingleObject`、`NtQueryInformationProcess`）且每秒数万次，那是**自旋/忙等**，不是正常业务逻辑。结合 §5 的线程快照判断。

---

## 2. 错误码速查

### 2.1 `0xc0000005` — STATUS_ACCESS_VIOLATION（访问违例）

**症状**：程序启动或操作中途弹窗"程序已停止工作"，或日志里出现 `err:seh:setup_exception stack overflow` / `wine: Unhandled exception 0xc0000005`。

**根因**：
1. 某个 API Wine 未实现或行为不对，程序拿到 NULL/野指针继续写。
2. DLL override 配错：native DLL 与 builtin DLL 混用导致结构体布局不一致。
3. 32 位程序跑在 win64 prefix 的 WoW64 下，个别驱动 SDK 不兼容。
4. .NET/VC++ 运行库缺失导致初始化失败后调用了未初始化的对象。

**处置**：

```bash
# 1) 定位崩溃点：开 seh + tid，看异常发生在哪个模块
WINEDEBUG="err+all,+tid,+seh,+module,+loaddll" wine app.exe 2>crash.log
grep -iE 'Unhandled exception|0xc0000005|seh:' crash.log | head -20
#   看 "Exception ... at 0x... (in module X)" 的 X

# 2) 如果崩在某个 DLL 里，先把该 DLL 的 override 恢复默认
WINEPREFIX=$WINEPREFIX wine reg delete 'HKCU\Software\Wine\DllOverrides' /v <DLL名> /f
#   或整体恢复（★ 急救手段，会把你所有自定义 override 一起清掉，之后要重建）
#   winetricks alldlls=default 会清空 HKCU\Software\Wine\DllOverrides 下的全部自定义项
WINEPREFIX=$WINEPREFIX winetricks -q alldlls=default
WINEPREFIX=$WINEPREFIX wineboot -u        # 清完后重建运行环境
#   验证已清空：WINEPREFIX=$WINEPREFIX wine reg query 'HKCU\Software\Wine\DllOverrides'

# 3) 检查是否缺运行库（缺库常以访问违例形式表现，而不是"缺 DLL"）
WINEDEBUG="err+module,err+loaddll" wine app.exe 2>&1 | grep -i 'not found'
WINEPREFIX=$WINEPREFIX winetricks -q vcrun2022 dotnet48

# 4) 32 位程序试试纯 win32 prefix（★ WoW64 是常见的访问违例来源）
export WINEPREFIX="$HOME/wineprefixes/app32"
export WINEARCH=win32
wineboot -u

# 5) 拿 backtrace（见 §4）
winedbg --command "bt all" app.exe
```

### 2.2 `0xc000001d` — STATUS_ILLEGAL_INSTRUCTION（非法指令）

**症状**：程序一启动就崩，日志出现 `wine: Unhandled exception 0xc000001d` 或 `Illegal instruction`。

**根因**：
1. ★ **程序用了宿主 CPU 不支持的指令集**（最常见：需要 AVX/AVX2/AVX-512 的软件跑在老 CPU 或被 hypervisor 屏蔽了 AVX 的虚拟机里）。
2. 64 位程序被当成 32 位加载（或反之）。
3. DLL 架构不匹配（把 64 位 DLL 塞进了 32 位目录）。
4. CPU 微码/firmware bug（罕见）。

**处置**：

```bash
# 1) ★ 先查宿主 CPU 支持什么指令集
grep -m1 -o -E 'avx512[a-z]*|avx2|avx|sse4_2|sse4_1|fma|bmi2' /proc/cpuinfo | sort -u
lscpu | grep -i flags

# 2) 如果在虚拟机里，确认 hypervisor 是否屏蔽了 AVX
#   （VMware/ESXi 的 CPU 特性掩码、qemu -cpu 参数）
sudo dmidecode -s processor-version 2>/dev/null
#   qemu 场景：检查启动参数里的 -cpu host / -cpu max

# 3) 确认程序与 DLL 架构一致
file app.exe
file "$WINEPREFIX/drive_c/windows/system32/<可疑>.dll" 2>/dev/null
#   64 位 exe 必须配 x86-64 DLL

# 4) 确认 prefix 架构
grep '#arch' "$WINEPREFIX/system.reg"
#   PE32（32 位）程序在 win32 prefix 下更稳：win64 prefix 跑 32 位程序要走 WoW64，
#   WoW64 是常见的访问违例来源。prefix 架构由创建时的 WINEARCH=win32|win64 决定，
#   ★ 创建后不可改，只能重建 prefix。

# 5) 抓崩溃时的具体指令地址，用 /proc/pid/maps 映射（见 §4）
```

★ **判据**：如果 `/proc/cpuinfo` 里没有程序要求的指令集（比如软件要求 AVX2 而 CPU 只有 SSE4.2），**这是硬件限制，Wine 层面无解**。只能换机器或在 hypervisor 里放开该特性。

### 2.3 `0xc0000135` — STATUS_DLL_NOT_FOUND（缺 DLL）

**症状**：弹窗「由于找不到 XXX.dll，无法继续执行代码」；或日志 `err:module:import_dll Library XXX.dll (which is needed by L"Y") not found`。

**根因**：
1. 依赖的运行库没装（VC++/MFC/VB6/.NET）。
2. 依赖 DLL 不在搜索路径上（放在程序目录而非 system32，或反之）。
3. DLL override 把它禁掉了（`foo=` 空值禁用）。
4. DLL 存在但位数不对（32 位 exe 加载 64 位 DLL）。

**处置**：

```bash
# 1) ★ 读出确切缺哪个 DLL、谁需要它
WINEDEBUG="err+module,err+loaddll" wine app.exe 2>&1 | grep -i 'import_dll\|not found'
#   err:module:import_dll Library MSVCP140.dll (which is needed by L"app.exe") not found

# 2) 按缺的名字对应到 winetricks verb（★ 报什么装什么，别全装）
#   MSVCP140/MSVCR140/vcruntime140 → vcrun2022 (或 vcrun2019/2017/2015)
#   mfc42 / mfc42u                  → mfc42
#   msvbvm60                        → vb6run
#   msxml3/4/6                      → msxml6 (或 msxml3/msxml4)
#   gdiplus                         → gdiplus
#   riched20/riched32               → riched20
#   提示缺 .NET 相关（mscoree/CoreDll）→ dotnet48 / dotnet40 / dotnet472
WINEPREFIX=$WINEPREFIX winetricks -q vcrun2022

# 3) 检查是否被 override 禁掉了（★ 常见：之前为了绕过崩溃设了空值）
WINEPREFIX=$WINEPREFIX wine reg query 'HKCU\Software\Wine\DllOverrides' | grep -i <DLL名>
env | grep WINEDLLOVERRIDES

# 4) 手动放 DLL：放到程序同目录（最省事，优先级最高）
cp /path/to/XXX.dll "$(dirname "$WINEPREFIX/drive_c/Program Files/App")/"
#   或放进 system32（32 位程序在 win64 prefix 里要放 syswow64）
cp /path/to/XXX.dll "$WINEPREFIX/drive_c/windows/syswow64/"   # 32 位
cp /path/to/XXX.dll "$WINEPREFIX/drive_c/windows/system32/"  # 64 位

# 5) 验证位数
file "$WINEPREFIX/drive_c/windows/syswow64/XXX.dll"
#   期望：PE32 executable (DLL) (console) Intel 80386, for MS Windows
```

★ **注意**：`0xc0000135` 是**依赖解析阶段**就失败（见 §7），程序一行代码都没跑。所以它的定位最容易——日志里的 `not found` 直接点名。

---

## 3. 死锁诊断

**症状**：程序启动后界面出现（或停在启动画面），CPU 占用可能是 0% 也可能是 100%，键盘鼠标无响应，`wineserver` 进程一直不退。

**根因**：两个线程互相持有对方需要的锁（临界区、互斥量、内核对象）；或一个线程持锁时被挂起（异常处理/调试器断点）。

### 3.1 必须加的三个通道

★ **`err+all` + `+tid` + `+seh` + `+process` 缺一不可。**

- `+tid`：把每行日志标上线程 ID，否则无法判断谁在等谁。
- `+seh`：异常分发是死锁的常见诱因（线程在持锁时进入异常处理）。
- `+process`：线程创建/退出的时间线，缺了它你不知道"卡住之前发生了什么"。
- `err+all`：Wine 自己在临界区超时会打 `err:ntdll:RtlpWaitForCriticalSection`（见下）。

```bash
export WINEPREFIX="$HOME/wineprefixes/app"
export WINEDEBUG="err+all,+tid,+seh,+process"
timeout 300 wine app.exe 2>deadlock.log; echo "exit=$?"
```

### 3.2 ★ 识别特征串

**关键日志特征：**

```
err:ntdll:RtlpWaitForCriticalSection waiting for 0000000000123450 timed out, retrying (60 sec)
err:ntdll:RtlpWaitForCriticalSection waiting for 0000000000123450 timed out, retrying (60 sec)
```

或带 blocked by 的形式：

```
err:ntdll:RtlpWaitForCriticalSection waiting for 0x... blocked by 0x..., retrying (60 sec)
```

**判读：**

```bash
# 找出所有临界区超时
grep -n 'RtlpWaitForCriticalSection' deadlock.log

# 统计被等待的临界区地址（哪个锁是热点）
grep -o 'waiting for [0-9a-f]*' deadlock.log | sort | uniq -c | sort -rn

# ★ 找出是谁持有（blocked by 后面的地址 = 持锁线程的 TEB/锁标识）
grep -o 'blocked by [0-9a-f]*' deadlock.log | sort | uniq -c | sort -rn

# 按线程分组看时间线：哪个 tid 一直在等
grep 'RtlpWaitForCriticalSection' deadlock.log \
  | awk '{print $1, $0}' | sed 's/:\(.*\)//' \
  | sort | uniq -c | sort -rn | head
```

**结论模板**：
- 只有一个 `waiting for X`，`blocked by Y` 反复出现 → **单点死锁**：持有 Y 的线程再也没释放。
- 出现两个不同的 `waiting for A ... blocked by B` 和 `waiting for B ... blocked by A` → **经典 AB-BA 锁反转**。
- 只有 `waiting for X` 没有 `blocked by` → 持锁线程已经消失（线程被强杀）或锁对象本身损坏。

### 3.3 处置

```bash
# 1) 拿线程栈（见 §4）
winedbg --command "bt all" --pid <pid>

# 2) 确认是否自旋而非死锁（★ 必做，见 §5）
#    主线程 R (running) + voluntary_ctxt_switches 极高 → 是自旋，不是死锁

# 3) 常见元凶：D-Bus 锁反转（见 §11）
# 4) 常见元凶：显卡驱动在持锁时同步等 GPU（试着切渲染器）
export WINE_D3D_CONFIG="renderer=opengl"   # 或 no3d（无 gdi 档）
# 5) 常见元凶：wine-Staging 补丁引入的 bug
#    Wine-Staging 不是 fork，而是打在**上游 Wine 源码上的 patchset**，
#    版本号与上游一致（如 Staging 10.x 对应上游 10.x），所以可以直接同版本对比：
#    用同一份 prefix 克隆两份，一份跑 Staging、一份跑同版本上游（vanilla）构建，
#    同样命令行各跑一次，对比退出码与 stderr 差异。
#    差异只出现在 Staging 上 → 基本可判定是补丁引入的。

# 6) 结束卡死的 prefix（★ wineserver -k 会杀掉该 prefix 所有进程）
WINEPREFIX=$WINEPREFIX wineserver -k
```

---

## 4. 崩溃分析（winedbg + /proc/pid/maps）

**症状**：程序崩溃，需要知道崩在哪一行代码 / 哪个模块的哪个偏移。

### 4.1 winedbg attach 与 bt

```bash
# 方式 A：直接用调试器启动（★ 最简单）
WINEPREFIX=$WINEPREFIX winedbg app.exe
#   进入 winedbg 交互界面后：
#     bt all      打印所有线程的 backtrace
#     bt          当前线程 backtrace
#     info proc   进程/线程列表
#     cont        继续运行
#     q           退出

# 方式 B：attach 到已运行/已卡住的进程
#   先找 PID
pgrep -f '[a]pp\.exe' || true
WINEPREFIX=$WINEPREFIX winedbg --command "bt all" --pid <PID>

# 方式 C：崩溃后自动进调试器（gdb 风格）
WINEPREFIX=$WINEPREFIX winedbg --gdb app.exe

# 一次性拿 backtrace（非交互，★ 推荐进脚本）
WINEPREFIX=$WINEPREFIX winedbg --command "bt all; q" app.exe 2>&1 | tee bt.log
grep -A30 'Backtrace' bt.log
```

★ 注意：Wine 需要能 ptrace 自己。容器/受限环境里如果 `ptrace` 被禁（`kernel.yama.ptrace_scope`），attach 会失败，见 §5 的替代方案。

```bash
# 临时放开 ptrace（★ 需要权限，且会降低系统安全性，用完必须恢复）
old_scope=$(cat /proc/sys/kernel/yama/ptrace_scope)
trap 'sudo sysctl -w kernel.yama.ptrace_scope="$old_scope"' EXIT
sudo sysctl -w kernel.yama.ptrace_scope=0
#   不要把 0 写进 /etc/sysctl.d/；trap 会在当前 shell 退出时恢复。
```

### 4.2 把地址映射到模块偏移（`/proc/<pid>/maps`）

backtrace 里的裸地址（如 `0x00007f1234567890`）要映射成「模块 + 偏移」才有意义。

```bash
PID=$(pgrep -f '[a]pp\.exe' | head -1)
echo "PID=$PID"

# 1) 导出进程内存映射
cat "/proc/$PID/maps" > maps.txt
head -20 maps.txt
#   7f1234000000-7f1234100000 r-xp 00000000 08:01 123456  /path/to/libfoo.so

# 2) 写一个把 backtrace 地址翻译成「模块+偏移」的函数
addr2mod() {
  local pid="$1" addr="$2"
  # 把 0x7f1234567890 转成十进制区间比较
  python3 - "$pid" "$addr" <<'PY'
import sys
pid, addr = sys.argv[1], int(sys.argv[2], 16)
best = None
for line in open(f"/proc/{pid}/maps"):
    parts = line.split()
    if len(parts) < 6:
        continue
    lo, hi = (int(x, 16) for x in parts[0].split("-"))
    if lo <= addr < hi:
        off = int(parts[2], 16)
        path = parts[5]
        best = (path, addr - lo + off)
        break
print(f"0x{addr:x} -> {best[0]}+0x{best[1]:x}" if best else f"0x{addr:x} -> <未映射>")
PY
}

# 3) 翻译 backtrace 里的每个地址
for a in 0x7f1234567890 0x7f1234560000 0x55aabbccdd; do addr2mod "$PID" "$a"; done

# 4) 有了「模块+偏移」就能反查符号（★ 需要带符号的二进制或 debuginfo）
nm -DC /path/to/libfoo.so 2>/dev/null | grep -i <函数名>
#   或用 addr2line（需 debug 信息）
addr2line -f -C -e /path/to/libfoo.so 0x1a2b3c
#   Wine 自带模块（builtin DLL）没有符号时，用 Wine 的 debug 包
#   Debian/Ubuntu: sudo apt install wine64-dbg
#   Arch: sudo pacman -S wine-staging-debug   （或对应 -debug 包）
```

★ **判读要点**：`模块+偏移` 的价值在于**跨机器可复现**——同一个偏移在别人机器上也是同一个函数。所以报 bug 时要给「模块名 + 偏移」，不要给裸地址（ASLR 每次都不同）。

```bash
# 5) 把 backtrace + 映射一起打包，方便报 bug
{
  echo "=== wine --version ==="; wine --version
  echo "=== bt ==="; cat bt.log
  echo "=== maps (exec segments) ==="
  grep -E 'r-xp' maps.txt | awk '{print $1, $3, $6}' | sort -u
} > crash-report.txt
```

---

## 5. 无 ptrace 的线程快照法（★ 本项目实测有效的土办法）

**症状**：程序卡死，但环境里 `ptrace` 被禁（容器、Yama 安全策略、CI 沙箱），`winedbg --pid` / `gdb -p` 全部 attach 失败。

**根因**：`winedbg` 依赖 ptrace 才能读线程栈并暂停进程。

**处置**：直接读 `/proc` 里内核暴露的线程状态，不需要任何调试权限。

### 5.1 快照脚本

```bash
#!/usr/bin/env bash
# thread-snapshot.sh —— 无 ptrace 的线程快照
# 用法: bash thread-snapshot.sh <pid> [间隔秒] [次数]
set -uo pipefail

PID="${1:?usage: $0 <pid> [interval] [count]}"
INTERVAL="${2:-2}"
COUNT="${3:-3}"

snapshot() {
  local ts; ts=$(date +%H:%M:%S)
  echo "=============== $ts  PID=$PID ==============="
  # 进程整体
  if [ -r "/proc/$PID/status" ]; then
    grep -E '^(Name|State|Threads|VmRSS)' "/proc/$PID/status"
  else
    echo "进程已不存在"; return 1
  fi

  for t in /proc/"$PID"/task/*; do
    [ -d "$t" ] || continue
    tid="${t##*/}"
    comm=$(cat "$t/comm" 2>/dev/null || echo '?')
    state=$(awk '/^State:/{print $2, $3}' "$t/status" 2>/dev/null || echo '?')
    wchan=$(cat "$t/wchan" 2>/dev/null || echo '?')
    # 当前 syscall 号（%s = 名字需要 /proc/kallsyms 权限；%d 是号）
    syscall=$(awk '{print $1}' "$t/syscall" 2>/dev/null || echo '?')
    vol=$(awk '/^voluntary_ctxt_switches:/{print $2}' "$t/status" 2>/dev/null || echo 0)
    invol=$(awk '/^nonvoluntary_ctxt_switches:/{print $2}' "$t/status" 2>/dev/null || echo 0)
    printf 'TID=%-8s %-16s state=%-12s wchan=%-22s syscall=%-6s vol=%-10s invol=%s\n' \
      "$tid" "$comm" "$state" "$wchan" "$syscall" "$vol" "$invol"
  done
}

for i in $(seq 1 "$COUNT"); do
  snapshot || exit 0
  [ "$i" -lt "$COUNT" ] && sleep "$INTERVAL"
done
```

### 5.2 一行版（快速看）

```bash
PID=$(pgrep -f '[a]pp\.exe' | head -1)
for t in /proc/$PID/task/*; do
  printf '%-8s %-16s %-10s wchan=%-20s syscall=%s\n' \
    "${t##*/}" \
    "$(cat $t/comm 2>/dev/null)" \
    "$(awk '/^State:/{print $2,$3}' $t/status 2>/dev/null)" \
    "$(cat $t/wchan 2>/dev/null)" \
    "$(awk '{print $1}' $t/syscall 2>/dev/null)"
done
```

### 5.3 ★ 判读规则

| 观察 | 结论 | 处置方向 |
|---|---|---|
| 主线程 `R (running)` **且** `voluntary_ctxt_switches` 极高 | ★ **自旋（忙等），不是死锁。** 线程没让出 CPU，锁逻辑写错或条件变量唤醒丢失 | 抓 `+relay` 找高频调用（§1.4）；检查是否 Wine 某个 API 死循环；试同版本上游 Wine |
| `wchan` 显示 `futex`（或 `futex_wait_queue_me` / `do_futex`）**且** 状态 `S` | ★ **锁等待。** 线程在等一个 futex，有人在持锁 | 用 §3 的 `err+all,+tid,+seh,+process` 找 `RtlpWaitForCriticalSection` + `blocked by` |
| `wchan` 显示 `ep_poll` / `poll_schedule_timeout` / `select` **且** 状态 `S` | 在等 IO/事件（有可能是正常等待，也可能是在等一个永不到来的事件） | 看是否所有线程都在等 → 大概率某个事件源（wineserver/DBus）没响应 |
| 多个线程状态 `D`（uninterruptible sleep） | 内核态阻塞（磁盘/NFS/GPU 驱动挂住） | 查 `dmesg`；查是否网络挂载；查 GPU 驱动 |
| 主线程 `S` 且 `wchan` 为 `futex`，但**没有其他线程持锁**（所有线程都 S） | 锁被已退出/被杀的线程持有（孤儿锁） | 重启 prefix：`wineserver -k` 后重跑；检查是否有线程被异常终止 |
| `Threads` 数量随时间持续增长 | 线程泄漏（常见于 COM/.NET 反复初始化） | 抓 `+process` 看线程创建来源；见 §6 OOM 诊断 |
| 所有线程 `S`，`wchan` 混杂，且**多次快照完全不变**（包括 vol 计数不变） | ★ 真正的**死锁**（相互等待，无人推进） | §3 + §4 + §11 |

★ **关键区分点：`voluntary_ctxt_switches` 是否随时间增长。**
- 连续两次快照，`vol` 计数**几乎不变** + 状态 `S` + wchan futex → **死锁**（线程在睡觉，没人叫醒）。
- `vol` 计数**每次快照都涨很多** + 状态 `R` → **自旋/忙等**（线程在空转）。
- `involuntary_ctxt_switches` 极高 → 线程被调度器抢占（CPU 争抢或超线程不足），通常说明 CPU 给少了或被 cgroup 限流。

```bash
# 便捷判断：隔 2 秒拍两次，看 vol 是否增长
PID=$(pgrep -f '[a]pp\.exe' | head -1)
for i in 1 2; do
  awk '/^voluntary_ctxt_switches:/{print "vol=" $2}' /proc/$PID/task/$PID/status
  sleep 2
done
```

### 5.4 配合 relog 定位自旋函数

```bash
# 确认是自旋后，抓 60 秒 relay 找元凶（★ 见 §1.4）
timeout 60 env WINEDEBUG="relay,tid" wine app.exe > relay.log 2>&1
awk '/trace:relay:/ { line=$0; sub(/^[^:]*:trace:relay:/,"",line);
        n=index(line," "); k=(n>0)?substr(line,1,n-1):line; c[k]++ }
     END { for (x in c) printf "%10d %s\n", c[x], x }' relay.log | sort -rn | head -30
```

---

## 6. OOM 诊断

**症状**：程序运行中内存持续增长直到被 OOM killer 杀掉（`dmesg` 里 `Out of memory: Killed process`），或者系统开始疯狂 swap。

**根因**：★ **RSS 线性暴涨通常说明某个子系统在反复初始化**——每次初始化都重新加载/重新分配而不释放。典型来源：
- 某个 DLL 被反复 LoadLibrary（循环里每次都加载一遍）。
- .NET AppDomain / COM 对象反复创建（`dotnet48` 相关）。
- 图形子系统反复重建设备（wined3d 每次窗口 resize 都重建）。
- 安装器循环重试（MSI 自定义操作失败→重试→再加载）。
- ★ **UCRT API-set 转发器缺失**：`api-ms-win-crt-*` 缺失 → `vcruntime140.dll` / `msvcp140.dll` 加载失败 → 依赖它们的业务 DLL **级联失败** → 程序**反复重试加载** → 堆以**数百 MiB/秒线性增长**直至被 OOM killer 杀死。这是现代专业软件（AutoCAD / Origin / CATIA / Adobe）**最常见**的 OOM 根因。
  - **判据**：`WINEDEBUG=+loaddll` 下**同一 DLL 被加载超过 1 次**（见 §6.2），且 `err:module:import_dll` 错误数巨大（见 §7.2 步骤 3）。
  - **根因机制**：Wine 自带的 `ntdll.dll` **不含** `api-ms-win-crt-*` / `api-ms-win-core-*` 的 API set 映射（验证：`strings "$(dirname "$(readlink -f "$(command -v wine)")")/../lib/wine/x86_64-windows/ntdll.dll" | grep -c api-ms-win-crt`，期望 **0**）；部分定制 Wine（如 Neutron）还会把 `ucrtbase.dll` 换成精简版，进一步减少可用转发器。而微软真品 **`msvcp140.dll` 需要 `VCRUNTIME140.dll` + 12 个 `api-ms-win-crt-*`**，`vcruntime140.dll` 本身**需要 5 个 `api-ms-win-crt-*`**——缺一个就整条链断掉。
  - **修复**：从微软官方 `vc_redist.x86.exe` / `vc_redist.x64.exe` 的 **`a10` cab** 提取转发器 DLL，拷进 prefix 并在注册表设 `native,builtin`：
    ```bash
    # 提取 + 改名（★ cab 内用下划线名，必须改回连字符名）
    7z x vc_redist.x64.exe -o x64_raw && 7z x x64_raw/a10 -o x64_dll
    7z x vc_redist.x86.exe -o x86_raw && 7z x x86_raw/a10 -o x86_dll
    cd x64_dll && for f in api_ms_win_*.dll; do mv -v "$f" "$(echo "$f" | tr '_' '-')"; done
    # 拷贝：x64 进 system32，x86 进 syswow64
    cp /tmp/vcfix/x64_dll/*.dll "$WINEPREFIX/drive_c/windows/system32/"
    cp /tmp/vcfix/x86_dll/*.dll "$WINEPREFIX/drive_c/windows/syswow64/"
    # 注册表设 native,builtin（★ 环境变量里写 native,builtin 无效）
    for dll in vcruntime140 msvcp140 ucrtbase mfc140u; do
      WINEPREFIX=$WINEPREFIX wine reg add 'HKCU\Software\Wine\DllOverrides' \
        /v "$dll" /t REG_SZ /d 'native,builtin' /f
    done
    ```
    自动化脚本见本 skill 的 `scripts/install-ucrt-fwd.sh`（可重复、可校验，推荐优先用）。
  - **处置**：`scripts/install-ucrt-fwd.sh` + `scripts/fix-dll-case.sh`。

### 6.1 确认 RSS 是线性暴涨（而不是一次性大分配）

```bash
PID=$(pgrep -f '[a]pp\.exe' | head -1)
# 每 2 秒采样一次 RSS，输出成序列
for i in $(seq 1 30); do
  awk '/^VmRSS:/{printf "%s %d MB\n", strftime("%H:%M:%S"), $2/1024}' /proc/$PID/status 2>/dev/null
  sleep 2
done | tee rss.log

# ★ 判读：看增量是否稳定为正（线性）
awk 'NR>1 { d=$2-prev; printf "%s  %d MB  delta=%+d\n", $1, $2, d; prev=$2 } NR==1{prev=$2}' rss.log
#   delta 每次都是正的且数值接近 → 线性泄漏 → 某个子系统反复初始化
#   delta 有正有负、整体缓慢增长 → 正常缓存增长，不一定是 bug
#   某一次 delta 突然 +2000MB → 一次性大分配（可能是正常加载大模型/大文件）

# 同时看是否 OOM killer 已经动手
dmesg -T | grep -iE 'out of memory|oom-kill|killed process' | tail -10
```

### 6.2 ★ 用 `WINEDEBUG=+loaddll` 统计同一 DLL 被加载次数

**核心判据：同一个 DLL 在同一个进程里被加载超过 1 次 = 异常。** 正常情况下 DLL 加载一次就进 loader 缓存；被反复加载说明有循环 LoadLibrary（很可能是初始化失败→重试）。

```bash
export WINEPREFIX="$HOME/wineprefixes/app"
timeout 120 env WINEDEBUG="+loaddll,+tid" wine app.exe 2>loaddll.log

# ★ 按「进程 + DLL 名」分组统计加载次数
grep -oE '^[0-9a-f]+:trace:loaddll:Loaded L"[^"]+" at 0x[0-9a-f]+: (native|builtin)' loaddll.log \
  | sed -E 's/^([0-9a-f]+):trace:loaddll:Loaded L"([^"]+)".*: (native|builtin)$/\1 \2 \3/' \
  | sort | uniq -c | sort -rn | head -40

# 更简洁：只看出现次数 > 1 的（★ 这些就是嫌疑犯）
grep -oE 'trace:loaddll:Loaded L"[^"]+"' loaddll.log \
  | sed -E 's/.*L"([^"]+)".*/\1/' | tr 'A-Z' 'a-z' \
  | sort | uniq -c | sort -rn | awk '$1 > 1' | head -40

# 区分 native / builtin（如果同一个 DLL 既 native 又 builtin 被加载 → override 混乱）
grep -oE 'Loaded L"[^"]+".*: (native|builtin)' loaddll.log \
  | sed -E 's/Loaded L"([^"]+)".*: (native|builtin)/\1 \2/' \
  | tr 'A-Z' 'a-z' | sort | uniq -c | sort -rn | head -20
```

**判读示例：**

```
   57 msvcp140.dll        ← 加载了 57 次 → 严重异常，某处循环初始化
   12 gdiplus.dll
    1 kernel32.dll        ← 正常
```

### 6.3 处置

```bash
# 1) 嫌疑 DLL 的 override 恢复默认（★ 先排除 native DLL 反复加载）
WINEPREFIX=$WINEPREFIX wine reg delete 'HKCU\Software\Wine\DllOverrides' /v <DLL名> /f
WINEPREFIX=$WINEPREFIX wineboot -u

# 2) 整体急救
WINEPREFIX=$WINEPREFIX winetricks alldlls=default

# 3) 如果是 .NET / COM 反复初始化：抓 fixme 看哪个 API 一直返回失败
WINEDEBUG="err+all,fixme+mscoree,fixme+ole,fixme+combase" wine app.exe 2>&1 | tail -50

# 4) 如果是图形子系统反复重建设备（常见于窗口反复重建）
WINEDEBUG="err+all,fixme+wined3d,fixme+d3d" wine app.exe 2>&1 | grep -iE 'device|reset|create' | head -30
export WINE_D3D_CONFIG="renderer=no3d"   # 应急：禁用 3D 看是否停止暴涨（gdi 不是有效 renderer）

# 5) 限制内存上限，防止把整机拖死（★ 兜底，不是修复）
#   用 systemd-run 的 MemoryMax
systemd-run --user --scope -p MemoryMax=4G -p MemorySwapMax=1G \
  env WINEPREFIX=$WINEPREFIX wine app.exe
```

---

## 7. DLL 加载日志判读

### 7.1 两种关键日志行

**成功**（`+loaddll`）：

```
0x1234:trace:loaddll:Loaded L"C:\\windows\\system32\\gdiplus.dll" at 0x7f1234000000: native
0x1234:trace:loaddll:Loaded L"C:\\windows\\system32\\kernel32.dll" at 0x7f1200000000: builtin
```

★ **`native` vs `builtin` 就在这一行的结尾**，这是验证 DLL override 是否真的生效的唯一可靠方式。

**验证 override 的两个前置动作：**

```bash
# 1) ★ 环境变量 WINEDLLOVERRIDES 会压制注册表里的设置 —— 有值就先 unset 再验证
env | grep WINEDLLOVERRIDES          # 有输出 → 环境变量在压注册表
unset WINEDLLOVERRIDES

# 2) 查注册表里实际写的是什么
WINEPREFIX=$WINEPREFIX wine reg query 'HKCU\Software\Wine\DllOverrides'
```

★ 预期一致：注册表里写 `native,builtin` / `native` → 日志行尾必须是 `native`；写 `builtin` → 行尾是 `builtin`。行尾与注册表不符，说明被外层脚本的环境变量覆盖了。

**失败**（`err+module` / `err+loaddll`）：

```
err:module:import_dll Library MSVCP140.dll (which is needed by L"app.exe") not found, error 0x00000002
```

★ **`import_dll ... not found` 表示在「依赖解析阶段」就失败了**：加载器在解析 PE 导入表时发现缺 DLL，程序**一行代码都没执行**。所以这种情况下的排错方向只有两个：把 DLL 装上，或者把 override 修好——不要去查程序逻辑。

对比另一种失败（延迟加载 / 运行时 LoadLibrary 失败）：

```
err:module:LdrInitializeThunk DLL init failed for L"C:\\...\\foo.dll", status 0xc0000005
err:module:load_library ... failed
```

这个是 DLL **已经被找到了但初始化失败**（DllMain 里崩了），处置方向是 override 或换 DLL 版本。

### 7.2 ★ 必须按 PID 分组统计

**根因**：wineserver 是多进程的（`wineserver` + `services.exe` + `explorer.exe` + 你的程序 + 子进程），它们**同时往同一个 stderr / 同一个日志文件写**。不分组的话，不同进程的日志会交错，你会把 A 进程的成功加载和 B 进程的失败混在一起看。

```bash
export WINEPREFIX="$HOME/wineprefixes/app"
WINEDEBUG="+loaddll,+tid,+module,err+all" wine app.exe 2>all.log

# 步骤 1：确认日志里到底有几个进程（+tid 的前缀是 0x... 的十六进制线程/进程标识）
#   ★ 没有 +tid 就没有这个前缀，也就无法分组 —— 这是必须开 +tid 的原因
grep -oE '^[0-9a-f]+:' all.log | sort -u | head -20

# 步骤 2：按 PID 分组，统计每个进程加载了哪些 DLL
grep 'trace:loaddll:Loaded' all.log \
  | sed -E 's/^([0-9a-f]+):trace:loaddll:Loaded L"([^"]+)".*: (native|builtin)$/\1|\2|\3/' \
  | sort | awk -F'|' '{ c[$1]++; d[$1]=d[$1]" "$2"("$3")" }
               END { for (p in c) printf "PID %s  加载 %d 个 DLL\n%s\n\n", p, c[p], d[p] }'

# 步骤 3：★ 按 PID 分组找失败（谁失败了？失败的进程才有意义）
grep 'err:module:import_dll' all.log \
  | sed -E 's/^([0-9a-f]+)?:?.*Library ([^ ]+) \(which is needed by L"([^"]+)"\).*/\1  缺 \2  <- 被 \3 需要/' \
  | sort | uniq -c | sort -rn

# 步骤 4：把主程序进程（加载 DLL 最多的那个）的日志单独抽出来看
MAIN=$(grep 'trace:loaddll:Loaded' all.log | sed -E 's/^([0-9a-f]+):.*/\1/' \
       | sort | uniq -c | sort -rn | head -1 | awk '{print $2}')
echo "主进程 PID 前缀: $MAIN"
grep "^$MAIN:" all.log > main-only.log
wc -l main-only.log
grep -E 'err:|not found' main-only.log | head -30
```

### 7.3 判读清单

```bash
# A) 有 native 有 builtin 混着加载同一个 DLL → override 混乱
grep -oE 'Loaded L"[^"]+".*: (native|builtin)' all.log \
  | sed -E 's/Loaded L"([^"]+)".*: (native|builtin)/\1 \2/' | tr 'A-Z' 'a-z' \
  | sort | uniq -c | awk '{print $2, $3, $1}' | sort | awk 'seen[$1]++' 

# B) 从 Wine 自带目录以外加载（可疑路径）
grep 'trace:loaddll:Loaded' all.log | grep -viE 'system32|syswow64|windows' | head -20

# C) 加载顺序异常：先加载了业务 DLL 才发现缺基础 DLL
grep -n 'import_dll\|trace:loaddll:Loaded' all.log | tail -40
```

**A) 的成因与修法**（★ 同一 DLL 在两处设不同策略是最常见原因）：

- **注册表**（`HKCU\Software\Wine\DllOverrides`）约定**全单词**：`native,builtin` / `native` / `builtin`。
- **环境变量**（`WINEDLLOVERRIDES`）约定单字符 `n`/`b`/`n,b`（全单词亦合法，Wine 只取首字母）；不同 DLL 之间用**分号**分隔，`=` 后逗号是「同一 DLL 的加载顺序」，`=` 前逗号可并列多个 DLL。
- 典型写错：把 `comdlg32=n,shell32=b` 当两个 DLL 写（`=` 后逗号会被当成第二加载顺序，语义错乱）、shell 里分号没加引号被 bash 当命令分隔符、同一 DLL 两处策略不一致导致注册表看似无效。

```bash
# 修法：清掉混乱项后按注册表语法重设
WINEPREFIX=$WINEPREFIX wine reg delete 'HKCU\Software\Wine\DllOverrides' /v <DLL名> /f
WINEPREFIX=$WINEPREFIX wine reg add 'HKCU\Software\Wine\DllOverrides' \
  /v <DLL名> /t REG_SZ /d 'native,builtin' /f
unset WINEDLLOVERRIDES      # ★ 确保不再被环境变量压制
```

★ **最常见的误判**：看到日志里有一堆 `not found` 就以为程序缺很多库。**实际上只有主程序进程（步骤 4 的 `$MAIN`）的 `not found` 才是致命的**；`services.exe` / `explorer.exe` 这些 Wine 自带进程报缺 DLL 是常态，不影响你的程序。

---

## 8. 启动脚本静默退出

**症状**：启动脚本 `bash run.sh` 什么都没输出就退出了，退出码非 0；加上 `bash -x` 能看到最后一行停在某个 `pgrep` / `grep` / `diff` 上。

### 8.1 ★ 根因：`set -euo pipefail` + 命令返回非零

```bash
#!/usr/bin/env bash
set -euo pipefail          # ← 凶手在这里

# ✗ 致命：没有匹配时 pgrep 返回 1，脚本立刻退出
PID=$(pgrep -f '[a]pp\.exe')

# ✗ 同样致命：grep 无匹配返回 1
grep 'error' app.log > /dev/null

# ✗ 致命：pipefail 下，管道里任一环节非零 → 整个管道非零
pgrep -f app.exe | head -1
```

`set -e` 的语义是「任何命令返回非零就立刻退出」，而 `pgrep`/`grep`/`diff`/`cmp` 的**正常业务结果**就是返回 1（"没找到"）。**这不是错误，但对 `set -e` 来说就是死刑。**

### 8.2 处置：给可能返回非零的命令加保护

```bash
#!/usr/bin/env bash
set -euo pipefail
export WINEPREFIX="$HOME/wineprefixes/app"

# ✓ 方案 1：|| true（最简单）
PID=$(pgrep -f '[a]pp\.exe' || true)
grep -q 'ready' app.log || true
diff a.txt b.txt || true

# ✓ 方案 2：if 形式（更清晰，语义明确）
if PID=$(pgrep -f '[a]pp\.exe'); then
  echo "已在运行: $PID"
else
  echo "未运行，启动之"
  wine app.exe
fi

# ✓ 方案 3：grep 用 -q 配合 if 判断"有没有"
if grep -q 'fatal' app.log; then
  echo "日志里有 fatal"
fi

# ✓ 方案 4：需要拿退出码但不退出脚本
set +e
pgrep -f '[a]pp\.exe' > /dev/null
rc=$?
set -e
echo "pgrep 退出码=$rc"

# ✓ 方案 5：|| 后面接有意义的兜底
PID=$(pgrep -f '[a]pp\.exe' || echo "")
if [ -z "$PID" ]; then echo "没有进程"; fi
```

★ **pipefail 的额外坑**：`| head -1` 会让上游收到 SIGPIPE（返回 141），pipefail 下整条管道就算失败。

```bash
# ✗ 可能意外退出
pgrep -f app.exe | head -1

# ✓ 保护
pgrep -f app.exe | head -1 || true
# ✓ 或者干脆不用管道
PID=$(pgrep -f app.exe | head -1 || true)
```

### 8.3 ★ 定位方法：`bash -x` + tail

```bash
# 追踪执行，最后 30 行就是案发现场
bash -x run.sh 2>&1 | tail -30

# 追踪结果里看什么：
#   + pgrep -f app.exe          ← 最后一条被展开的命令
#   （后面什么都没有了）          ← 追踪戛然而止 → 这一行就是凶手

# 同时看退出码
bash -x run.sh > trace.log 2>&1; echo "exit=$?"

# 找出脚本里所有"可能返回非零且没保护"的命令（★ 静态自查）
grep -nE '\b(pgrep|pkill|grep|diff|cmp|test|\[ )' run.sh
grep -nE '\|\s*(head|tail|grep|sort)' run.sh
```

★ **判读口诀：追踪会戛然而止，最后一行就是凶手。** `bash -x` 打印的 `+ command` 是「即将执行」，所以最后一行是**已经开始但导致退出**的那条命令。往上翻一行看有没有 `|| true` 或 `if` 包裹。

### 8.4 稳妥的启动脚本骨架

```bash
#!/usr/bin/env bash
# ★ 用 set -uo pipefail，不要加 -e（见 §8.1）
#   原因：set -e 下 pgrep / grep 等命令"无匹配"返回 1 会让脚本静默退出，
#   表现为"应用打不开且无任何日志"，极难定位。
set -uo pipefail

export WINEPREFIX="$HOME/wineprefixes/app"
export WINEARCH=win64
export WINEDLLOVERRIDES="comdlg32,shell32=n,b"
export LANG=zh_CN.UTF-8
export LC_ALL=zh_CN.UTF-8

# ★ 所有"探测类"命令都要保护
RUNNING=$(pgrep -f '[a]pp\.exe' || true)
if [ -n "${RUNNING:-}" ]; then
  echo "已在运行: $RUNNING"
  exit 0
fi

# ★ 不要在这里调 wineserver -k（会杀掉该 prefix 的所有进程，见 §10）
# WINEPREFIX=$WINEPREFIX wineserver -k     # ← ✗ 不要

# 清残留 socket（见 §9），只删没有 socket 文件的目录
for d in "/tmp/.wine-$(id -u)"/server-*/; do
  [ -d "$d" ] || continue
  if [ ! -S "$d/socket" ]; then
    echo "清理残留 wineserver 目录: $d"
    rm -rf "$d"
  fi
done

exec wine "C:\\Program Files\\Vendor\\App\\app.exe" "$@"
```

---

## 9. 陈旧 wineserver socket

**症状**：程序**完全启动不了**，没有任何窗口、没有任何 Wine 报错输出；`wine app.exe` 立刻返回；有时报 `wineserver: could not create lock` 或 `failed to connect to server`。

**根因**：★ `/tmp/.wine-$(id -u)/server-*/` 里留下一个**有 `lock` 文件但没有 `socket` 文件**的目录 —— 说明启动过 wineserver 但它非正常退出了（被 kill、断电、容器重启）。**新的 wine 进程会去连这个死 socket，直接连不上就退出**，而且因为 wineserver 根本没起来，Wine 连错误日志都来不及打。

### 9.1 诊断

```bash
# 1) 列出所有 wineserver 目录及其内容
ls -la /tmp/.wine-$(id -u)/
#   drwx------ 3 user user 4096 Dec  8 10:00 server-1000-abc123
#   drwx------ 3 user user 4096 Dec  8 09:00 server-1000-def456

# 2) ★ 逐个检查：有 lock 但没有 socket = 残留
for d in /tmp/.wine-$(id -u)/server-*/; do
  [ -d "$d" ] || continue
  echo "--- $d"
  ls -la "$d"
  if [ -f "$d/lock" ] && [ ! -S "$d/socket" ]; then
    echo "  >>> 残留（有 lock 无 socket）"
  elif [ -S "$d/socket" ]; then
    echo "  >>> 有 socket，可能仍有活的 wineserver"
  fi
done

# 3) 确认是否真有活着的 wineserver
pgrep -a wineserver || true
#   注意：pgrep 无匹配返回 1，脚本里要 || true（见 §8）

# 4) 看 socket 是否真的能连上（返回 0 = 活着）
ss -xl 2>/dev/null | grep -i '/tmp/.wine' || echo "没有活动的 wine socket"
```

### 9.2 ★ 处置：只删没有 socket 文件的目录

**为什么要挑着删**：目录里有 `socket` 说明那个 wineserver 还活着，删掉会打断正在运行的程序。目录里只有 `lock`（和可能残留的其它文件）而没有 `socket` → 百分之百是死的残留，安全删除。

```bash
# ★ 正确清理：只删「没有 socket 文件」的目录
for d in /tmp/.wine-$(id -u)/server-*/; do
  [ -d "$d" ] || continue
  if [ ! -S "$d/socket" ]; then
    echo "删除残留: $d"
    rm -rf "$d"
  else
    echo "保留（有活动 socket）: $d"
  fi
done

# 验证
ls -la /tmp/.wine-$(id -u)/ 2>/dev/null || echo "目录已空或不存在"
```

★ **不要** `rm -rf /tmp/.wine-$(id -u)` 一锅端 —— 会把正在运行的 wineserver 状态一起干掉，导致并行运行的其它 prefix 崩溃。

### 9.3 首选正规做法（能停掉就停掉）

```bash
# ★ 正路：对具体 prefix 正常关闭 wineserver，它会自己清理 socket
WINEPREFIX="$HOME/wineprefixes/app" wineserver -k
sleep 1
ls -la /tmp/.wine-$(id -u)/

# 如果 wineserver -k 自己也卡住（socket 是死的，wineserver 也连不上），才用上面的手动清理
```

★ **注意副作用**：`wineserver -k` 会杀掉**该 prefix 下所有进程**（见 §10）。所以在共享 prefix 或有并行任务时不要乱用。

---

## 10. locale 问题

**症状**：程序界面是英文而你希望中文；或者中文显示成方块/乱码；或者启动器里明明 `export LANG=zh_CN.UTF-8` 了却没效果。

### 10.1 ★ 根因：locale 由 wineserver 启动时的环境决定

★ ★ **这是最容易踩的坑：界面语言由 `wineserver` 启动时的环境决定，不是由启动器（launcher）决定。**

`wineserver` 是一个**长驻进程**：第一个 wine 进程启动它，之后所有 wine 进程都通过 socket 连它。**它继承的是「它自己被启动那一刻」的环境变量**，之后你在启动器里 `export LANG=...` 对它完全无效 —— 因为你的程序是通过 socket 跟 wineserver 通信的，locale 协商发生在 wineserver 侧。

```bash
# 验证：看 wineserver 进程实际的环境
WSPID=$(pgrep -x wineserver | head -1 || true)
if [ -n "${WSPID:-}" ]; then
  tr '\0' '\n' < "/proc/$WSPID/environ" | grep -E '^(LANG|LC_|LANGUAGE)=' || echo "wineserver 环境里没有 locale 变量"
fi
```

### 10.2 处置

```bash
# 步骤 1：★ 先把 wineserver 彻底停掉（否则它会继续用旧环境）
WINEPREFIX="$HOME/wineprefixes/app" wineserver -k

# 步骤 2：在启动器里设好 locale，然后首次启动就会用新环境拉起 wineserver
cat > run.sh <<'EOF'
#!/usr/bin/env bash
set -uo pipefail   # 不用 set -e：pgrep 无匹配返回 1 会让脚本静默退出（见 §8）
export WINEPREFIX="$HOME/wineprefixes/app"
export LANG=zh_CN.UTF-8
export LC_ALL=zh_CN.UTF-8
export LANGUAGE=zh_CN:zh
# ★ 这里不要调 wineserver -k（见下）
exec wine "C:\\Program Files\\Vendor\\App\\app.exe" "$@"
EOF

# 步骤 3：确认宿主系统真的有这个 locale（★ 不存在的话 export 了也白搭）
locale -a | grep -i zh_CN
#   没有 zh_CN.UTF-8 → 生成之
sudo locale-gen zh_CN.UTF-8        # Debian/Ubuntu
#   Arch: 编辑 /etc/locale.gen 取消注释后 sudo locale-gen

# 步骤 4：跑一次，验证 wineserver 这次的环境是对的
bash run.sh &
sleep 10
WSPID=$(pgrep -x wineserver | head -1 || true)
tr '\0' '\n' < "/proc/${WSPID:-/dev/null}/environ" 2>/dev/null | grep -E '^LANG=' || true
```

### 10.3 ★ 绝对不要在启动器里调 `wineserver -k`

★ **`wineserver -k` 会杀掉该 prefix 下所有进程。**

后果：
1. 同一 prefix 上并行跑的其它程序会被一起干掉（数据可能丢失）。
2. 你自己的启动器如果先启动子进程再调 `-k`，会把自己刚拉起的进程杀掉。
3. 反复 `-k` 会让 prefix 频繁处于不一致状态，socket 残留概率上升（见 §9）。

**正确做法：**

```bash
# ✗ 启动器里不要这样
#!/usr/bin/env bash
export WINEPREFIX=...
wineserver -k              # ← 会杀掉该 prefix 下所有进程
wine app.exe

# ✓ 只在需要"重置 locale / 换环境"的运维动作里手动做一次，做完再启动程序
WINEPREFIX="$HOME/wineprefixes/app" wineserver -k
#   确认真的停了
pgrep -a wineserver || true
#   然后再跑启动器（启动器内部不调 -k）
bash run.sh
```

### 10.4 相关：字体导致的"看起来像 locale 问题"

★ 中文方块/乱码不一定是 locale，可能是缺 CJK 字体：

```bash
# 装 CJK 字体（中日韩字体；中文界面显示成方块/问号时用）
WINEPREFIX="$HOME/wineprefixes/app" winetricks -q cjkfonts
# 微软核心字体（Arial/Times/宋体替代等；界面字体错位、PDF 导出字形异常时用）
WINEPREFIX="$HOME/wineprefixes/app" winetricks -q corefonts

# 确认 prefix 里的字体
ls "$WINEPREFIX/drive_c/windows/Fonts/" | grep -iE 'sim|msyh|noto.*cjk|wqy' | head
```

区分方法：**如果菜单文字是英文**（不是乱码）→ locale 问题；**如果文字位置正确但字形是方块/问号** → 字体问题。

---

## 11. D-Bus 锁反转死锁

**症状**：prefix 永远停在「正在初始化」（Windows 徽标或 Wine 的初始化界面），`wineboot` 不返回；程序启动后卡在启动画面；`+tid,+seh` 日志里有 `RtlpWaitForCriticalSection ... blocked by`。

### 11.1 ★ 根因：mountmgr.sys 与 udisks2 互相等待

**机制（★ 本项目实测确认）：**

1. **`mountmgr.sys` 主线程**持有 `device_section` 临界区，正在处理一个 IOCTL（挂载/设备查询）。
2. **udisks2 的线程**（Wine 通过 D-Bus 系统总线订阅 udisks2 信号来做设备枚举）收到一个 D-Bus 系统总线信号，需要进入同一个 `device_section`。
3. 反向：`mountmgr` 持锁时同步等待 D-Bus 调用的返回；而 D-Bus 线程在等 `device_section`。
4. → **AB-BA 锁反转，双方永远等下去**，prefix 就卡在初始化。

**为什么在容器/最小化系统里更容易出现**：宿主没有完整的 D-Bus 会话总线，或者 udisks2 服务响应异常/超时，导致这个交叉等待的窗口变大。

### 11.2 诊断

```bash
# 1) 线程快照确认是锁等待（★ 见 §5）
PID=$(pgrep -f 'wineboot\|app.exe' | head -1 || true)
for t in /proc/$PID/task/*; do
  printf '%-8s %-16s %-10s wchan=%s\n' \
    "${t##*/}" "$(cat $t/comm 2>/dev/null)" \
    "$(awk '/^State:/{print $2,$3}' $t/status 2>/dev/null)" \
    "$(cat $t/wchan 2>/dev/null)"
done
#   期望：多个线程 S + wchan=futex，且两次快照 vol 计数不变 → 死锁

# 2) 抓锁反转日志（★ 见 §3）
WINEDEBUG="err+all,+tid,+seh,+process" wine app.exe 2>dbus.log
grep -nE 'RtlpWaitForCriticalSection|blocked by' dbus.log | head -20
grep -iE 'mountmgr|dbus|udisks' dbus.log | head -20

# 3) 确认宿主 D-Bus 状态
systemctl is-active dbus.service dbus.socket 2>/dev/null || true
ls -la /run/dbus/system_bus_socket 2>/dev/null || echo "没有系统总线 socket（★ 最小化/容器环境的典型特征）"
systemctl is-active udisks2.service 2>/dev/null || true

# 4) 确认 mountmgr 在活动
WINEDEBUG="err+all,fixme+mountmgr" wine app.exe 2>&1 | grep -i mountmgr | head
```

### 11.3 ★ 处置：用用户命名空间遮住 `/run/dbus`

核心思路：让 Wine **看不到** `/run/dbus`，它就不会去连系统总线，也不会订阅 udisks2 信号，从而绕开整个交叉等待路径。

```bash
# ★ 首选方案：用户命名空间 + mount namespace，把 /run/dbus 遮成空目录
unshare --user --map-root-user --mount \
  bash -c '
    # 在新的 mount namespace 里，用空目录遮住 /run/dbus
    mount --bind /tmp/empty-dbus /run/dbus 2>/dev/null || {
      # 若 /run/dbus 不存在，直接建一个空目录再绑
      mkdir -p /tmp/empty-dbus /run/dbus
      mount --bind /tmp/empty-dbus /run/dbus
    }
    export WINEPREFIX="$HOME/wineprefixes/app"
    export LANG=zh_CN.UTF-8
    export LC_ALL=zh_CN.UTF-8
    exec wine "C:\\Program Files\\Vendor\\App\\app.exe" "$@"
  ' -- "$@"
```

**如果 `/run/dbus` 遮不住**（比如 /run 是 tmpfs 且权限受限），改用 tmpfs 直接盖：

```bash
unshare --user --map-root-user --mount \
  bash -c '
    mount -t tmpfs -o size=1m,mode=755 tmpfs /run/dbus 2>/dev/null || true
    export WINEPREFIX="$HOME/wineprefixes/app"
    exec wine app.exe
  '
```

**配合关闭 udisks2 集成（最后手段，不推荐）：**

> ★ 这会影响 GNOME 的磁盘自动挂载、回收站和文件管理器；只在你确认 `wine-nobus` / user namespace 都无效时使用。
> 先记录恢复命令：`sudo systemctl unmask udisks2.service && sudo systemctl start udisks2.service`。
> 优先用临时 `stop`，不要把 `mask` 写进系统长期状态。

```bash
# 临时停止（重启后恢复；不要用 mask 持久化）
sudo systemctl stop udisks2.service

# 或者彻底阻止 Wine 的设备枚举去碰 D-Bus（配合上面的遮蔽一起用）
# 在启动器里加
export WINEDLLOVERRIDES="mountmgr.sys=b"
```

**验证修复：**

```bash
# ★ 修复后应该能看到 prefix 正常完成初始化
WINEPREFIX="$HOME/wineprefixes/app" wineserver -k
timeout 120 unshare --user --map-root-user --mount \
  bash -c 'mkdir -p /tmp/empty-dbus; mount --bind /tmp/empty-dbus /run/dbus 2>/dev/null || true;
           export WINEPREFIX="$HOME/wineprefixes/app"; wineboot -u'
echo "exit=$?"
#   exit=0 且不超时 → 修好了
#   仍然超时 → 回去做 §5 线程快照，确认是不是同一类锁
```

★ **注意**：`unshare --user --map-root-user` 需要内核开启非特权用户命名空间（`kernel.unprivileged_userns_clone=1`）。检查：

```bash
cat /proc/sys/kernel/unprivileged_userns_clone 2>/dev/null || echo "该 sysctl 不存在（通常表示已允许）"
cat /proc/sys/user/max_user_namespaces 2>/dev/null || true
```

---

## 12. 重建 prefix（终极手段）

**症状**：以上所有方法都试过，prefix 状态仍然诡异——启动即崩、注册表读不到、`alldlls=default` 也救不回、装任何运行库都失败、日志里充满无法解释的错误。

**根因**：prefix 被深度污染。可能是：`wineboot -u` 跨大版本升级失败过、被某个安装器写坏注册表、手动改 `user.reg` 时格式出错，或者**早期用旧版 Wine 建的**。

★ **关于"旧版 Wine 建的 prefix"**：Wine **不保证新版本能读懂旧版本建的 prefix**。Wine 1.x / 2.x 时代的老 prefix 缺现代 Wine 期望的注册表键和 DLL，升级后常见症状是启动器报缺 `kernel32`、注册表项读不到、界面乱码。判据：

```bash
# system.reg 里没有 #arch 行 → 1.x 时代建的
grep -c '#arch' "$WINEPREFIX/system.reg"        # 返回 0 即为 1.x 时代
```

`wineboot -u` 能修一部分，但**不保证**修好。【社区】结论：**跨大版本升级 Wine 时，新建 prefix 重装软件，比修旧 prefix 更快更可靠。**

★ **重建前必做：备份 `user.reg`。** `user.reg` 里有你所有的 DLL override、Direct3D 配置、窗口位置、软件自己的注册表项（**专业软件的许可信息常存在这里，丢了要重新激活**）。

### 12.1 备份

```bash
export APP="autocad2022"
export OLD="$HOME/wineprefixes/$APP"

# 1) ★ 停掉 wineserver，否则备份到的可能是内存里的旧状态，且会互相覆盖
WINEPREFIX="$OLD" wineserver -k
sleep 2
pgrep -a wineserver || true

# 2) ★ 备份 user.reg（最关键）
cp -v "$OLD/user.reg" "$HOME/${APP}-user.reg.$(date +%Y%m%d-%H%M%S).bak"

# 3) 备份 system.reg 和整个注册表（可选但建议）
cp -v "$OLD/system.reg" "$HOME/${APP}-system.reg.$(date +%Y%m%d-%H%M%S).bak"

# 4) 备份可能含许可/配置的软件数据目录（★ 专业软件必查）
#   常见位置：
tar czf "$HOME/${APP}-appdata.$(date +%Y%m%d-%H%M%S).tar.gz" \
  -C "$OLD/drive_c" \
  "users/$(whoami)/AppData/Roaming" 2>/dev/null || true
#   也可能在这：
ls "$OLD/drive_c/ProgramData/" | head -20
ls "$OLD/drive_c/users/"*/AppData/Local/ 2>/dev/null | head -20

# 5) 记录当前 override 和 Direct3D 配置（重建后照抄）
WINEPREFIX="$OLD" wine reg query 'HKCU\Software\Wine\DllOverrides' > "$HOME/${APP}-overrides.txt" || true
WINEPREFIX="$OLD" wine reg query 'HKCU\Software\Wine\Direct3D'     > "$HOME/${APP}-d3d.txt" || true
cat "$HOME/${APP}-overrides.txt"

# 6) 记下已装的运行库
WINEPREFIX="$OLD" winetricks list-installed > "$HOME/${APP}-verbs.txt" || true
cat "$HOME/${APP}-verbs.txt"

# 7) 整体冷备（最保险，prefix 通常几百 MB 到几 GB）
tar czf "$HOME/${APP}-prefix-full.$(date +%Y%m%d).tar.gz" -C "$HOME/wineprefixes" "$APP"
```

### 12.2 重建

```bash
export APP="autocad2022"
export NEW="$HOME/wineprefixes/${APP}-new"

# 1) 用新目录，★ 不要立刻删旧的（万一新 prefix 也失败，还能回退）
export WINEPREFIX="$NEW"
export WINEARCH=win64        # ★ 创建前确认好架构，之后不可改（win32 / win64 只能二选一）
wineboot -u

# 2) 验证架构
grep '#arch' "$NEW/system.reg"

# 3) 按 §12.1 记录的清单，逐个装回运行库（★ 报什么装什么，别全装）
WINEPREFIX="$NEW" winetricks -q vcrun2022 corefonts cjkfonts

# 4) 照抄 override（★ 注册表用全单词语法：native,builtin / native / builtin；
#    环境变量 WINEDLLOVERRIDES 只接受 n / b / n,b 缩写，两套不要混）
WINEPREFIX="$NEW" wine reg add 'HKCU\Software\Wine\DllOverrides' \
  /v msvcrt /t REG_SZ /d 'native,builtin' /f

# 5) 照抄 Direct3D 配置
WINEPREFIX="$NEW" wine reg add 'HKCU\Software\Wine\Direct3D' \
  /v renderer /t REG_SZ /d 'vulkan' /f

# 6) 装回软件（用同一个安装器 / 同一个安装包）
# 7) ★ 从旧 prefix 迁回软件自己的注册表项（如果软件有许可/配置存在 HKCU）
#   做法 A：只迁软件相关的键（推荐，避免带入污染）
WINEPREFIX="$NEW" wine regedit /tmp/vendor-hkcu.reg
#   做法 B：把旧 user.reg 里的软件键手工挑出来合并（谨慎，可能带回污染）

# 8) 迁回 AppData
tar xzf "$HOME/${APP}-appdata.*.tar.gz" -C "$NEW/drive_c" 2>/dev/null || true
```

★ **迁移 `user.reg` 一定要挑着迁，不要整份覆盖。** 整份覆盖会把污染一起带回来，等于没重建。只迁软件厂商自己的键（通常是 `HKCU\Software\<VendorName>`）。

```bash
# 从旧 user.reg 里抽出一个子树（示例：Autodesk）
WINEPREFIX="$OLD" wine reg export 'HKCU\Software\Autodesk' /tmp/autodesk-hkcu.reg /y || true
#   审查内容（★ 确认没有 DllOverrides / Direct3D 等 Wine 自己的键混进去）
head -30 /tmp/autodesk-hkcu.reg
#   再导入新 prefix
WINEPREFIX="$NEW" wine regedit /tmp/autodesk-hkcu.reg
```

### 12.3 切换与回退

```bash
export APP="autocad2022"
export OLD="$HOME/wineprefixes/$APP"
export NEW="$HOME/wineprefixes/${APP}-new"

# ★ 验证新 prefix 确实好了，再切换
WINEPREFIX="$NEW" WINEDEBUG="err+all" wine "C:\\Program Files\\Vendor\\App\\app.exe" 2>verify.log
echo "exit=$?"
grep -cE 'err:' verify.log || true

# 切换：旧 prefix 改名保留（★ 不要直接删，留作回退）
mv "$OLD" "$HOME/wineprefixes/${APP}-old-$(date +%Y%m%d)"
mv "$NEW" "$OLD"

# 清理 wineserver 状态（★ 只删没有 socket 的目录，见 §9）
WINEPREFIX="$OLD" wineserver -k
for d in /tmp/.wine-$(id -u)/server-*/; do
  [ -d "$d" ] && [ ! -S "$d/socket" ] && rm -rf "$d"
done

# 观察几天没问题后再删旧的
#   rm -rf "$HOME/wineprefixes/${APP}-old-$(date +%Y%m%d)"    # ← 确认无误再执行
```

---

## 13. 窗口 / 三按钮 / 虚拟桌面诊断

**症状 A**：窗口**没有最小化 / 最大化 / 关闭三个按钮**，或标题栏是残缺的。
**症状 B**：窗口已最大化，**点"还原"要点很多次**才生效（有时几十次）。

### 13.1 ★ 根因：自绘标题栏 + Wine 没有 DWM 合成器

**自绘标题栏应用**（AutoCAD、Origin 等专业软件）自己画标题栏外观，但**最小化 / 最大化 / 关闭三按钮依赖 Windows DWM 绘制非客户区（non-client area）**。Wine **没有 DWM 合成器**，所以这三个按钮画不出来——不是程序 bug，是 Wine 缺合成层。

**解法：Wine 虚拟桌面**，让 Wine 自己扮演窗口管理器，画出真窗框和三按钮：

```bash
wine explorer /desktop=AppName,1600x1000 app.exe
```

### 13.2 ★ 虚拟桌面不要铺满屏幕（症状 B 的根因）

**现象**：虚拟桌面尺寸设成与屏幕相同（如 `1920x1200` 屏上设 `1920x1200`），窗口**贴边**时，鼠标落到边缘坐标（如 Wine 坐标 `x=1919`）会被**命中测试判成标题栏**，于是：

```
WM_SYSCOMMAND f012   ← SC_MOVE + HTCAPTION（只是拖动标题栏，不是我们要的）
WM_SYSCOMMAND f120   ← SC_RESTORE（真正的还原）
```

★ **判据**：日志里看到的是 `f012` 而不是 `f120`，就说明点击被命中测试劫持成了"拖动标题栏"。表现就是**"点还原要点很多次"**——只有碰巧没落在边缘坐标时才命中 `f120`。

**修复**：把虚拟桌面缩到比屏幕小一圈，让窗口边缘不贴屏幕边：

```bash
# 屏幕 2560x1600 → 用 1792x1120 或 1600x1000
wine explorer /desktop=AppName,1792x1120 app.exe
```

### 13.3 诊断工具

用 `scripts/diag-window-click.sh` 抓命中事件和坐标：

```bash
# 脚本内部使用的通道组合：
WINEDEBUG=+timestamp,+tid,+win,+user32 wine app.exe 2>win.log

# 关键看两类行：
#   1) WM_SYSCOMMAND f012 / f120 —— 判断点击被解释成了拖动还是还原
#   2) handle_nc_hit_test 的 pt 坐标 —— 看命中点是否落在边缘坐标上
grep -nE 'WM_SYSCOMMAND|handle_nc_hit_test' win.log | tail -40
```

**判读**：`f012` 占比高 + `handle_nc_hit_test` 的 `pt` 坐标贴着虚拟桌面边界 → 就是 §13.2 的贴边问题，按缩小虚拟桌面尺寸处置。

---

## 附：症状 → 章节速查表

| 症状 | 先看 |
|---|---|
| 什么都不输出就退出 | §8（脚本 `set -e`）、§9（陈旧 socket） |
| 完全启动不了，无任何输出 | §9、§8、§2.3（缺 DLL） |
| 弹窗「找不到 XXX.dll」 | §2.3、§7 |
| 启动即崩，0xc0000005 | §2.1、§4 |
| 启动即崩，0xc000001d | §2.2（CPU 指令集） |
| 卡住不动，CPU 0% 或 100% | §5（线程快照）、§3（死锁）、§11（D-Bus） |
| 卡在「正在初始化」 | §11、§3、§5 |
| 内存持续暴涨直到被 OOM kill | §6（`+loaddll` 计数 + UCRT 转发器根因与修复） |
| 窗口没有最小化/最大化/关闭三按钮 | §13.1（自绘标题栏 + 无 DWM → 虚拟桌面） |
| 点"还原"要点很多次才生效 | §13.2（虚拟桌面贴边 → `f012` 命中测试） |
| 界面语言不对 / 中文乱码 | §10（locale）、§10.4（字体） |
| override 设了没效果 | §7.1（看日志行尾 native/builtin）、§7.3（override 混乱的成因与修法） |
| 3D 视口黑屏 / 极慢 | 图形栈（渲染器 opengl/vulkan/gdi/no3d、llvmpipe 软件渲染判定、DXVK）见本 skill 的 methodology.md |
| 怎么都修不好 | §12（重建 prefix） |

---

**信息来源类别说明：**
【官方】man wine https://manpages.debian.org/testing/wine/wine.1.en.html 、WineHQ Wiki https://wiki.winehq.org/Known_Issues 、Wine-Staging https://wiki.winehq.org/Wine-Staging
【社区】ArchWiki 中文 https://wiki.archlinuxcn.org/zh-cn/Wine 以及本项目实测经验（§5 线程快照法、§9 socket 清理、§11 D-Bus 锁反转为实测有效方案）
