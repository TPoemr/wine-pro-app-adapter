# Wine 通用安装与适配方法论

> **本文档定位**：Wine 通用安装与适配方法论（构建选择 / prefix 管理 / 运行库 / DLL override / 图形栈 / 安全边界），**跨软件通用**。
> 排查具体故障（崩溃、死锁、OOM、locale、窗口异常）请看本 skill 的 `diagnostics.md`；各厂商专属细节（路径、注册表键、安装器绕法）请看本 skill 的 `vendor-<厂商>.md`。

> 适用范围：在 Linux 上用 Wine 运行 Windows 专业软件（Autodesk / Adobe / Dassault / OriginLab 等）。
> 来源标注：【官方】= Wine 官方文档 / man page；【社区】= 社区经验或本项目实测。

相关来源链接：

- man wine：https://manpages.debian.org/testing/wine/wine.1.en.html
- WineHQ Wiki（已知问题）：https://wiki.winehq.org/Known_Issues
- Wine-Staging：https://wiki.winehq.org/Wine-Staging
- ArchWiki 中文 Wine：https://wiki.archlinuxcn.org/zh-cn/Wine

---

## 目录

- [1. 构建选择](#1-构建选择)
  - [1.1 四条线的定位差异](#11-四条线的定位差异)
  - [1.2 选型判据（按顺序判断，命中即停）](#12-选型判据按顺序判断命中即停)
  - [1.3 ★ 同一台机器可能同时装了多套 Wine（实战高频坑）](#13-同一台机器可能同时装了多套-wine实战高频坑)
    - [1.3.1 ★ 先纠正：32 位能力不能靠任何"静态特征"判断](#131-先纠正32-位能力不能靠任何静态特征判断)
    - [1.3.2 ★ 零输出挂死三分类（症状相同，处置完全不同）](#132-零输出挂死三分类症状相同处置完全不同)
    - [1.3.3 NTsync：高版本 TkG / Staging 构建的隐形变量](#133-ntsync高版本-tkg-staging-构建的隐形变量)
  - [1.4 ★ 建不出 prefix 时的兜底：克隆基线 prefix](#14-建不出-prefix-时的兜底克隆基线-prefix)
- [2. prefix 管理](#2-prefix-管理)
  - [2.1 WINEPREFIX](#21-wineprefix)
  - [2.2 WINEARCH=win64 | win32](#22-winearchwin64--win32)
  - [2.3 wineboot -u](#23-wineboot--u)
  - [2.4 一应用一 prefix 原则](#24-一应用一-prefix-原则)
  - [2.5 prefix 不兼容旧版 Wine 的坑](#25-prefix-不兼容旧版-wine-的坑)
- [3. 运行库与 winetricks](#3-运行库与-winetricks)
  - [3.1 常用 verb 一览](#31-常用-verb-一览)
  - [3.2 「报什么装什么」原则](#32-报什么装什么原则)
  - [3.3 winetricks 基本用法](#33-winetricks-基本用法)
  - [3.4 修坏 prefix 的急救：`winetricks alldlls=default`](#34-修坏-prefix-的急救winetricks-alldllsdefault)
- [4. DLL override 两处配置（★ 最关键的坑）](#4-dll-override-两处配置-最关键的坑)
  - [4.1 语法对照表](#41-语法对照表)
  - [4.2 环境变量 `WINEDLLOVERRIDES`（单字符语法）](#42-环境变量-winedlloverrides单字符语法)
  - [4.3 注册表 `HKCU\Software\Wine\DllOverrides`（全单词语法）](#43-注册表-hkcusoftwarewinedlloverrides全单词语法)
  - [4.4 决策：什么时候用哪一套](#44-决策什么时候用哪一套)
- [4.5 UCRT / `api-ms-win-crt-*` 转发器（★ 第 1 层 VC++ 运行库）](#45-ucrt--api-ms-win-crt--转发器-第-1-层-vc-运行库)
  - [4.5.1 根因：Wine 的 ntdll 不含 API set 映射](#451-根因wine-的-ntdll-不含-api-set-映射)
  - [4.5.2 缺失时的级联失败链](#452-缺失时的级联失败链)
  - [4.5.3 修复方式](#453-修复方式)
  - [4.5.4 依据](#454-依据)
- [5. 图形栈](#5-图形栈)
  - [5.1 显示后端：X11 vs Wayland](#51-显示后端x11-vs-wayland)
  - [5.2 三档渲染器与 `WINE_D3D_CONFIG`](#52-三档渲染器与-wine_d3d_config)
  - [5.3 DXVK / VKD3D 依赖 Vulkan 驱动](#53-dxvk--vkd3d-依赖-vulkan-驱动)
- [6. 社区工具](#6-社区工具)
  - [6.1 各工具解决什么问题](#61-各工具解决什么问题)
  - [6.2 选型顺序（★ 按此顺序考虑，别跳）](#62-选型顺序-按此顺序考虑别跳)
  - [6.3 命令行基线（推荐做法）](#63-命令行基线推荐做法)
- [7. 安全边界](#7-安全边界)
  - [7.1 风险清单](#71-风险清单)
  - [7.2 实际可用的缓解措施（★ 都不是沙盒，只是降低暴露面）](#72-实际可用的缓解措施-都不是沙盒只是降低暴露面)
  - [7.3 明确的行为准则](#73-明确的行为准则)
- [附：快速检查清单](#附快速检查清单)

---

## 1. 构建选择

Wine 有多条发行线，定位完全不同。**选错构建是后面所有坑的源头**，所以第一步必须先定构建。

### 1.1 四条线的定位差异

| 构建 | 性质 | 适合场景 | 风险 |
|---|---|---|---|
| **Wine Stable** | 上游稳定分支，bug 修得少、回归测试多 | 日常办公软件、已验证可用的专业软件长期跑 | 新硬件/新 API 支持慢 |
| **Wine Development** | 上游开发分支，功能最新 | 需要新 API、新驱动适配；愿意一起踩坑并回报 bug | 崩溃多，不适合生产 |
| **Wine-Staging** | **不是 fork，是打在 Wine 上的 patchset** | 需要 CSMT、MF 媒体基础、RawInput、虚拟桌面增强、IME 增强等 | 补丁引入的 bug 不在上游追踪范围 |
| **Proton / GE-Proton** | Valve 的 fork + 大量游戏向补丁 | 游戏；`protontricks` 生态；但专业软件常被游戏向补丁干扰 | Steam 之外要手工搭 prefix，较重 |
| **CrossOver** | CodeWeavers 商业发行，Staging 补丁的商业化 + 官方支持 | 预算允许、要「装完能用」和官方支持 | 闭源、付费、定制受限于厂商 |

★ **关键认知：Wine-Staging 是 patchset，不是 fork。**【官方】https://wiki.winehq.org/Wine-Staging —— 它以上游 Wine 源码为基础额外打补丁，所以它的版本号与上游一致（如 Staging 10.x 对应上游 10.x）。因此：

**报 bug 的正确姿势：必须同时测 upstream。** 如果程序在 Wine-Staging 崩而在同版本上游 Wine 不崩，那这个 bug 属于 Staging 补丁，应报给 Wine-Staging（wine-staging 仓库 issue）；如果两边都崩，报 WineHQ Bugzilla。

```bash
# 并行验证「是不是 Staging 补丁引入的」
# 1) 记录两个构建的版本号，确认上游版本号与 staging 基准一致
wine --version                      # 例如 wine-10.0 (Staging)
/opt/wine-upstream/bin/wine --version   # 例如 wine-10.0

# 2) 用同一份 prefix 模板各起一个 prefix 对比（prefix 复制方法见 §2）
cp -a ~/.wine-template ~/.wine-upstream-test
cp -a ~/.wine-template ~/.wine-staging-test

# 3) 同样命令行分别跑，记录退出码与 stderr 差异
WINEPREFIX=$HOME/.wine-upstream-test /opt/wine-upstream/bin/wine app.exe 2>upstream.log; echo "exit=$?"
WINEPREFIX=$HOME/.wine-staging-test  wine app.exe 2>staging.log;  echo "exit=$?"
diff <(sed 's/0x[0-9a-f]*/ADDR/g' upstream.log) <(sed 's/0x[0-9a-f]*/ADDR/g' staging.log)
```

### 1.2 选型判据（按顺序判断，命中即停）

1. **厂商明确提供 Linux 原生版** → 不用 Wine。查官网 / 发行版仓库。
2. **程序是游戏，或重度依赖 Direct3D** → 优先 Proton / GE-Proton（DXVK 集成好、媒体基础完整）。
3. **厂商有 CrossOver 官方支持的 "Compatibility Database" 条目** → 商业场景首选 CrossOver（能省下大量适配工时）。
4. **程序是 32 位老软件 / CAD / 测量类** → Wine Stable + 32 位 prefix（见 §2.2），必要时才上 Staging。
5. **需要 CSMT / Media Foundation / RawInput / 更好的中文 IME** → Wine-Staging。
6. **上述都不命中** → 先用 Wine Stable 试通，再考虑升级到 Staging。**不要一开始就上 Staging 或 GE-Proton**。

★ 社区经验：专业软件（尤其带许可/加密狗/驱动 SDK 的）往往对 Wine 版本极其敏感。**一旦调通就锁版本**，把 wine 二进制路径和版本号写进启动脚本，不要让发行版的 `pacman -Syu` / `apt upgrade` 悄悄升级。

```bash
# 锁定版本（Arch 系）
sudo pacman -S wine-stable        # 装独立包名，避免随 wine 滚动
# 记账：把当前可用版本写进启动脚本注释
echo "# tuned for: $(wine --version)" >> run.sh
```

### 1.3 ★ 同一台机器可能同时装了多套 Wine（实战高频坑）

【本项目实测】在一台既有外部盘部署（Neutron 等定制 Wine）又装了发行版 Wine（`/usr/bin/wine`）的机器上，**PATH 与自动发现规则会让"你以为在用的那套"和"实际在用的那套"不是同一个**。

典型翻车现场：

| 现象 | 真实原因 |
|---|---|
| `wine --version` 显示 A 版，但行为和文档对不上 | PATH 顺序让"发现的那套"≠"实际用的那套" |
| `wineboot -i` / 安装器 **无任何日志直接超时** | ★ 三种不同病因，别混为一谈 —— 先做下方「三分类」 |
| 已装好的 prefix 也突然全挂 | 复用了同一批 wineserver socket / 同一套运行时 |

#### 1.3.1 ★ 先纠正：32 位能力不能靠任何"静态特征"判断

【本项目实测·2026-12-08】同一台机上两套 Wine 的实测结果，把三条常见判据全部证伪：

- Neutron 定制运行时（`wine-11.10 TkG Staging NTsync`）**带** `lib/wine/i386-unix`，是经典带 32 位 loader 的构建；
- `/usr/bin/wine`（`wine-11.23`）**没有** `i386-unix`，是 wow64 构建（`WINEARCH=win32` 直接报 `not supported in wow64 mode`）；
- 但它 `wow64.dll` / `wow64cpu.dll` 齐全、`i386-windows` 有 **1103** 个 PE、`~/.wine` 的 `syswow64` 有 **881** 个条目 —— **一个 32 位进程都起不来**（`wineserver` 正常，32 位进程静默挂死）。

| 看起来像判据 | 实际 |
|---|---|
| `syswow64` 非空 → 有 32 位能力 | ❌ 假。881 个条目照样跑不了 |
| `i386-windows` 有上千个 PE → 支持 32 位 | ❌ 假。只说明文件在 |
| 是 wow64 构建 / 有 `wow64.dll` → 能跑 32 位 | ❌ 假。构建支持 ≠ 本机能跑 |
| 定制版一定没 32 位、系统版一定有 | ❌ 反了 |

**唯一可信判据：真跑一个 32 位进程。**

```bash
scripts/probe-32bit.sh --wine /usr/bin/wine --prefix ~/.wine
# 退出码: 0=可运行  1=有明确报错  2=挂死  3=无法判定(缺 prefix)
```

#### 1.3.2 ★ 零输出挂死三分类（症状相同，处置完全不同）

`probe-32bit.sh` 会同时探测 wineserver 层，正是为了分这三类。**先分类再动手，否则会把 B 类当 A 类修，白试一晚。**

| 分类 | 判据 | 病因 | 处置 |
|---|---|---|---|
| **A · wineserver 层** | probe 输出里 `wineserver` 一行也是「挂死」；`wineserver -p` 无响应 | wineserver 起不来：NTsync 缺 `/dev/ntsync`、运行时/prefix 放在 NTFS 或外部盘、陈旧 socket | 运行时与 prefix 都放 ext4；查 `/dev/ntsync`；清陈旧 socket（见 `diagnostics` 陈旧 socket 一节） |
| **B · 32 位 loader 层** | wineserver 正常，只有 32 位进程挂死 | 该构建的 32 位路径在本机不可用 | **换 Wine 构建或换机器**。补 `syswow64` 文件**无效** |
| **C · prefix 创建层** | `wineboot -i` 挂死，但**已有 prefix 能跑** `wine cmd /c echo ok` | 新建 win64 prefix 要拉起 32 位组件填 `syswow64`，B 类问题在这里先炸 | 走 §1.4 克隆兜底，别等 |

> 【本项目实测】C 类最容易误判成"网络卡住 / 磁盘慢"。判据很干脆：**旧 prefix 能执行命令，新 prefix 建不出来** → 就是 C 类。

#### 1.3.3 NTsync：高版本 TkG / Staging 构建的隐形变量

`wine --version` 里带 `NTsync` 的构建依赖内核 `/dev/ntsync`（Linux 6.14+）。宿主没有该设备时，部分构建会**整条启动路径静默挂死**（`wineboot` 连 `drive_c` 都不建、零输出）。先查：

```bash
ls -la /dev/ntsync; uname -r
```

**动手前先摸清有几套 Wine**（静态信息只用来找路径，不用来下结论）：

```bash
# 1) 有哪些 wine 可执行
type -a wine 2>/dev/null; ls -d /usr/bin/wine /opt/wine*/bin/wine /run/media/*/winer/*/bin/wine 2>/dev/null
# 2) 各自版本（只看版本，32 位能力交给 probe-32bit.sh）
for w in /usr/bin/wine /run/media/*/winer/*/bin/wine; do
  [ -x "$w" ] || continue
  printf '%-52s %s\n' "$w" "$("$w" --version 2>/dev/null | head -1)"
done
# 3) 32 位能力：逐套实跑（唯一可信判据）
#    scripts/probe-32bit.sh --wine <wine> --prefix <已初始化的 prefix>
```

★ **判据**：
- **32 位安装器 / 32 位 helper**（Adobe CC 安装器、旧版 InstallShield、部分 ODIS 安装器）→ 用 `probe-32bit.sh` 逐套实测，**哪套退出码为 0 用哪套**；都非 0 就别硬上，先如实告知用户（见 SKILL.md 阶段 0 环境闸门）。
- **纯 64 位程序** → 任何构建都行，定制 Wine 的 patched natives（dwrite/dcomp/dxcore）更值钱。
- `wine-env-probe.sh` 会同时报「另一套 Wine」「32 位文件（仅供参考）」「32 位实跑（判决）」三行 —— **只看最后一行**。

★ 显式指定要用哪套（不依赖 PATH 顺序）：

```bash
# 建 prefix 时就写死路径
WINEPREFIX=$HOME/.local/share/wine/prefixes/myapp WINEARCH=win64 \
  /usr/bin/wine wineboot -i
# 启动器里同样写死（启动脚本顶部注释「tuned for: <版本>」）
exec /usr/bin/wine "$WINEPREFIX/drive_c/Program Files/App/app.exe" "$@"
```

---

### 1.4 ★ 建不出 prefix 时的兜底：克隆基线 prefix

【本项目实测】命中 §1.3.2 的 **C 类**时（`wineboot -i` 永远卡住、旧 prefix 却正常），**不要再反复重建 prefix** —— 新建 prefix 必须拉起 32 位组件，这条路本身是坏的。可用的办法是**克隆一个已初始化的 prefix**，把它当基线镜像。

```bash
# 1) 找一个已初始化、且能执行命令的 prefix 作为基线
BASE="$HOME/.wine"          # 或任何 `wine cmd /c echo ok` 能出结果的 prefix
WINEPREFIX="$BASE" wine cmd /c "echo BASE_OK"     # 必须先验证这条

# 2) 克隆（不要用 cp -a：某些沙箱/文件系统上保留时间戳会 EPERM，虽然不影响结果但会刷一堆报错）
cp -r "$BASE" "$HOME/.local/share/wine/prefixes/myapp"

# 3) 验证克隆体可用
WINEPREFIX="$HOME/.local/share/wine/prefixes/myapp" wine cmd /c "echo CLONE_OK"
```

要点：

- **克隆体沿用基线的 `WINEARCH` 和注册表**，所以基线必须是目标软件要用的架构（专业软件基本都是 `win64`）。
- **不要为了"克隆后同步"去跑 `wineboot -u`** —— 在定制 Wine（Neutron 等带 patched natives）上它是破坏性的（见 §2.3、`vendor-originlab.md` §5.3.3）。
- 克隆只解决"prefix 能建出来"；**它不会修好 32 位 loader**。若 §1.3.1 实测是 B 类，克隆出来的 prefix 里 32 位程序照样挂死 —— 克隆是让 64 位程序先能跑，不是万能药。
- 基线 prefix 的 `dosdevices/` 里的符号链接会被一起复制（`cp -r` 保留 symlink），克隆后 `Z:` 仍指向 `/`，符合预期。
- 用完清理：`du -sh` 看一下克隆体大小（win64 完整 prefix 约 400 MB 起），别把家目录撑爆。

---

## 2. prefix 管理

prefix = 一个假的 `C:\` 加上注册表、wineserver 状态、已装运行库。**它是 Wine 的一切状态载体**，也是最容易被搞坏的东西。

### 2.1 WINEPREFIX

【官方】man wine：`WINEPREFIX` 指定 Wine 使用的目录，默认 `$HOME/.wine`。

```bash
# 每个应用一个独立 prefix，绝对不要共用默认 ~/.wine
export WINEPREFIX="$HOME/wineprefixes/autocad2022"
export WINEARCH=win64
mkdir -p "$WINEPREFIX"      # Wine 会自己往里填充；目录存在即可，不要手动放文件
wineboot -u                 # 初始化/更新 prefix（首次会创建 C: drive）
```

### 2.2 WINEARCH=win64 | win32

★ **重点坑：架构在 prefix 创建时确定，之后不可更改。**

`WINEARCH=win32` 创建的 prefix 里没有 64 位支持（WoW64 缺失），往里塞 64 位程序直接跑不起来；反过来，`win64` prefix 可以通过 WoW64 跑 32 位程序，但代价是 32 位 DLL 依赖的加载路径更复杂、偶发兼容问题。**老 32 位专业软件（很多测量/采集软件）用 win32 prefix 更稳。**

★ 两个前提别忘：**① 这套 Wine 的 32 位路径必须实测可用**（`probe-32bit.sh` 退出码 0，见 §1.3.1）——`#arch=win64` 只说明 prefix 是 64 位，不保证 32 位能跑；**② 纯 wow64 构建拒绝 `WINEARCH=win32`**（会报 `not supported in wow64 mode`），此时只能用 win64 prefix，没有 win32 这条路。

创建后就地验证：

```bash
grep '#arch' "$WINEPREFIX/system.reg"
```

- 看到 `#arch=win64` → 64 位 prefix（理论上可跑 64 位 + 32 位，**但 32 位能不能跑要实测**，见 §1.3.1）
- 看到 `#arch=win32` → 32 位 prefix（只能跑 32 位）
- **没有 `#arch` 行** → 这是一个非常老的 prefix（Wine 1.x 时代），【官方】这种 prefix 与现代 Wine 不兼容，必须重建

★ **验证架构是否与程序匹配：**

```bash
# ★ 不要用 grep -o 'PE32\+*' —— 实测它对 PE32 与 PE32+ 都输出 PE32，无法区分
file /path/to/app.exe
# 输出含 "PE32+ executable" → 64 位
# 输出含 "PE32 executable"（无 +） → 32 位（win64 prefix 靠 WoW64 跑）
# 更稳妥的判据：objdump -p app.exe | grep -E 'PE32|Machine'（x86-64 / i386 明确）
```

**试图"转换"架构是不存在的操作**——只能新建 prefix 再装一遍软件。所以**建 prefix 前先确认目标程序位数**。

### 2.3 wineboot -u

`wineboot -u`（update）用于：首次初始化 prefix、换了 Wine 版本后更新 prefix 里的 DLL/注册表结构。

```bash
# 场景 A：首次创建
WINEPREFIX=$HOME/wineprefixes/app WINEARCH=win64 wineboot -u

# 场景 B：升级 Wine 之后，同步 prefix
WINEPREFIX=$HOME/wineprefixes/app wineboot -u

# 场景 C：prefix 卡在"正在初始化"时，先杀干净再重建运行环境
WINEPREFIX=$HOME/wineprefixes/app wineserver -k
sleep 2
WINEPREFIX=$HOME/wineprefixes/app wineboot -u
```

★ `wineboot -u` **不会**删除你装的软件和数据，它只更新 Wine 自身的系统部分。真正会毁数据的是删 prefix 目录。

★ ★ **警告：在带 patched natives 的定制 Wine prefix 上禁止执行 `wineboot -u`。**
`wineboot -u` 在**标准 Wine prefix 上是常规操作**（首次初始化、升级 Wine 后同步 prefix 都靠它）。但在 **Neutron 等定制 Wine 的 prefix 上绝对不要跑**——它会 **revert 掉定制 Wine 的 patched natives（dwrite / dcomp / dxcore）**，把已经调好的图形栈退回原状，之前的所有适配工作全部白费，而且症状往往表现为"突然又黑屏/又卡"，很难联想到是 `wineboot -u` 干的。
**判据**：先确认你的 Wine 是不是定制构建（`wine --version` 看是否带定制标识、是否有 patched natives）。**只要是定制 Wine，就跳过 `wineboot -u`，改用该定制 Wine 自己的 prefix 重建/同步流程。**

★ **任何"更新 prefix"的操作都要先确认定制 Wine 的补丁还在**（例如用 `WINEDEBUG=+loaddll` 确认 `dwrite` / `dcomp` / `dxcore` 加载的是 native patched 版本，而不是被 revert 后的 builtin）。

### 2.4 一应用一 prefix 原则

理由（【社区】+【官方】环境隔离思路）：

1. 不同软件要的运行库版本冲突（vcrun2015 与 vcrun2022 的 msvcp140 版本不同）。
2. 一个软件把 prefix 装坏（`alldlls=default` 都救不回）不会连累其他。
3. 可以为每个应用单独设 `WINEDLLOVERRIDES`、注册表、渲染器。
4. 排查时样本单一，日志干净。

```bash
# 约定目录结构
mkdir -p "$HOME/wineprefixes"
# 命名建议：<厂商>-<产品>-<版本>-<arch>
export WINEPREFIX="$HOME/wineprefixes/autodesk-autocad-2022-win64"
```

★ **反面教材：** 往默认 `~/.wine` 里连装 5 个软件，然后某个软件启动即崩——你分不清是哪个 DLL override 或哪个注册表项导致的。**新建 prefix 的成本远低于排查污染 prefix 的成本。**

### 2.5 prefix 不兼容旧版 Wine 的坑

【官方】https://wiki.winehq.org/Known_Issues —— Wine 不保证新版本能读懂旧版本建的 prefix。

- 老 prefix（Wine 1.x / 2.x 时代）缺少现代 Wine 期望的注册表键和 DLL，升级后常见症状：启动器报缺 `kernel32`、注册表项读不到、界面乱码。
- `wineboot -u` 能修一部分，但**不保证**能修好。
- 【社区】结论：**跨大版本升级 Wine 时，新建 prefix 重装软件，比修旧 prefix 更快更可靠。**

诊断"这个 prefix 到底多老"：

```bash
# system.reg 里没有 #arch 行 → 1.x 时代
grep -c '#arch' "$WINEPREFIX/system.reg"
# 看 prefix 创建时间（仅作参考，拷贝会改）
stat -c '%y' "$WINEPREFIX/system.reg"
```

**前缀备份与克隆（强烈建议每次大改前做）：**

```bash
# 备份（不含 wineserver 临时状态）
WINEPREFIX=$HOME/wineprefixes/app wineserver -k
tar czf "app-prefix-$(date +%F).tar.gz" -C "$HOME/wineprefixes" app

# 克隆成测试 prefix，用来做危险实验
cp -a "$HOME/wineprefixes/app" "$HOME/wineprefixes/app-test"
```

★ 克隆 prefix 后**必须**再 `wineboot -u` 一次，否则 wineserver 会因为缓存的路径/状态不一致而行为异常。

★ ★ **警告：这一条只适用于标准 Wine prefix。** 在 **Neutron 等带 patched natives 的定制 Wine prefix 上禁止执行 `wineboot -u`**——它会 revert 掉定制 Wine 的 patched natives（dwrite / dcomp / dxcore），导致图形栈退回原状、之前工作白费。定制 Wine 的 prefix 克隆后请按该定制 Wine 的流程同步，**不要**跑 `wineboot -u`。

---

## 3. 运行库与 winetricks

### 3.1 常用 verb 一览

| verb | 用途 | 典型需要的软件 |
|---|---|---|
| `vcrun2022`（及 `vcrun2019`/`2017`/`2015`/`2013`/`2012`/`2010`/`2008`/`2005`/`2003`/`6.0`） | VC++ 运行库（msvcp/msvcr/vcomp） | 几乎所有现代专业软件；VC++ 2015-2022 是同一套二进制，装 `vcrun2022` 通常足够 |
| `dotnet48`（及 `dotnet40`/`45`/`472` 等） | .NET Framework | Autodesk 的许可/激活组件、部分 Adobe 安装器、OriginLab 的 .NET 组件 |
| `corefonts` | 微软核心字体（Arial/Times/宋体替代等） | 界面字体错位、PDF 导出字形异常、对话框文字被截断 |
| `cjkfonts` | 中日韩字体 | ★ 中文界面显示成方块/问号 |
| `msxml6`（及 `msxml3`/`4`） | MSXML XML 解析器 | 安装器失败、授权校验失败、OriginLab 的 XML 导入 |
| `gdiplus` | GDI+ 图形 | 绘图异常、图标花屏、导出图片崩溃 |
| `riched20`（及 `riched32`） | 富文本控件 | 安装器/激活窗口里带格式的文本区空白或崩溃 |
| `mfc42`（及 `mfc40`/`mfc42u`） | MFC 运行库 | 老 CAD/测量软件启动即报缺 `mfc42.dll` |
| `vb6run` | VB6 运行库 | 老软件启动报缺 `msvbvm60.dll` |
| `dxvk` / `vkd3d`（winetricks 里的 `dxvk`；VKD3D 通常用发行版包） | Direct3D → Vulkan 转译 | D3D11/D3D12 程序渲染失败或极慢 |

### 3.2 「报什么装什么」原则

★ **不要一上来 `winetricks -q vcrun2022 dotnet48 corefonts cjkfonts msxml6 gdiplus riched20 mfc42 vb6run dxvk` 全装一遍。** 原因：

1. `.NET` 装到一半失败会让 prefix 进入半残状态（注册表有 .NET 项但文件不全）。
2. 多个运行库互相覆盖同一 DLL（如 `msvcp140.dll`）时难以定位冲突。
3. 装的东西越多，日志噪声越大，诊断越难。

正确做法：**从 Wine 的报错里读出缺什么，再装什么。**

```bash
# 第一步：空 prefix 裸跑一次，抓缺 DLL 的报错
WINEPREFIX=$HOME/wineprefixes/app wine app.exe 2>&1 | grep -i 'not found\|import_dll'
# 典型输出：err:module:import_dll Library MSVCP140.dll (which is needed by L"app.exe") not found
# → 说明缺 VC++ 2015-2022 运行库

# 第二步：只装被点到名的
WINEPREFIX=$HOME/wineprefixes/app winetricks -q vcrun2022

# 第三步：再跑，再看是否还有新的 not found
WINEPREFIX=$HOME/wineprefixes/app wine app.exe 2>&1 | grep -i 'not found'
```

★ **注意动词名不要自造。** 先查清单：

```bash
winetricks list-all | grep -i -E 'vcrun|dotnet|msxml|gdiplus|riched|mfc|vb6|font'
```

### 3.3 winetricks 基本用法

```bash
# 首次使用先更新缓存（否则下不到安装包）
# ★ 不要 sudo：Wine/winetricks 以 root 运行会把 prefix 文件属主改坏。
winetricks --self-update
# 如果 winetricks 装在 /usr/bin 且当前用户不可写，只升级“软件包本身”：
#   sudo pacman -S winetricks        # Arch
#   sudo apt install --only-upgrade winetricks   # Debian/Ubuntu
# 千万不要 sudo winetricks <verb>。

# 静默安装单个 verb（-q / --unattended）
WINEPREFIX=$HOME/wineprefixes/app winetricks -q vcrun2022

# 一次装多个（同一个 prefix 内，按顺序执行）
WINEPREFIX=$HOME/wineprefixes/app winetricks -q vcrun2022 corefonts cjkfonts

# 打开 GUI 做交互式设置（设 Windows 版本、装字体、虚拟桌面）
WINEPREFIX=$HOME/wineprefixes/app winetricks

# 看当前 prefix 的状态
WINEPREFIX=$HOME/wineprefixes/app winetricks settings
WINEPREFIX=$HOME/wineprefixes/app winetricks list-installed
```

★ **`winetricks` 会临时改写 `WINEDLLOVERRIDES` 来完成安装**（例如装 .NET 时强制 native mscoree），安装结束后通常恢复。如果装完后 prefix 出现莫名其妙的 DLL 加载顺序问题，先检查 `user.reg` 里的 `DllOverrides`（见 §4）以及 `env | grep WINEDLLOVERRIDES`。

### 3.4 修坏 prefix 的急救：`winetricks alldlls=default`

★ 【社区】当 prefix 里的 DLL override 被设成一堆 `native`（常见于手动改注册表、乱用 winetricks、被某个软件安装器改坏）导致程序根本启动不了时，**先把所有 DLL override 恢复成默认（builtin 优先）**：

```bash
# 该 verb 的作用：清掉 HKCU\Software\Wine\DllOverrides 下的所有自定义项
WINEPREFIX=$HOME/wineprefixes/app winetricks alldlls=default

# 之后重建运行环境。
# ★ 仅标准 Wine 可以 wineboot -u；Neutron/定制 prefix 禁止（会 revert patched natives）。
WINEPREFIX=$HOME/wineprefixes/app wineserver -k
WINEPREFIX=$HOME/wineprefixes/app wineboot -u     # 仅标准 Wine

# 定制 prefix 的安全替代：从备份恢复 user.reg，再重启应用
# cp -a "$WINEPREFIX/user.reg.bak-<时间戳>" "$WINEPREFIX/user.reg"
# WINEPREFIX=$WINEPREFIX wineserver -k

# 验证 override 确实被清空了
grep -A50 'DllOverrides' "$WINEPREFIX/user.reg" | head -60
# 期望：只剩 winetricks 自己留的少量项，或完全没有
```

⚠️ 这是**急救手段，会连带删掉你刻意设置的 override**（比如为了让某软件用 native DLL 而设的项）。用它之前先备份 `user.reg`：

```bash
cp "$WINEPREFIX/user.reg" "$WINEPREFIX/user.reg.bak.$(date +%s)"
```

---

## 4. DLL override 两处配置（★ 最关键的坑）

Wine 有**两处** DLL override 设置方式：环境变量 `WINEDLLOVERRIDES` 与注册表 `DllOverrides`。两者语法高度相似（Wine 官方：`module[,module...]={native|builtin}[,{b|n}]`，**只首字母有效**，即 `n`=`native`、`b`=`builtin`），约定上环境变量写单字符、注册表写全单词，仅为可读性而非语法限制。**真正的坑是同一 DLL 在两处设了不同策略**——环境变量优先，症状是「注册表改了没效果」。

### 4.1 语法对照表

| | 环境变量 `WINEDLLOVERRIDES` | 注册表 `HKCU\Software\Wine\DllOverrides` |
|---|---|---|
| 载体 | 进程环境 | prefix 的 `user.reg` |
| 加载顺序写法 | 约定单字符 `n`/`b`（全单词亦合法） | 约定全单词 `native`/`builtin` |
| 分隔符 | 逗号 `,` 分隔同一 DLL 的加载顺序 | 逗号 `,` 分隔加载顺序（写在同一个字符串值里） |
| 多 DLL 分隔 | **分号 `;`** | 各 DLL 独立一个键值 |
| 禁用某 DLL | **空值**，如 `foo=` | 设为空字符串 `""` |
| 匹配方式 | 可用通配符（如 `*msvcr*`） | 精确键名（不支持通配符） |
| 优先级 | 覆盖注册表设置 | 被环境变量覆盖 |

★ **一句话记忆：两处约定不同写法只为可读——环境变量习惯 `n/b`，注册表习惯 `native/builtin`。Wine 实际上都接受（只看首字母），所以 `WINEDLLOVERRIDES="msvcrt=native"` 也能生效；真正要避免的是同一 DLL 两处策略冲突。**

### 4.2 环境变量 `WINEDLLOVERRIDES`（单字符语法）

【官方】man wine 语法定义：格式为 `dll1[,dll2]=n|b|n,b|b,n` ，多个 DLL 之间用分号 `;` 分隔。

- `n` = native = **优先用 Windows 原版（微软真品）DLL**；Wine 自带的同名实现只作回落
- `b` = builtin = **优先用 Wine 自带的实现**；Windows 原版 DLL 只作回落
- `n,b` = 先试 native（Windows 原版），找不到回落到 builtin（Wine 自带）（**最常用的"我装了原生 DLL 就用它"**）
- `b,n` = 先试 builtin（Wine 自带），找不到再试 native（Windows 原版）
- `=n` 单独写表示禁用 builtin 版本（只允许 native）
- `foo=` （等号后为空）→ **禁用该 DLL**，程序加载它会失败

**正确示例：**

```bash
# 1) 最常见：装过原生 DLL，想让它优先，缺失时回落 builtin
export WINEDLLOVERRIDES="comdlg32,shell32=n,b"

# 2) 多个 DLL 各自不同策略，用分号分隔
export WINEDLLOVERRIDES="comdlg32,shell32=n,b;msvcrt=b,n;d3d11=b"

# 3) 禁用某个 DLL（例如下掉会崩的原生组件）
export WINEDLLOVERRIDES="wined3d="

# 4) 通配符：所有名字里带 msvcr 的都优先 native
export WINEDLLOVERRIDES="*msvcr*=n,b"

# 5) 临时测试（只影响这一次运行，不写进 prefix）
WINEDLLOVERRIDES="gdiplus=n,b" wine app.exe
```

**常见错误写法（★ 全部是错的）：**

```bash
# ✓ 合法（Wine 只取首字母）：等价 comdlg32=n,b
export WINEDLLOVERRIDES="comdlg32=native,builtin"

# ✗ 错误：= 后用逗号串起两个 DLL/WINE 会把 shell32=b 当成 comdlg32 的第二加载顺序，语义错乱
export WINEDLLOVERRIDES="comdlg32=n,shell32=b"
#   ✓ 正确：分号分隔不同 DLL
export WINEDLLOVERRIDES="comdlg32=n;shell32=b"
#   ✓ 也合法：= 前逗号分隔多个 DLL（官方示例 shell32,shlwapi=b）
export WINEDLLOVERRIDES="shell32,shlwapi=b"

# ✗ 错误：shell 里的分号没加引号，被 bash 当成命令分隔符
export WINEDLLOVERRIDES=comdlg32=n,b;msvcrt=b,n
#   ✓ 正确：整体加引号
export WINEDLLOVERRIDES="comdlg32=n,b;msvcrt=b,n"

# ✗ 错误：想"优先 builtin 回落 native"却写成逗号顺序反了
export WINEDLLOVERRIDES="msvcrt=n,b"     # 这是"优先 native"
export WINEDLLOVERRIDES="msvcrt=b,n"     # 这才是"优先 builtin"
```

★ **验证 override 是否真的生效**（不要靠猜）：

```bash
WINEDEBUG=+loaddll WINEDLLOVERRIDES="gdiplus=n,b" wine app.exe 2>&1 \
  | grep -i 'gdiplus'
# 期望看到：Loaded L"C:\\windows\\system32\\gdiplus.dll" at 0x...: native
# 若显示 builtin → override 没生效，检查引号/分号/是否被更外层脚本覆盖
```

### 4.3 注册表 `HKCU\Software\Wine\DllOverrides`（全单词语法）

等价文件位置：`$WINEPREFIX/user.reg`。用 `wine reg` 或 `regedit` 写入，**值用全单词**。

**正确示例：**

```bash
# 用 wine reg 写入（推荐，可脚本化）
WINEPREFIX=$HOME/wineprefixes/app wine reg add 'HKCU\Software\Wine\DllOverrides' \
  /v msvcrt /t REG_SZ /d 'native,builtin' /f

WINEPREFIX=$HOME/wineprefixes/app wine reg add 'HKCU\Software\Wine\DllOverrides' \
  /v gdiplus /t REG_SZ /d 'native' /f

# 查询当前值
WINEPREFIX=$HOME/wineprefixes/app wine reg query 'HKCU\Software\Wine\DllOverrides'
```

也可以直接改 `user.reg`（**必须先把 wineserver 停掉，否则会被内存中的注册表覆盖回去**）：

```bash
WINEPREFIX=$HOME/wineprefixes/app wineserver -k

# user.reg 里对应文本形态（注意：值内容要带引号，全单词）
# [Software\\Wine\\DllOverrides] 1234567890
# "msvcrt"="native,builtin"
# "gdiplus"="native"

# 改完立刻验证
WINEPREFIX=$HOME/wineprefixes/app wineboot -u
WINEPREFIX=$HOME/wineprefixes/app wine reg query 'HKCU\Software\Wine\DllOverrides'
```

**常见错误写法（★ 全部是错的）：**

```ini
; 约定写法：注册表用全单词（可读性最佳）
[Software\\Wine\\DllOverrides] 1234567890
"msvcrt"="native,builtin"
; 注：Wine 在注册表侧也按首字母解析，"n,b" 通常同样生效；
;     但一律写全单词可避免与环境变量混淆，本 skill 统一采用此约定。
```

```ini
; ✗ 错误：把加载顺序写反了，语义变成"优先 builtin"
"gdiplus"="builtin,native"   ; 这是 builtin 优先
"gdiplus"="native,builtin"   ; 这才是 native 优先
```

```ini
; ✗ 错误：想同时给多个 DLL 设同一个策略，于是把多个名字塞进一个值
"msvcrt,msvcp140"="native,builtin"   ; 注册表不支持，必须一 DLL 一键
```

```ini
; ✗ 错误：分号是环境变量的分隔符，注册表里没有这个语法
"msvcrt"="native,builtin;gdiplus=native"
```

### 4.4 决策：什么时候用哪一套

| 场景 | 用哪套 | 理由 |
|---|---|---|
| 临时试验 / 一次性排查 | 环境变量 | 改了立刻试，不污染 prefix |
| 启动脚本里针对某应用的固定配置 | 环境变量（写在脚本 `export` 里） | 显式、可见、可复现 |
| 软件安装器永久改写 | 注册表 | 装一次就固化了 |
| 用 winetricks 装完运行库后的固化配置 | 注册表 | winetricks 自己就写这里 |
| 要用通配符（`*msvcr*`） | 只能环境变量 | 注册表不支持通配符 |

★ **绝对不要两处同时给同一个 DLL 设不同策略**——环境变量优先，你会看到"注册表改了没效果"，然后花半小时查为什么。先 `unset WINEDLLOVERRIDES` 再验证注册表是否生效。

```bash
# 排查"我的注册表 override 不生效"
env | grep WINEDLLOVERRIDES          # 有值 → 环境变量在压注册表
unset WINEDLLOVERRIDES
WINEPREFIX=$HOME/wineprefixes/app WINEDEBUG=+loaddll wine app.exe 2>&1 | grep -i '<dllname>'
```

---

## 4.5 UCRT / `api-ms-win-crt-*` 转发器（★ 第 1 层 VC++ 运行库）

★ **这是所有现代专业软件（AutoCAD / Origin / CATIA / Adobe）最先该排查的一层。** 症状往往不是"报缺 DLL"，而是**启动卡死或内存线性暴涨直到 OOM**，非常容易被误诊成图形栈问题。

**典型判据**（三条同时成立基本可确诊）：

```bash
# 1) 同一个 DLL 被加载超过 1 次（正常只加载一次）——★ 最强的判据
WINEPREFIX=$HOME/wineprefixes/app WINEDEBUG=+loaddll wine app.exe 2>app.log
grep -oE 'Loaded L"[^"]+"' app.log | sort | uniq -c | sort -rn | head -20
#   出现次数 > 1 的就是嫌疑犯

# 2) import_dll 错误数量巨大
grep -c 'err:module:import_dll' app.log        # 正常应为 0

# 3) RSS 按固定速率线性增长（每次采样增量都接近正值）直到被 OOM killer 杀死
while :; do ps -o rss= -C app.exe | tr -d ' '; sleep 2; done
```

★ 注意第 3 条的判读：**增量稳定为正且数值接近 → 线性泄漏（某个子系统反复初始化）**；增量有正有负、整体缓慢增长 → 正常缓存增长；某一次突然 +2000MB → 一次性大分配（可能是正常加载大模型/大文件）。

### 4.5.1 根因：Wine 的 ntdll 不含 API set 映射

Wine 自带的 `ntdll.dll` **不含 `api-ms-win-crt-*` / `api-ms-win-core-*` 这些 API set 转发器的映射**：

```bash
strings "$(dirname "$(readlink -f "$(command -v wine)")")/../lib/wine/x86_64-windows/ntdll.dll" \
  | grep -c 'api-ms-win-crt'
# 期望：0  ← 0 次命中，说明 Wine 自己不提供这些转发器
```

部分定制 Wine（如 **Neutron**）还会把 `ucrtbase.dll` 换成**精简版**，进一步减少可用的转发器。

而**微软真品 VC++ 运行库恰恰强依赖这些转发器**：

| DLL | 需要的转发器 |
|---|---|
| `msvcp140.dll` | `VCRUNTIME140.dll` + **12 个** `api-ms-win-crt-*` |
| `vcruntime140.dll` | **5 个** `api-ms-win-crt-*` |

### 4.5.2 缺失时的级联失败链

```
api-ms-win-crt-* 转发器缺失
  → vcruntime140.dll 加载失败
    → MSVCP140.dll 加载失败
      → 依赖它们的业务 DLL 全部级联失败
        → 程序反复重试加载（每次都重新分配、不释放）
          → 内存线性暴涨，直到被 OOM killer 杀死
```

★ **关键判据**：`WINEDEBUG=+loaddll` 下**同一个 DLL 被加载超过 1 次**（正常只加载一次），且 `err:module:import_dll` 错误数量巨大（排查命令见 §4.5 开头的三条判据）。

### 4.5.3 修复方式

**从微软官方 `vc_redist` 的 `a10` cab 里提取转发器，装进 prefix，并在注册表 `DllOverrides` 设 `native,builtin`。**

**完整可执行步骤：**

```bash
# 1) 拿微软官方 redist（https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist）
#    需要 vc_redist.x64.exe 与 vc_redist.x86.exe 两个
mkdir -p /tmp/vcfix && cd /tmp/vcfix

# 2) 用 7z 剥出 cab
7z x vc_redist.x64.exe -o x64_raw
7z x vc_redist.x86.exe -o x86_raw

# 3) 找到并解开 a10 cab（api-ms-win-* 转发器 + VC++ DLL 都在这个 cab 里）
find . -name 'a10*' -o -name '*.cab'
7z x x64_raw/a10 -o x64_dll
7z x x86_raw/a10 -o x86_dll

# 4) ★ cab 内文件名用下划线，必须改回连字符名，否则 Windows API set 解析不到
#    api_ms_win_crt_X_l1_1_0.dll → api-ms-win-crt-X-l1-1-0.dll
cd x64_dll && for f in api_ms_win_*.dll; do
  new="$(echo "$f" | tr '_' '-')"
  [ "$f" != "$new" ] && mv -v "$f" "$new"
done
cd ../x86_dll && for f in api_ms_win_*.dll; do
  new="$(echo "$f" | tr '_' '-')"
  [ "$f" != "$new" ] && mv -v "$f" "$new"
done

# 5) 拷进 prefix：x64 进 system32，x86 进 syswow64
PFX="$HOME/wineprefixes/app"
cp /tmp/vcfix/x64_dll/*.dll "$PFX/drive_c/windows/system32/"
cp /tmp/vcfix/x86_dll/*.dll "$PFX/drive_c/windows/syswow64/"

# 6) 用注册表语法设 native,builtin（★ 环境变量里写 native,builtin 无效，见 §4.1）
for dll in vcruntime140 msvcp140 ucrtbase mfc140u; do
  WINEPREFIX=$PFX wine reg add 'HKCU\Software\Wine\DllOverrides' \
    /v "$dll" /t REG_SZ /d 'native,builtin' /f
done
# api-ms-win-* 系列按需逐个加 native,builtin

# 7) 验证：import_dll 错误数应降到 0
WINEPREFIX=$PFX WINEDEBUG=+loaddll wine app.exe 2>app.log
grep -c 'err:module:import_dll' app.log        # 期望：0
```

★ **ext4 大小写敏感的额外坑**：从 Windows 搬过来的目录里，程序可能按**大写**名字找 DLL（`VCRUNTIME140.dll`），而你装进去的是小写名。补一层**硬链接**（不占额外空间、内容永远一致）：

```bash
for dir in "$PFX/drive_c/windows/system32" "$PFX/drive_c/windows/syswow64"; do
  cd "$dir" || continue
  for lower in vcruntime140 msvcp140 msvcp140_1 msvcp140_2 vcruntime140_1 \
               vcruntime140_threads concrt140 mfc140u mfc140 mfc140chs \
               ucrtbase msvcr100 msvcp100 mfc100u; do
    up="$(echo "$lower" | tr '[:lower:]' '[:upper:]').dll"
    if [ -f "$lower.dll" ] && [ ! -e "$up" ]; then ln -v "$lower.dll" "$up"; fi
  done
done
```

**自动化脚本见本 skill 的 `scripts/install-ucrt-fwd.sh`（可重复、可校验，推荐优先用）。**

★ **不要用环境变量写 `vcruntime140=n`**——强制 native 之后失去 builtin 兜底，只要有一个转发器不到位就直接硬失败，连"重试"的机会都没有，反而死得更早（【本项目实测】模块数比完全不修还少）。

### 4.5.4 依据

- 【AppDB】Wine Bug 39437：https://bugs.winehq.org/show_bug.cgi?id=39437
- 【AppDB】Wine Bug 40905：https://bugs.winehq.org/show_bug.cgi?id=40905
- 【社区】**winetricks 的 `vcrun2015` verb 就是同一实现**——本 skill 把它做成了可重复、可校验的脚本（`scripts/install-ucrt-fwd.sh`）。

---

## 5. 图形栈

专业软件（CAD/建模/图像）渲染路径不对，表现是「界面能开但视口全黑/花屏」「缩放时卡到无法操作」「一开 3D 视图就崩」。

### 5.1 显示后端：X11 vs Wayland

【官方】Wine 9.x 起实验性支持 Wayland 驱动（`winewayland.drv`），默认仍是 X11。

```bash
# 查看当前用的是哪个驱动
WINEDEBUG=+x11drv wine app.exe 2>&1 | grep -iE 'x11drv|wayland|drv' | head
# 通道名以 WINEDEBUG=+help 输出为准（winex11 不是有效通道名）

# 显式选择（winex11 需系统有 X server，wayland 需 Wine ≥ 9 且 compospositor 支持）
# 在 X11 会话下（最稳，专业软件首选）
export DISPLAY=:0
wine app.exe

# 在 Wayland 会话下
# 方式 A：走 XWayland（兼容性最好）
export GDK_BACKEND=x11
wine app.exe
# 方式 B：原生 Wayland 驱动（实验性，由 Wine 构建决定）
# 注意 winewayland.drv 是 PE DLL，不能当程序执行；用 WINE_DRV 或 unset DISPLAY 触发
unset DISPLAY; wine app.exe            # DISPLAY 缺失时 Wine 选 Wayland 驱动
# 若退化为 X11 或报错，说明该构建未启用 winewayland
```

★ 判据：**如果程序在 X11 下正常、在 Wayland 下崩，回退 X11。** 专业软件（尤其带 OpenGL 视口和多重窗口的）目前 X11 兼容性好得多。查当前会话类型：

```bash
echo "XDG_SESSION_TYPE=$XDG_SESSION_TYPE"   # x11 或 wayland
echo "WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-<unset>}"
echo "DISPLAY=${DISPLAY:-<unset>}"
```

### 5.2 三档渲染器与 `WINE_D3D_CONFIG`

Wine 的 wined3d（D3D → OpenGL/Vulkan）渲染路径由**注册表**配置，`WINE_D3D_CONFIG` 环境变量是**等价的临时覆盖**。

【官方】man wine 的 `WINE_D3D_CONFIG` 语法：`key=value,key=value`，键包括 `renderer`、`shader_backend`、`orm` 等。

```bash
# 有效 renderer 取值（Wine 11.23 wined3d 实测；无 gdi 档）
#   opengl  → wined3d 走 OpenGL（兼容性最好，速度一般）
#   vulkan  → wined3d 走 Vulkan（需要 Vulkan 驱动 + ICD，较快）
#   no3d    → 完全不初始化 3D（最"稳"的应急档；D3D 功能大量缺失）

# 用环境变量（临时试验）
export WINE_D3D_CONFIG="renderer=vulkan"
export WINE_D3D_CONFIG="renderer=opengl"
export WINE_D3D_CONFIG="renderer=no3d"
```

**环境变量与注册表的关系**：★ `WINE_D3D_CONFIG` 只在进程内生效，**不写进 prefix**；注册表项写在 `HKCU\Software\Wine\Direct3D`，是持久的。**环境变量优先于注册表。** 两边设了不一致的值时，环境变量赢。

```bash
# 持久化到 prefix（注册表，值名如 renderer / shader_backend）
WINEPREFIX=$HOME/wineprefixes/app wine reg add 'HKCU\Software\Wine\Direct3D' \
  /v renderer /t REG_SZ /d 'vulkan' /f

WINEPREFIX=$HOME/wineprefixes/app wine reg query 'HKCU\Software\Wine\Direct3D'
```

常见组合：

```bash
# 组合 1：Vulkan 渲染 + GLSL 着色器（性能优先，需要 Vulkan 驱动可用）
export WINE_D3D_CONFIG="renderer=vulkan,shader_backend=glsl"
# 组合 2：OpenGL + GLSL（兼容性优先）
export WINE_D3D_CONFIG="renderer=opengl,shader_backend=glsl"
# 组合 3：no3d（界面能出、3D 不要求时的应急档）
export WINE_D3D_CONFIG="renderer=no3d"
```

### 5.3 DXVK / VKD3D 依赖 Vulkan 驱动

- **DXVK** = Direct3D 9/10/11 → Vulkan
- **VKD3D-Proton / VKD3D** = Direct3D 12 → Vulkan

★ **它们都直接依赖宿主机的 Vulkan 驱动**。Vulkan 不可用 → DXVK 完全起不来，程序会黑屏或报 `DXVK: No Vulkan instance found`。所以装 DXVK 之前**必须先确认 Vulkan 可用**。

```bash
# 1) 检查 Vulkan 是否可用（★ 这一步不做，装 DXVK 一定失败）
vulkaninfo --summary 2>&1 | head -30
# 关注：deviceName / driverName / deviceType
# 若报 "ERROR: [Loader Message] Code 0 : loader_scanned_icd_add: ..."
# 或 "No devices" → Vulkan ICD 未安装/未配置

# 2) 检查 OpenGL
glxinfo | grep -i "OpenGL renderer"
glxinfo | grep -i "OpenGL version"
```

**★ 落到 llvmpipe 软件渲染的识别（这是最常见的"能跑但慢到不可用"根因）：**

```bash
# OpenGL 侧
glxinfo | grep -i "OpenGL renderer"
# 输出含 "llvmpipe" → 软件渲染（没有硬件加速）
# 输出含 NVIDIA / AMD / Intel / Mesa 的真实 GPU 名 → 硬件加速

# Vulkan 侧
vulkaninfo --summary 2>&1 | grep -iE 'deviceName|deviceType|driverName'
# deviceType = PHYSICAL_DEVICE_TYPE_CPU 或 deviceName 含 llvmpipe/lavapipe → 软件渲染
# deviceType = DISCRETE_GPU / INTEGRATED_GPU → 硬件加速
```

**处置：**

```bash
# 确认硬件驱动装了（NVIDIA 示例）
nvidia-smi
# 确认 Mesa 已装（Intel/AMD）
glxinfo | grep -i "OpenGL vendor"

# 强制指定显卡（多 GPU 时）
export DXVK_FILTER_DEVICE_NAME="NVIDIA GeForce RTX 3060"   # 按 vulkaninfo 输出填
# 或者按 PCI ID
export DXVK_FILTER_DEVICE_ID="10de:2504"

# 装 DXVK（两种方式）
# 方式 A：winetricks（自动下载并装进 prefix）
WINEPREFIX=$HOME/wineprefixes/app winetricks -q dxvk
# 方式 B：发行版包（把 dll 拷进 prefix 的 system32/syswow64）
# Arch: sudo pacman -S dxvk
# Debian/Ubuntu: sudo apt install dxvk
# 然后在 prefix 里设 override
WINEPREFIX=$HOME/wineprefixes/app wine reg add 'HKCU\Software\Wine\DllOverrides' \
  /v d3d11 /t REG_SZ /d 'native' /f
WINEPREFIX=$HOME/wineprefixes/app wine reg add 'HKCU\Software\Wine\DllOverrides' \
  /v dxgi /t REG_SZ /d 'native' /f
```

★ **别混着来：** 装了 DXVK 之后，就不要再把 `d3d11` 设成 `builtin`（那会把 DXVK 顶掉，退回 wined3d）。同时 `WINE_D3D_CONFIG` 的 `renderer` 对 DXVK 无效——DXVK 不走 wined3d。两者是**互斥**的两条 D3D 实现路径。

---

## 6. 社区工具

### 6.1 各工具解决什么问题

| 工具 | 解决的核心问题 | 不解决什么 | 适合谁 |
|---|---|---|---|
| **winetricks** | 把「装运行库/字体/改设置」这些重复劳动脚本化 | 不管 prefix 生命周期、不管启动配置 | 所有人；基础工具 |
| **Bottles** | prefix 的 GUI 生命周期管理：创建/克隆/快照/环境模板（gaming/software） | 对无头/服务器场景不友好 | 桌面用户、要管理多个 prefix |
| **Lutris** | 游戏安装脚本生态 + 一键配置（含 Wine 版本管理） | 面向游戏；专业软件脚本少 | 游戏为主，偶有专业软件 |
| **PlayOnLinux** | 早期的一键安装脚本集（多 Wine 版本共存） | 维护活跃度低，脚本多已过期 | 不推荐新项目用 |
| **Protontricks** | 对 **Proton/Steam** prefix 做 winetricks 式调整（Steam 游戏的 compatdata 目录） | 只对 Steam/Proton prefix 有意义 | Steam 生态 |
| **q4wine** | Wine 的 Qt GUI 前端：prefix 管理、挂载 ISO、进程监控 | 同样偏桌面 | KDE 用户 |

### 6.2 选型顺序（★ 按此顺序考虑，别跳）

1. **先评估是否真需要 GUI。** 自动化/可复现场景下，**纯命令行 + 自己的启动脚本** 是最佳解：版本可控、可进 git、可在无头机器跑。GUI 工具的配置文件往往难以版本化。
2. **需要跑 .exe 安装器、装运行库** → `winetricks`（必装，绕不开）。
3. **要管理多个 prefix 且偏好图形界面** → **Bottles**（比 PlayOnLinux 维护好、有快照）。
4. **主要是游戏** → **Lutris**；Steam 游戏 → **Protontricks**。
5. **PlayOnLinux / q4wine** → 只在已有存量配置时沿用，**新项目不建议**（PlayOnLinux 脚本大量失效）。

### 6.3 命令行基线（推荐做法）

```bash
# 目录约定
#   ~/wineprefixes/<app>/          prefix 本体
#   ~/wineprefixes/<app>/.winecfg  记录配置
#   ~/opt/wine/<version>/          固定的 Wine 构建
#   ~/bin/<app>.sh                 启动脚本

# 启动脚本骨架（★ 注意：写 set -uo pipefail，不要写 set -euo pipefail）
#   原因：set -e 下 pgrep / grep 等"探测类"命令在无匹配时返回 1，会让脚本静默退出，
#   表现为"应用打不开且无任何日志"，极难定位。
#   修法：给探测类命令加保护，如 `pgrep -f app.exe || true`，或干脆不写 set -e。
#   排查：bash -x ~/bin/app.sh 2>&1 | tail -30 —— 追踪戛然而止的那一行就是凶手。
cat > ~/bin/app.sh <<'EOF'
#!/usr/bin/env bash
export WINEPREFIX="$HOME/wineprefixes/app"
export WINEARCH=win64
export WINEDLLOVERRIDES="comdlg32,shell32=n,b"
export WINE_D3D_CONFIG="renderer=vulkan"
export LANG=zh_CN.UTF-8
export LC_ALL=zh_CN.UTF-8
exec wine "C:\\Program Files\\Vendor\\App\\app.exe" "$@"
EOF
chmod +x ~/bin/app.sh
```

---

## 7. 安全边界

★ ★ **【官方】Wine 官方明确声明：Wine 不是安全沙箱。** prefix 内的 Windows 程序默认可以通过 `Z:` 盘访问**整个宿主文件系统**（`Z:` 映射到 `/`）。**绝对不能把 prefix 当作安全边界。**

### 7.1 风险清单

1. **Z: 盘暴露根文件系统**：`Z:\etc\passwd`、`Z:\home\<user>\.ssh\id_rsa` 在 Windows 程序里就是普通文件。恶意/被劫持的安装器可以直接读走。
2. **Wine 程序以你的普通用户身份运行**：它能做的宿主操作 = 你能做的。写 `~/.bashrc`、写 systemd user unit、读 SSH 密钥都没问题。
3. **安装器会改宿主配置**：很多 Windows 安装器会「顺手」创建开始菜单/注册表项，部分会尝试写宿主路径。
4. **licensing / DRM 组件**（专业软件常见）常带反调试/完整性校验，行为难以预测。
5. **Crack / 破解补丁**：这类工具本身就是高风险代码，Wine 没有隔离能力。

### 7.2 实际可用的缓解措施（★ 都不是沙盒，只是降低暴露面）

```bash
# 措施 1：删掉/改名 Z: 盘符号链接（缩小暴露面，但程序可能因此找不到文件）
ls -l "$WINEPREFIX/dosdevices/"
#   lrwxrwxrwx ... c: -> ../drive_c
#   lrwxrwxrwx ... z: -> /
rm "$WINEPREFIX/dosdevices/z:"
#   ★ 副作用：安装器/程序无法通过 Z: 访问宿主路径，很多安装器会失败
#   折中：把 z: 指向一个空目录
mkdir -p "$WINEPREFIX/hostshare"
rm "$WINEPREFIX/dosdevices/z:" && ln -s "$WINEPREFIX/hostshare" "$WINEPREFIX/dosdevices/z:"

# 措施 2：只为应用准备数据目录，通过 D: 单独挂
mkdir -p "$HOME/appdata"
ln -s "$HOME/appdata" "$WINEPREFIX/dosdevices/d:"

# 措施 3：专用低权限用户运行（比在原用户下跑强得多）
sudo useradd -m -s /bin/bash wineuser
sudo chown -R wineuser:wineuser "$HOME/wineprefixes/app"
sudo -u wineuser env WINEPREFIX=/home/wineuser/wineprefixes/app wine app.exe
#   ★ 注意：wineuser 需要能访问 X 显示（xhost / Xauthority）

# 措施 4：容器化（真正的隔离边界，但专业软件常因 GPU/许可失败）
#   容器只给必要目录的 bind mount，不给 / 也不给 /home
podman run --rm -it \
  -v "$HOME/wineprefixes/app:/wineprefix:Z" \
  -v "$HOME/appdata:/data:ro" \
  -e WINEPREFIX=/wineprefix \
  -e DISPLAY="$DISPLAY" \
  --network=none \
  fedora:40 bash -c 'dnf install -y wine && wine /data/app.exe'

# 措施 5：网络隔离（防止激活/遥测外联）
unshare -n -- bash -c 'WINEPREFIX=... wine app.exe'
#   ★ 会导致需要联网的许可校验失败，只适合离线软件
```

### 7.3 明确的行为准则

★ **必须遵守：**

- **不要在存放敏感凭据（SSH 私钥、云凭据、浏览器 cookie）的用户账号下，运行来源不可信的 Windows 程序。**
- **不要把「从网上下载的破解补丁 / 未知安装器」装进你日常使用的 prefix。** 用独立 prefix + 独立用户。
- **不要指望 `WINEDLLOVERRIDES`、注册表权限设置、`Z:` 删除 能构成安全边界。** 它们只影响 Wine 内部的 DLL 解析，宿主文件访问不受其约束。
- **不要把 Wine prefix 当作"隔离环境"来运行不可信代码**——这是被明确否定的用法。

★ **可以做的：**

- 从厂商官网下载官方安装器，校验哈希（`sha256sum`）后再装。
- 为不可信程序使用**专用用户 + 独立 prefix + 容器**的组合。
- 定期审计 prefix 里被修改过的启动项：`ls -la "$WINEPREFIX/drive_c/ProgramData/Microsoft/Windows/Start Menu/Programs/Startup/"`。

---

## 附：快速检查清单

```bash
# 0. 版本与构建
wine --version

# 1. prefix 架构与年龄
grep '#arch' "$WINEPREFIX/system.reg" || echo "老 prefix（无 #arch），建议重建"

# 2. override 是否被环境变量压制
env | grep -E 'WINEDLLOVERRIDES|WINE_D3D_CONFIG|WINEPREFIX|WINEARCH'

# 3. 注册表里的 override
WINEPREFIX=$WINEPREFIX wine reg query 'HKCU\Software\Wine\DllOverrides'

# 4. 图形能力
echo "XDG_SESSION_TYPE=$XDG_SESSION_TYPE"
vulkaninfo --summary 2>&1 | grep -iE 'deviceName|deviceType' || echo "Vulkan 不可用"
glxinfo | grep -i "OpenGL renderer"

# 5. 装了什么运行库
WINEPREFIX=$WINEPREFIX winetricks list-installed

# 6. Z: 暴露面
ls -l "$WINEPREFIX/dosdevices/"
```

---

**信息来源类别说明：**
【官方】man wine https://manpages.debian.org/testing/wine/wine.1.en.html 、WineHQ Wiki https://wiki.winehq.org/Known_Issues 、Wine-Staging https://wiki.winehq.org/Wine-Staging
【社区】ArchWiki 中文 https://wiki.archlinuxcn.org/zh-cn/Wine 以及本项目实测经验
