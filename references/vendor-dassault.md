# 厂商专项参考：Dassault Systèmes（达索 / CATIA）

> 适用范围：CATIA V4（历史 UNIX 版）、CATIA V5（含 V5R19、V5-6R2020/R2023/R2026 系列）、3DEXPERIENCE CATIA。
> 来源标记约定：【官方】厂商/百科/权威站点；【AppDB】WineHQ AppDB 与 Bugzilla；【社区】论坛/第三方；【本项目实测】本项目实战经验。

> ★ **关于 SolidWorks：本文档主体是 CATIA V4/V5/3DEXPERIENCE 的实测与社区资料，SolidWorks 未包含在内。**
> 本文给出的**产品专属 workaround**（如下文 CATIA 的 `ClientSideGraphics=N`、Windows ME 降级、句柄数上限等）**不可套用到 SolidWorks**——它们的根因与 CATIA 的实现细节绑定，套用可能引入新的故障。
> SolidWorks 只可复用本文的**跨软件通用项**：虚拟桌面（§5.1、§5.2）、UCRT 三件套（§5.5）、DLL 大小写（§5.6）、Wayland app_id。
> **SolidWorks 的专属结论必须回 AppDB / Bugzilla 现查**，不要从本文推断。

---

## 1. 官方立场

### 1.1 CATIA V4 的 UNIX 历史

- CATIA V4 **曾有原生 UNIX 版**，自 **1996 年**起支持 **AIX / IRIX / SunOS / HP-UX**。
  - 【社区】https://zh.wikipedia.org/wiki/CATIA
- **2008 年 V6 发布时，达索停止了对 V4 UNIX 的支持。**

### 1.2 CATIA V5 的架构

- V5 于 **1998 年重写**，架构面向 **Windows NT 与 UNIX**。
  - 【社区】https://www.edgepedia.org/zh/catia

### 1.3 当前产品线

- 现代 **V5-6** 最终版本为 **V5-6R2023 / R2026** 系列。
- 达索自 **2024 年 4 月**起**终止 V5 全新永久许可证销售**，主推 **3DEXPERIENCE CATIA**（云 / 平台化）。
  - ★ **此条缺少可核验来源，【需自行核实官网公告】**——本条未标注【官方】或【社区】出处，属待验证信息，**不要当作事实直接引用**。请以达索官网 / 授权经销商的最新公告为准。

### 1.4 关键澄清

> **桌面 CATIA 没有 Linux 原生版。UNIX 历史版不等同 Linux 版。**

即：V4 的 AIX / IRIX / SunOS / HP-UX 版是**专有 UNIX 工作站**版本，与今天的 x86-64 Linux 无关，不能拿来论证"CATIA 支持 Linux"。

### 1.5 Wine 支持承诺

达索**没有针对 Wine 的任何兼容承诺**。V5 之后的许可体系（FlexNet / DSLS 许可服务器）与联网登录进一步提高了在 Wine 上跑通的难度。

---

## 2. AppDB 评级现状

### 2.1 CATIA V5R19 — Silver

【AppDB】https://appdb.winehq.org/objectManager.php?sClass=version&iId=16156

| 项 | 内容 |
|---|---|
| 评级 | **Silver** |
| 测试用 Wine | **6.0.1** |
| 维护者 | **无** |
| 功能 | **零件 / 装配功能可用** |
| 3D | **NVIDIA Quadro 上 3D 加速良好** |
| 历史评级 | 老测试 **Wine 1.3.13 / 1.1.35 为 Gold** |

### 2.2 CATIA V5-6R2020 — Gold

【AppDB】https://appdb.winehq.org/objectManager.php?iId=42623&sClass=version

| 项 | 内容 |
|---|---|
| 评级 | **Gold** |
| 测试用 Wine | **10.15-staging** |
| 发行版 | **Fedora 42** |
| 测试者 | **surfYeti**（2025-10-06） |
| 场景 | **大学许可服务器** |
| 功能 | **Part Design / Assembly 可用** |
| 另一条记录 | **Fedora 41 / Wine 10.4 为 Platinum** |

> **这是目前最值得参考的现代 CATIA 成功案例**：Wine 10.15-staging + Fedora 42 + 大学许可服务器。

### 2.3 评级小结

| 版本 | 评级 | Wine 版本 | 维护者 |
|---|---|---|---|
| V5R19 | Silver（老测试 Gold） | 6.0.1（老：1.3.13 / 1.1.35） | 无 |
| V5-6R2020 | Gold（另一条 Platinum） | 10.15-staging（另一条 10.4） | surfYeti（测试者） |

### 2.4 CrossOver 交叉验证

