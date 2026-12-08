# 安装包预检与依赖分析

> 本文档解释 `analyze-installer.sh` 的输出，以及如何把报告结论转成安装决策。
> 脚本本体：`scripts/analyze-installer.sh`；工作流位置：`SKILL.md` 阶段 0 第 0 步。

## 目录

- [1. 为什么要预检](#1-为什么要预检)
- [2. 脚本怎么工作](#2-脚本怎么工作)
- [3. 报告逐节解读](#3-报告逐节解读)
- [4. 依赖分类 → 处置动作对照](#4-依赖分类--处置动作对照)
- [5. 安装器类型与解包工具](#5-安装器类型与解包工具)
- [6. 预检做不到什么](#6-预检做不到什么)
- [7. 手工补充分析的办法](#7-手工补充分析的办法)

---

## 1. 为什么要预检

专业软件在 Wine 下失败，**绝大多数不是"装不上"，而是装完后在某一层缺东西**：

| 缺失 | 症状 | 预检能否发现 |
|---|---|---|
| UCRT 转发器 | 启动即 OOM，`import_dll` 刷屏 | ✅ 导入表直接列 `api-ms-win-crt-*` |
| VC++ 运行库 | DLL not found，级联失败 | ✅ 导入表列 `vcruntime140`/`msvcp140` |
| .NET | 启动即退，`mscoree` 报错 | ✅ 导入 `mscoree` 或含 CLR 头 |
| IE/MSHTML | 起始页/登录白框 | ✅ 导入 `mshtml`/`urlmon` |
| 加密狗驱动 | 结构上无解 | ✅ 导入 `hasp`/`sentinel`/`rockey` |
| 32 位程序 | WoW64 访问违例 | ✅ PE 头架构 |
| 安装器本身需 .NET | 安装到一半失败 | ✅ 分析安装器自身 |

**这些信息全在 PE 导入表里**，`objdump -p` 就能读。装之前看一眼，比装完逐个试快得多。

**收益量化**：本项目 Origin 2025b 的 OOM 根因（`vcruntime140` 缺 `api-ms-win-crt-*` 转发器）在预检报告里会直接显示为"高 · 第 1 层：UCRT 转发器"，装之前就能预装转发器，避免十几秒被 OOM 杀的那一轮试错。

---

## 2. 脚本怎么工作

```
识别类型 → 解包 → 找主 PE → 读导入表 → 分类 → 映射五层关卡 → 出报告
```

1. **识别类型**：`file` 的 magic 优先，扩展名兜底。能认出 MSI、NSIS、Inno Setup、InstallShield、7z SFX、ISO、裸 PE。
2. **解包**：按类型选工具，缺工具则降级并给出安装命令。**解包失败且包本身是 PE 时，退化为分析安装器自身**——仍能拿到它的运行库需求。
3. **找主 PE**：与包同名的 exe > 最大的 exe（排除 `setup.exe`/`unins*.exe`）。
4. **读导入表**：`objdump -p` 提取 `DLL Name:`，只分析最大的 60 个 PE（避免几万文件跑太久）。
5. **分类**：按 DLL 名正则归到 12 个类别。
6. **映射**：类别 → 五层关卡 → 风险等级 + 建议动作。

**安全边界**：只读安装包、只写临时目录和报告。**不执行安装器、不碰 prefix**。

---

## 3. 报告逐节解读

### 1. 基本信息

| 字段 | 怎么用 |
|---|---|
| `类型` | 决定解包工具与安装策略。MSI 可用 `msiexec` 静默安装；NSIS 可用 `/S` |
| `主程序架构` | **32 位 → 优先 win32 prefix**；64 位 → win64 |
| `解包` | 失败时看"分析备注"，通常缺工具 |
| `分析 PE 数` | 0 表示拿不到导入表，报告结论可信度低 |
| `.NET` | 是 → 必须 `winetricks dotnet48` |

### 2. 依赖分类

每行是一个类别和它命中的 DLL。**重点看有没有出现在"高/极高"风险类别里**。

注意：这里列的是**导入表声明的直接依赖**，不含延迟加载（delay-load）和运行时 `LoadLibrary` 动态加载的 DLL。后者预检看不到，只能靠实际运行时的 `+loaddll` 日志（`diag-dll-load.sh`）。

### 3. 风险预判

最有用的一节。按等级降序：

| 等级 | 含义 | 行动 |
|---|---|---|
| **极高** | 结构上通常无解（硬件加密狗、内核驱动） | 先和用户确认是否有替代方案（网络许可、虚拟机）再动手 |
| **高** | 几乎肯定要额外步骤，不处理必失败 | 装之前就预装，别等失败 |
| **中** | 可能出问题，取决于具体版本 | 准备好绕法，出问题再上 |
| **低** | 一般自带或被 Wine 覆盖 | 可忽略 |

### 4. 建议的安装顺序

脚本按风险表生成的步骤。**`WINEARCH` 已根据架构自动填好**。

第 1 步里的 `wineboot -u` 带注释"仅标准 Wine；定制 Wine 禁止"——遵循它。

### 5. 分析备注

解包失败原因、退化路径说明。**如果这里说"未解包"，第 2/3 节的结论只代表安装器自身，不代表软件本体**。

### 附：原始导入表

去重后的完整 DLL 列表，前 80 个。分类正则没覆盖到的 DLL 在这里人工找。

---

## 4. 依赖分类 → 处置动作对照

| 分类 | 层 | 处置 |
|---|---|---|
| **UCRT 转发器**（`api-ms-win-crt-*`） | 1 | `scripts/install-ucrt-fwd.sh --prefix <P>` |
| **VC++ 运行库**（`vcruntime140`/`msvcp140`） | 1 | 确认有微软真品；`scripts/fix-dll-case.sh --apply` 补大写名 |
| **MFC / ATL**（`mfc140u`） | 1 | `winetricks vcrun2022`，或从 vc_redist 提取 |
| **.NET**（`mscoree`） | 1 | `winetricks dotnet48`（装时关闭所有 Wine 进程）；`WINEDLLOVERRIDES` 加 `mscoree=n` |
| **IE / MSHTML**（`mshtml`/`urlmon`） | 3/4 | 命令行直接开文档绕过起始页；登录 URL 交系统浏览器；`mshtml=b` |
| **DirectX / D3D**（`d3d11`/`dxgi`） | 2 | `vulkaninfo` 确认；需要时装 dxvk；专业 CAD 可能自带 ANGLE 不走 DXVK |
| **DirectWrite/DComp**（`dwrite`/`dcomp`） | 2 | 定制 Wine 的 patched natives 不能丢：**禁止 `wineboot -u`** |
| **OpenGL**（`opengl32`） | 2 | 不设 `MESA_LOADER_DRIVER_OVERRIDE`；确认不是 llvmpipe |
| **GDI / 图像**（`gdiplus`/`msimg32`） | 2 | 老软件可能需要 `winetricks gdiplus` |
| **音频**（`xaudio`/`dmusic`） | 2 | DirectMusic 在 Wine 下 very incomplete；无声可接受则忽略 |
| **Qt 框架** | 1 | 一般自带 DLL，风险低；注意高 DPI 与字体 |
| **Java 运行时** | 1 | prefix 内装 Windows 版 JRE（Linux JRE 不能被 Wine 程序加载） |
| **Python 运行时** | 1 | 自带则可直接用；缺失会很晚才报错 |
| **加密狗 / 许可驱动** | 5 | **通常无解**。Wine 无内核驱动加载能力。优先谈网络许可或虚拟机 |
| **MSI / 安装引擎** | — | 说明主程序本身是安装器，需要它内部的真实程序 |

---

## 5. 安装器类型与解包工具

| 类型 | 识别特征 | 工具 | 备注 |
|---|---|---|---|
| **MSI** | magic 含 `MSI`/`Windows Installer`；扩展名 `.msi` | `msiextract`（msitools），兜底 `7z`/`cabextract` | `msiextract` 最完整；cabextract 只能拿内嵌 cab |
| **NSIS** | magic 含 `Nullsoft`/`NSIS` | `7z` | NSIS 可 `/S` 静默安装，也可 7z 直接解 |
| **Inno Setup** | magic 含 `Inno Setup` | `innoextract` | 首选 `innoextract`，比 7z 完整 |
| **InstallShield** | magic 含 `InstallShield` | `7z` | 部分版本加密，解不出属正常 |
| **7z SFX** | magic 含 `7-zip`/`self-extracting` | `7z` 或 `bsdtar` | 自解压 exe |
| **ISO** | magic 含 `ISO 9660`/`UDF` | `7z` | 光盘镜像，通常是安装介质 |
| **MSIX/APPX** | 扩展名 `.msix`/`.appx` | `7z` | **Wine 对 MSIX 支持很差**，遇到基本劝退 |
| **裸 PE** | magic 含 `PE32` | 分析自身 | 无内部文件可解，只看安装器依赖 |

**安装命令**：

```bash
# Debian/Ubuntu
sudo apt install msitools innoextract p7zip-full cabextract
# Fedora
sudo dnf install msitools innoextract p7zip cabextract
```

---

## 6. 预检做不到什么

必须诚实说明边界：

- **看不到延迟加载与动态加载**。只解析导入表（import table），`LoadLibrary` 在运行时才加载的 DLL 看不到。这类依赖只能靠 `diag-dll-load.sh` 在实际启动时抓。
- **看不到安装器运行时行为**。解包只拿到文件，不知道安装脚本会做什么（写哪些注册表、装哪些服务、检查什么前置条件）。
- **看不到许可与授权机制**。加密狗 DLL 能看出来，但它是否真的被调用、能否绕过，静态分析判断不了。
- **看不到图形需求**。需要什么 OpenGL/D3D 版本、是否要硬件加速，导入表不体现。
- **加壳/加密包解不出**。此时只能分析安装器自身，结论覆盖面大幅缩小。
- **不解包就不知道文件结构**。`drive_c` 路径、依赖的第三方运行库目录，都要解包后才看得到。

**结论**：预检把"必然踩的坑"提前暴露，但不替代实际验证。**报告说"低风险"不等于一定能跑**。

---

## 7. 手工补充分析的办法

预检之后如果还想深挖：

```bash
# 1. 保留解包目录，自己翻
scripts/analyze-installer.sh --file setup.exe --keep

# 2. 看某个 DLL 的完整依赖树
objdump -p <file.dll> | grep -E 'DLL Name|Image Version|Subsystem'

# 3. 判断是不是 .NET
strings <file.exe> | grep -E 'mscoree|BSJB|\.NET Framework'

# 4. 看 PE 架构与最低系统版本
file <file.exe>
objdump -p <file.exe> | grep -E 'MajorOperatingSystemVersion|Subsystem'

# 5. 找加密狗/许可相关文件
find <解包目录> -iname '*hasp*' -o -iname '*sentinel*' -o -iname '*rockey*' -o -iname '*flexlm*'

# 6. 看安装器里的注册表操作（NSIS/Inno 可解出脚本）
find <解包目录> -iname '*.nsi' -o -iname '*.iss'
```

**判定"能不能跑"的经验法则**：

| 观察 | 判断 |
|---|---|
| 导入 `hasp`/`sentinel`/`rockey`/`wibu` | 大概率无解 |
| 导入 `mscoree` 且是 2020 年后的大软件 | .NET 版本可能过新，先查 dotnet 支持矩阵 |
| 只有 `kernel32`/`user32`/`gdi32`/`shell32` | 极可能开箱可用 |
| 有 `api-ms-win-crt-*` + `vcruntime140` | 必做转发器（就是本项目那个坑） |
| 有 `mshtml`/`urlmon` | 登录/起始页必白框，提前准备绕过方案 |
| MSIX/APPX 格式 | Wine 支持差，优先找传统安装包版本 |

---

## 相关文档

- 工作流入口：`SKILL.md` 阶段 0
- 依赖缺失的修复：`methodology.md` §4.5（UCRT）、§3（winetricks）
- 实际运行的依赖验证：`diagnostics.md` §6、§7
- 版本兼容性：`compatibility.md`