【社区】https://www.codeweavers.com/compatibility/crossover/catia-5

- 仅有 **"Catia 5"** 一个条目
- 最后更新：**2008-05-06**
- **无有效评级**

**结论：CrossOver 对 CATIA 没有实质支持。** 商业兼容层在这里帮不上忙。

---

## 3. 已知 workaround

### 3.1 文件句柄不足导致启动挂起（最常见的坑）

【社区】HOWTO 作者 **NSLW**，源自 **Dan Kegel**。

**现象**：V5R19 在 **Wine 1.1.34+** 启动时**挂起**，无报错。

**根因**：Wine 需要的文件句柄数超过默认 ulimit。

**修复 A（临时，推荐先用）**：

```bash
ulimit -n 16384
wine "C:\Program Files\Dassault Systemes\B19\win_b64\code\bin\CNEXT.exe"
```

**修复 B（永久）**：在 `/etc/security/limits.conf` 加一行：

```
username - nofile 16384
```

★ **两点必须注意**：
1. **数值要写 `16384`，与修复 A 的 `ulimit -n 16384` 保持一致。** 根因是句柄数超过默认 ulimit，`3000` 很可能不够（CATIA 安装目录极深、文件极多），写小了等于没修。
2. **不要用 `* - nofile 16384` 影响全局。** `* -` 会对**所有用户**生效，扩大了影响面。建议**只对运行该软件的用户生效**，把 `username` 换成实际用户名（需要多个用户则逐行添加）。

然后**重新登录**（limits.conf 只在登录会话建立时生效）。

```bash
# 验证当前生效值
ulimit -n
```

对应 **Wine Bug 22230**（见 §4.1）。

### 3.2 OpenGL 认证弹窗

**现象**：启动弹窗：

```
no certified opengl library has been found
```

**根因**：CATIA 会**校验 `opengl32.dll` 的 `LegalCopyright` 版本资源**。Wine 返回的是：

```
Copyright ... the Wine project. Not Microsoft
```

CATIA 看到"不是微软"就判定为未认证 OpenGL 库。

**状态**：**Wine Bug 35659 已于 2015-11-17 修复**（commit `b54c3811`）。

【AppDB】https://bugs.winehq.org/show_bug.cgi?id=35659

**修复**：

```bash
# 用较新的 Wine（2015-11 之后的任何版本都含该修复）
wine --version    # 确认 ≥ 1.8 / 或任意现代 Wine
```

**附带说明**：同一 bug 的讨论中指出，**`msdrm.dll` 缺失报错是无害的**，**不需要从各种 dll 站拷贝**。看到 msdrm.dll 缺失的日志可以直接忽略。

### 3.3 渲染空白 / 闪烁（Bug 31710）

【AppDB】Bug 31710。

**现象**：视口出现**灰色矩形 / 闪烁**（R2020 报告）。

**修复**：注册表新建字符串值：

```bash
wine reg add 'HKCU\Software\Wine\X11 Driver' \
  /v ClientSideGraphics /t REG_SZ /d N /f
```

即 `HKCU\Software\Wine\X11 Driver` 下新建字符串 `ClientSideGraphics` = `"N"`。

### 3.4 窗口空白

【AppDB】R19 报告：**把 Wine 的 Windows 版本从 Vista 改为 Windows ME** 可以解决窗口空白问题。

```bash
# winecfg → Applications → Windows Version → Windows ME
# 或命令行
wine reg add 'HKCU\Software\Wine' /v Version /d winme /f
```

> 这是"降级 Windows 版本"类 workaround 的典型例子。老 CAD 软件往往对 Windows 版本敏感。

### 3.5 外部浏览器打不开（Bep 13891）

【AppDB】Bug 13891：`start.exe http://` URL 不工作。

CATIA 里点帮助 / 链接想拉起浏览器时失效。

**修复**：手动用系统浏览器打开：

```bash
xdg-open "https://..."
```

这与 Autodesk / Adobe 的登录问题同类——**IE 控件 / 协议关联在 Wine 下不可靠，一律交给系统浏览器**。

### 3.6 安装阶段注意事项

**避免 Wine 1.1.19 – 1.1.23**：这几个版本存在**安装回归**，不要用。

**R2020 安装时的 VCRedist 报错可忽略**：

```
DSYAdmVC10preq.exe error 50
```

这是 VCRedist100 安装器报错，**不影响主程序运行**。

### 3.7 显卡驱动要求

【社区】**ATI HD3200 需 ≥ 9.6 驱动**；**9.5 或更早版本在保存文件时崩溃**。

```bash
# 检查当前驱动版本
glxinfo | grep -i "opengl renderer\|opengl version"
```

---

## 4. 典型 bug 与绕过

### 4.1 Bug 22230 — 文件句柄不足导致启动挂起

【AppDB】Bug 22230。

- **症状**：V5R19 在 Wine 1.1.34+ 启动挂起。
- **绕过**：`ulimit -n 16384`，或 `/etc/security/limits.conf` 加 `username - nofile 16384`（**不要用 `* -`，只对运行该软件的用户生效**）后重新登录（见 §3.1）。

### 4.2 Bug 35659 — "no certified opengl library has been found"

【AppDB】https://bugs.winehq.org/show_bug.cgi?id=35659

- **根因**：CATIA 校验 `opengl32.dll` 的 `LegalCopyright` 版本资源，Wine 返回 "Copyright ... the Wine project. Not Microsoft"。
- **状态**：**已修复，2015-11-17，commit `b54c3811`**。
- **绕过**：升级 Wine 到含该 commit 的版本。
- **附带结论**：同 bug 讨论指出 **msdrm.dll 缺失报错无害**，无需从 dll 站拷贝。

### 4.3 Bug 31710 — 渲染空白 / 闪烁

【AppDB】Bug 31710。

- **症状**：灰矩形 / 闪烁（R2020 报告）。
- **绕过**：`HKCU\Software\Wine\X11 Driver` 新建字符串 `ClientSideGraphics` = `"N"`（见 §3.3）。

### 4.4 Bug 13891 — `start.exe http://` URL 不工作

【AppDB】Bug 13891。

- **症状**：从 Wine 内拉起外部浏览器失败。
- **绕过**：手动 `xdg-open`（见 §3.5）。与 Autodesk / Adobe 登录问题同类。

---

## 5. 本项目实测补充

> ★ **本节内容来自本项目在 AutoCAD / Origin 上的实测，属于跨软件通用经验；CATIA 本身尚未在本项目实测验证。** 下列机制与 CATIA 高度相关、可直接套用，但请注意其证据基础是其它软件，而非 CATIA 自身。

> 以下全部为【本项目实测】，来自本项目在 Linux + Neutron Wine 上适配 Windows 专业软件（AutoCAD 2025 / Origin 2025b）的实际经验。CATIA 尚未在本项目实测，但下列机制与 CATIA 高度相关，可直接套用。

### 5.1 窗口三按钮画不出来 → 走 Wine 虚拟桌面

**现象**：最小化 / 最大化 / 关闭三个按钮完全画不出来。

**根因**：程序**自绘标题栏**，但三按钮**依赖 Windows DWM 绘制非客户区**；Wine 没有 DWM 合成器，画不出来。

**修复**：虚拟桌面让 Wine 自己扮演窗口管理器画真窗框：

```bash
wine explorer /desktop=CATIA,1600x1000 CNEXT.exe
```

CATIA 这类老牌 CAD 的自绘 UI 极重，遇到"按钮点不到"先上虚拟桌面。

### 5.2 虚拟桌面尺寸不要铺满屏幕

**现象**：虚拟桌面 `1920x1200` 在 2560x1600 屏幕上右边缘贴边，鼠标落到 Wine 坐标 `x=1919` 时命中测试把按钮判成**标题栏**：

```
WM_SYSCOMMAND f012   ← SC_MOVE + HTCAPTION（只是拖动，错的）
WM_SYSCOMMAND f120   ← SC_RESTORE（我们想要的）
```

要点很多次才碰上一次。

**修复**：缩到比屏幕小一圈：

```bash
wine explorer /desktop=CATIA,1792x1120 CNEXT.exe   # 或 1600x1000
```

### 5.3 登录页 / 内嵌网页白框

**现象**：起始页 / 登录弹窗是**嵌入式 IE 控件**，显示白框或跳兜底页。

**根因**：Wine Gecko 上报 **MSIE 7.0**，页面看到就跳"需要 Internet Explorer 11"兜底页。

**绕法一**：命令行直接带文件启动，不创建起始页。

**绕法二**：把本地许可 / 登录 URL 交给系统浏览器：

```bash
xdg-open "http://127.0.0.1:36677/ui/v1/lgs.html?..."
```

这与 Adobe CC 安装器的 IE9 伪装补丁根因相同——**Wine MSHTML / Gecko 对 IE 版本探测的通病**。

### 5.4 用 winelib 写小工具关弹窗 / 摆窗口

模式思路（早期实验文件名 `acad_window_fix.c`，源码未随 skill 分发，需自行编写）。

1. `EnumWindows` 找主窗口和 IE 弹窗。
2. 对**弹窗** `PostMessage(hwnd, WM_CLOSE, 0, 0)`。
3. 对**主窗口** `SetWindowPos` 摆到 workarea 的 **90% x 88% 居中**。

```bash
winegcc -o catia_window_fix.exe catia_window_fix.c -luser32 -lgdi32
mkdir -p "$HOME/.local/lib/catia"
cp catia_window_fix.exe "$HOME/.local/lib/catia/"
```

CATIA 的许可 / 认证弹窗（见 §3.2、§4.2）非常适合用这个模式自动关掉。

### 5.5 VC++ / UCRT：vcruntime140 转发器缺失

**现象**：`vcruntime140` 的 `api-ms-win-crt-*` 转发器缺失，级联到 msvcp140 / mfc140u 失败。

**修复**（**注册表语法**）：

```bash
wine reg add 'HKCU\Software\Wine\DllOverrides' /v vcruntime140 /d 'native,builtin' /f
```

> **切记**：不要在**环境变量**里写 `native,builtin`——那是**注册表语法**。环境变量 `WINEDLLOVERRIDES` 只接受 `n` / `b` / `n,b` 这类缩写，多个 DLL 之间用**分号**分隔（逗号是分隔「同一 DLL 的加载顺序」的）。正确写法：
>
> ```bash
> # ✓ 环境变量（缩写）
> export WINEDLLOVERRIDES="mscoree=n,mshtml=b"
> # ✓ 注册表（全单词）
> wine reg add 'HKCU\Software\Wine\DllOverrides' /v vcruntime140 /t REG_SZ /d 'native,builtin' /f
> ```
>
> ★ **不要用环境变量写 `vcruntime140=n`**——强制 native 之后失去 builtin 兜底，只要有一个转发器不到位就直接硬失败，反而死得更早。

这属于 **VC++ 140 通用问题**，AutoCAD / Adobe / CATIA 的 `vcrun2019` 依赖同样适用。

### 5.6 ext4 大小写敏感

**现象**：`VCRUNTIME140.dll` ≠ `vcruntime140.dll`。prefix 内必须保证 DLL **文件名大小写与程序 import 表请求一致**。

**修复**：用**硬链接**补大写名（不占空间、内容永远一致）：

```bash
cd "$WINEPREFIX/drive_c/windows/system32"
ln vcruntime140.dll VCRUNTIME140.dll
ln msvcp140.dll    MSVCP140.dll
```

CATIA 安装目录极深、文件极多（V5 动辄几十 GB），**装完一定要检查大小写**——从 Windows 拷过来的目录常有大写名，从 Linux 侧解压的常被统一成小写。

---

## 6. 资料来源

| 类别 | 内容 | URL |
|---|---|---|
| 【社区】 | 维基百科：CATIA（V4 UNIX 支持历史，1996 年起 AIX/IRIX/SunOS/HP-UX） | https://zh.wikipedia.org/wiki/CATIA |
| 【社区】 | Edgepedia：CATIA（V5 1998 年重写，面向 Windows NT 与 UNIX） | https://www.edgepedia.org/zh/catia |
| 【AppDB】 | WineHQ AppDB：CATIA V5R19（Silver，Wine 6.0.1，无维护者） | https://appdb.winehq.org/objectManager.php?sClass=version&iId=16156 |
| 【AppDB】 | WineHQ AppDB：CATIA V5-6R2020（Gold，Wine 10.15-staging，Fedora 42，surfYeti 2025-10-06） | https://appdb.winehq.org/objectManager.php?iId=42623&sClass=version |
| 【AppDB】 | Wine Bug 22230：文件句柄不足导致启动挂起 | https://bugs.winehq.org/show_bug.cgi?id=22230 |
| 【AppDB】 | Wine Bug 35659：OpenGL 认证弹窗（已修复 2015-11-17，commit b54c3811） | https://bugs.winehq.org/show_bug.cgi?id=35659 |
| 【AppDB】 | Wine Bug 31710：渲染空白 / 闪烁（ClientSideGraphics=N） | https://bugs.winehq.org/show_bug.cgi?id=31710 |
| 【AppDB】 | Wine Bug 13891：`start.exe http://` URL 不工作 | https://bugs.winehq.org/show_bug.cgi?id=13891 |
| 【社区】 | CrossOver 兼容性数据库：Catia 5（最后更新 2008-05-06，无有效评级） | https://www.codeweavers.com/compatibility/crossover/catia-5 |
| 【本项目实测·跨软件通用】 | 虚拟桌面 / 尺寸留余量 / 登录白框 / winelib 小工具 / UCRT / 大小写敏感 —— **在 AutoCAD/Origin 上实测，CATIA 本身未实测** | 本文档 §5 |
