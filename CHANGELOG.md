# Changelog

本项目的所有重要变更记录在此文件。
格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [2.11.2] - 2026-12-11

### 更新

- `cases/after-effects-2025.md`：补充验收进度。M1 合成渲染与图层、M2 保存重开、
  M3 最大化切换、M4 中文均通过；M5 任务栏、M6 长期稳定为部分验证。
- 记录每次启动都会弹“系统兼容性报告：memory”，选择不持久化，需点一次
  「继续处理已知问题」；对话框有焦点时 Enter 可确认。

## [2.11.1] - 2026-12-11

### 修正

- `validate.sh` 在安装副本（没有 `install.sh`）里运行时，不再把第 10 节
  install.sh 目标回归误报为失败；安装模式改为跳过并提示。

## [2.11.0] - 2026-12-11

### 新增

- `cases/after-effects-2027.md` / `cases/after-effects-2025.md`：两版 AE 的实测记录（partial）。
  2027 走 mudhut `--method download`（27.0.0.78）；2025 走 `--method offline`（25.6.0.101），
  包含 manifest 大小写、Adobe Clean 字体、启动方式差异与验收数据。
- `vendor-adobe.md` §6.9：After Effects 实测汇总——Adobe Clean 在 CEP 资产目录、
  `neutron launch` 在 AE 2025 上 `c0000005`（改用直接起 wine）、内存与登录边界。
- `evals/evals.json` 场景 22/23 与 4 条触发样本：覆盖两版 AE 的安装/验收流程，
  并加入字体、manifest、启动崩溃、可选插件依赖四条负向断言。

## [2.10.4] - 2026-12-11

### 新增

- `cases/autocad-2026.md`：补充 FILEDIA=0 脚本化验收（M1 绘图 / M2 存盘往返通过，
  M3 原生另存仍自旋失败，M5/M6 未测），并记录自动 `verify-app.sh` 的 partial 明细
  （A1 采样未命中、A2 163、A3 20.52 MiB/5s）。

## [2.10.3] - 2026-12-11

### 新增

- `cases/autocad-2026.md` / `vendor-autodesk.md`：记录原生 Save As 对话框的 Wayland 自旋
  （主线程 R、vol 千万级、`surface has no xdg role yet`），以及 `FILEDIA=0` +
  `QSAVE`/`SAVEAS` 的可用绕过；虚拟桌面实测黑屏，不推荐。
- 记录强制结束前的备份点：`Drawing1.dwg` / `.bak` / `%TEMP%/*.sv$`。

## [2.10.2] - 2026-12-11

### 修正

- `apply-plan.sh` 的 dry-run：0 条可执行但有 manual 项时，不再提示 `--apply --yes`，
  改为指向手工清单；全部跳过时指向 `verify-app.sh`，避免对空计划执行。
- 手工项计数改为按 `status=manual`，与 plan-engine 的产物一致。

## [2.10.1] - 2026-12-11

### 修正

- 新增 `wpa_json_bool`：`plan.sh` / `patch.sh` 之前只比较 `"true"`，而 `wpa_json_get` 对布尔返回 `True`，
  导致 gate 已写 `wine.custom=true` 仍被当成标准 Wine；现在统一走布尔助手。
- `analyze-installer.sh`：只传 `Setup.exe` 时也会向父目录识别 Autodesk ODIS bundle（setup.xml/ODIS/x64），
  不再因为入口是单文件而漏掉 CER/DDA。
- `plan-rules.json` 新增三条 `autodesk-odis-*` 人工步骤（CER 跳过、DDA 下载、程序注册/启动）。
- `plan.sh`：没有可执行步骤但有 manual 项时，NEXT 指向手工清单，而不是空的 `apply-plan`。

## [2.10.0] - 2026-12-11

**主题：AutoCAD 2026 实战的 P0 修正——运行时归属、ODIS 预检、app_id 与人工证据。**

### 新增

- `gate.sh` 增加 Neutron 运行时归属检查：prefix 属于 Neutron 布局但当前 wine 是系统 Wine 时，
  判 `undetermined`（退出码 3），要求 `source env.sh` 或 `--wine <runtime>/bin/wine`；
  `gate.json` 增加 `neutron` 段。
- `analyze-installer.sh` 识别 Autodesk ODIS：解析 `setup.xml`（产品/Build），检测
  `x64/acadprivate/pkg.acadprivate.xml` 的 CER 依赖与 `ODIS/AdODIS-installer.exe`；
  报告与 `facts.json` 增加 ODIS 专项和两条已知阻断（CER 1627、DDA 下载卡死）。
- `verify-app.sh`：
  - A6 从会话日志 `launcher-supplied Wayland app_id` 与家目录/Neutron deploy 的 `.desktop`
    解析实际 app_id，不再只按文件名硬找。
  - 新增 `--manual-evidence <文件> --accept-auto-fail`：只把 `auto-fail` 降为 `partial`，
    保留 `failed_layers`，防止误判把 `evolve` 整条链卡死；不能改成 `working`。
- 新增 `references/cases/autocad-2026.md`：ODIS 25.1.60.0、CER 1627、DDA 卡死、
  WebView2 内存、`clic://` 认证、Neutron 程序启动与 GPU 实测。

### 说明

- `vendor-autodesk.md` 补 §5.7（2026 ODIS/CER/DDA/WebView2/37757 端口），并在 §5.1 标出
  “2026 + 新 Neutron 不需要 vdesk”的例外。
- `tool-choice.md` 修正 `neutron programs install` 的适用边界：ODIS/自带 bundle 的安装器
  要走厂商流程后手工注册程序；补 `prefix create` 的 beta.47 版本回退与 `clic://` 认证边界。
- `vendor-adobe.md`：外部浏览器登录只在页面不走自定义协议时成立；`clic://` 这类必须用内嵌 WebView2。
- 手工 `wineboot -u` 仍禁止；`neutron prefix provision` 内部的 wineboot 是受支持路径。

## [2.9.2] - 2026-12-10

### 修正

- `verify-app.sh` A3 RSS 斜率单位：`xs` 是采样序号，斜率是 MiB/采样点；旧版误乘采样间隔，把约 73 MiB/s 的启动期报成 1824 MiB/s。现改为除以间隔。
- 默认采样从 5×5s（约 25s）改为 **12×5s（约 60s）**：AutoCAD + WebView2 这类长启动应用先爬坡再进平台，25s 窗口会把启动加载误判成泄漏；60s 后平台期不再满足“单调上升”，判 partial 而不是 fail。
- 保留 `--samples` / `--interval` 可覆盖；短启动应用仍可显式用 5×5s。

## [2.9.1] - 2026-12-10

### 修正

- CI 生成的漂移 issue 不再包含 runner 本地路径（`/home/runner/.../delta.md`）；摘要内容仍然内嵌。
- 首次运行且 delta 全为 `baseline` 时，issue 会注明“已建立上游 README / release notes 基线，下次起才有 diff”。

## [2.9.0] - 2026-12-10

**主题：让“支持”由证据驱动——支持矩阵、上游变更摘要、CI 漂移 issue、补丁退役。**

### 新增

- case frontmatter 增加 `wine_build`，`evolve.sh` 从实际环境自动填；`support-matrix.py` 据此生成“软件 × 运行时”矩阵，`--check` 要求 `tested_baseline` 至少有版本匹配、状态 `working|partial`、未过期的 case 作证据。
- `validate.sh` 新增 7c：基线没有证据直接失败，防止“改个数字就宣布支持”。
- `upstream-check.sh` 增加 README / release notes 比对：抽取上游命令面与章节，生成 `delta.md`（`--no-delta` 可关），漂移时连同变更摘要一起给出。
- `.github/workflows/upstream.yml`：每周一自动跑漂移检查，漂移时开/更新 issue；不自动改文档、推基线或升级 prefix。
- 补丁生命周期：`patches.json` 支持 `status: active|retired` 与 `applies_to.runtime_min/max`；`patch-engine` 超出范围默认拒绝，`patch.sh` 增加 `--allow-outdated` / `--allow-retired` / `--all`。
- 文档：`patching` §7 退役流程、`tool-choice` / `evolution` 上游跟进补充，README/AGENTS/scripts.md/SKILL 同步。

### 说明

- 退役保留数据、不删补丁；`applies_to` 判不出运行时时只提示、不阻拦（undetermined）。
- 支持矩阵与 baseline 证据都只读本地 case，不联网。

## [2.8.0] - 2026-12-10

**主题：上游事实跟进——把 Neutron / Mud Hut 的易变事实变成可检测的漂移，而不是手工追版。**

### 新增

- `scripts/data/upstreams.json`：上游快照（Neutron beta.49 / Mud Hut 0.3.13 / neutron-wine 246；验证基线 240），含受影响文档与 case 映射。
- `scripts/upstream-check.sh`：只读核对 GitHub latest release/tag；12h 缓存、`--offline` / `--refresh` / `--json`、三态退出码；漂移时打印该重读章节与该重跑 case。支持用 `GITHUB_TOKEN` 规避匿名限流。
- `route.sh` / `plan.sh` 只读缓存提示：无缓存、超过 7 天未核对或漂移时警告，不阻塞流程。
- `evolve.sh` 生成的 case 增加 `upstream:` frontmatter，记录当时的 Neutron / Mud Hut / neutron-wine 快照。
- `tool-choice.md`「上游跟进」、`evolution.md`「上游事实跟进」；README / AGENTS / `scripts.md` 同步。

### 说明

- `validate.sh` 增加 `upstreams.json` 结构校验；仍永不联网。
- 首次运行即报 `neutron-wine` 基线 240 → 上游 246（领先 6 个版本）：这是预期结果——漂移是信息，不是错误。

## [2.7.1] - 2026-12-10

**主题：对齐 Neutron 当前工具链——修正 Mud Hut 定位，补齐安装/升级路径与文档计数。**

### 修正

- **事实修正**：`mudhut` 不是 Neutron 的内部组件，而是独立仓库、独立发版的 Rust 安装器（`Nico-LaFoucate/Mud-Hut`）；`tool-choice` 与 `vendor-adobe` §6.4 一并改正。
- **文档计数**：对齐实际评测集——21 场景 / 35 触发样本（23 正 / 12 负）/ 31 条显式规则 / 107 条断言；修正 README、AGENTS、`evals/README` 里的 14/26/20 旧数。

### 新增

- `vendor-adobe` §6.4：补 Mud Hut 三种安装方法（`offline` / `windows` / `download`）与 `check-updates` / `update` / `snapshots` / `rollback` / `repair` / `ledger` / `--json`。
- `tool-choice` 新增「Neutron 运行时与 CLI」：`prefix create` / `provision` / `doctor` / `programs` / `plugins` / `runtime` / `teardown` / `report`；明确升级走 `neutron update` 而非 `wineboot -u`。
- `compatibility` §4.1：Neutron 运行时升级/钉版本步骤；X11 标为 Experimental（Wayland 才是正式支持）。
- `vendor-adobe` §6.6：`.desktop` / XDG 根因标注适用前提（自定义 root / 外挂盘部署）。
- AutoCAD 2025 case：增加 AutoCAD 2027 + `neutron programs install` 的重测建议。

## [2.7.0] - 2026-12-09

**主题：社区高频问题包——把 Wine 社区最常见的坑变成可判定的签名、可回滚的补丁和闸门检查。**

### 新增

- `scripts/data/error-signatures.json` 新增 16 条社区高频签名：新 WoW64/`WINEARCH=win32`、Bad EXE format、`0xc000007b`/`0xc0000135`、`nodrv_CreateWindow`、kernel32 损坏、WebView2 dcomp 白屏、Mono/`mscoree` 冲突、mshtml/Gecko、无声、CJK 方框、字体发虚/DPI、`libgnutls`、noexec prefix、16 位安装器回归。
- `scripts/data/patches.json` 新增 5 个可逆补丁：`webview2-win7`、`fonts-cjk-substitutes`、`fontsmooth-rgb`、`audio-pulse-driver`、`dpi-120`；`patch-engine.py` 新增 `values_dword` 与 dword 验证，支持 `LogPixels` 这类 REG_DWORD。
- `gate.sh` 新增 4 项检查：`mount_noexec`、`wow64_prefix`（win32 prefix + 无 wine64 = fail）、`lib32_runtime`（gnutls/pulse/GL）、`cjk_fonts`。
- `plan-rules.json` 补强 dotnet/mshtml/音频/32 位规则，新增 `webview2-loader`；说明均给到可执行配方而不是“去查”。
- `references/community-issues.md`：症状→层→处置→来源的速查表；`compatibility.md` 补 Wine 11/12 的 WoW64 迁移与回归行。
- evals 扩到 **21 场景 / 35 触发样本**，新增 WoW64、WebView2、.NET、音频/CJK 四类；`validate.sh` 增加 patch action/verify/conflict 类型与 signature→patch 交叉引用校验。

### 说明

- 新补丁全部为 L1、可 undo；写入前仍走快照/备份与 prefix 忙检查。
- 宿主包（32 位 gnutls/libpulse、CJK 字体、内核模块）仍只报告缺失，不自动 `sudo` 安装。
- 游戏反作弊、帧率调优、DRM 绕过仍不在范围内。

## [2.6.1] - 2026-12-09

**主题：把 agent 协议落成可中断、可交接的状态机（决策落盘 / 交付阶段 / 精确 NEXT / 度量）。**

### 新增

- `scripts/deliver.sh`：交付层。生成启动器 + `.desktop`（Icon/StartupWMClass）+ 图标缓存，写 `deliver.json`；默认 dry-run，`--skip` 留 `status=skipped`；`baseline=auto-fail` 拒绝交付。
- `route.sh` 增加 **deliver 阶段**：`gate → plan → apply → verify → deliver → evolve`；交付产物缺失不再直接跳到 evolve。
- **决策落盘**：`wpa_ask` 自动把 ASK 写入 `run-dir/decisions.md`；`route.sh --resume <dir> --decide "选择 A，理由…"` 记录人工答复，metrics 可统计 ASK 次数。
- **版本漂移检测扩展到三份已安装副本**：`~/.qoder-cn`、`~/.claude`、`~/.workbuddy` 任一版本不一致都会提示 `dev-sync.sh`。
- `metrics.py` 新增：失败→定位耗时中位数（`gate.checked_at → baseline.checked_at`）与复发率（同一 slug ≥2 次 run 中后续仍出现 `failed_layers`）。

### 改进

- NEXT 的「该读」精确到章节（`patching.md §3`、`acceptance.md §自动项`、`diagnostics.md §6/§7` 等）。
- 10 个旧脚本补上 `== NEXT ==` 块：`install-ucrt-fwd` / `fix-dll-case` / `probe-32bit` / `wine-env-probe` / `diag-*` / `new-app-launcher` / `new-case` / `wine-nobus`。
- `verify-app.sh` 的下一步改为 `deliver.sh`，交付后再 `evolve.sh`。
- `agent-protocol.md` / `scripts.md` / `SKILL.md` / `README.md` / `AGENTS.md` 同步 deliver 阶段与 decisions 契约；SKILL body 约 3976 tokens。

## [2.6.0] - 2026-12-09

**主题：把“靠记忆装”换成“靠产物推进”，装完自动验证、失败有界修复、结果一键沉淀（含失败）。**

### 新增

- 流程层：`scripts/route.sh`（唯一入口，按 run-dir 产物路由）、`gate.sh`（三态环境闸门）、`plan.sh`（预检+案例匹配+资料检索→`plan.json`）、`apply-plan.sh`（默认 dry-run、备份、fingerprint 幂等、blocker 拒绝）、`verify-app.sh`（自动冒烟→`baseline.json`，可选 `--auto-fix`）、`evolve.sh`（case+索引+eval+门禁一键沉淀）。
- 补丁层：`scripts/patch.sh` + `scripts/lib/patch-engine.py` + `scripts/data/patches.json`（L0/L1/L2、账本、undo）、`scripts/snapshot-prefix.sh`（rsync 硬链接快照/恢复）。
- 复用层：`scripts/match-case.py`（按信号匹配历史 case）、`scripts/research-app.sh`（本地 vendor/case 检索 + 指定 URL 抓取）、`scripts/distill-check.py`（gotcha 跨案例统计）、`scripts/metrics.py`（run-dir 量化）。
- 数据层：`scripts/data/plan-rules.json`、`patches.json`、`error-signatures.json`；`analyze-installer.sh` 新增 `--facts` / `--plan`，目录型离线包直接分析包内 PE。
- 文档：`references/agent-protocol.md`（三态/自主性/run-dir 契约）、`references/patching.md`（分层/账本/回滚/自动修复边界）；`acceptance.md` 拆成自动项与人工项；cases 支持 `signals` / `gotchas` / `status: blocked`。
- 门禁：`validate.sh` 新增 plan-rules/patches schema、case 新字段、文档引用的 `scripts/*` 存在性、`scripts/**/*.py` 语法检查；evals 扩到 17 场景 / 30 触发样本。

### 变更

- `SKILL.md` 工作流改为阶段 -0（route）→ gate → plan/apply → verify → evolve；body 约 4.0k tokens。
- `verify-app.sh` 阈值用真实 Audition prefix 校准：A2 smoke 判据 ≥80（完整验收目标 ≥100）；A3 只有“高斜率且每个采样点都在涨”才判泄漏，启动爬坡/平台判 partial。
- 失败与止损成为一等公民：`evolve.sh` 自动从 `gate.json` 的 blockers 生成止损判据并建 `blocked` case。

### 说明

- 真实 Audition 2025 prefix 实测 baseline：`import_dll=0`、模块数 97（60s 窗口）、RSS 进入平台、app_id 一致；Wayland 下窗口项为 `skipped`，verdict = `partial`。
- 不自动 `git commit` / `push`；所有写 prefix 的动作默认 dry-run，需显式 `--yes`。

## [2.5.0] - 2026-12-08

**主题：安全修正 + 案例驱动的自进化。**

### 新增

- `references/cases/`：实测案例库（Audition 2025、AutoCAD 2025、Origin 2025b），含 `_template.md`、`README.md` 索引、`scripts/case-index.py`（`--write` / `--check` / `--strict`，180 天过期标记）和 `scripts/new-case.sh`。
- `references/evolution.md`：证据驱动、人工门禁的自进化协议（置信度阶梯、复核、回归、禁止自动推送）。
- `references/tool-choice.md`：Neutron / 系统 Wine / Bottles / Proton / Windows VM 的选型顺序。
- `references/acceptance.md`、`scripts.md`、`principles.md`：从 `SKILL.md` 下沉，降低入口 token 占用。
- `install.sh --agent qoder`；Qoder 检测/卸载；`--agent agentsmd DIR` 位置参数。
- `.github/workflows/ci.yml`：`validate.sh` + `evals` + shellcheck。

### 修复

- `methodology`：删除 `sudo winetricks`；`wineboot -u` 仅限标准 Wine，定制 prefix 改用 `user.reg` 备份恢复。
- `wine-env-probe.sh`：失败时打印 `probe-32bit.sh` 原始输出；修 `ls | grep`。
- `install-ucrt-fwd.sh`：备份改为时间戳；修 `ls | grep` 计数；明确 2015 redist 只提供 UCRT 转发器。
- `analyze-installer.sh` / `diag-*`：修 shellcheck warning（SC2010/SC2034/SC2140/SC2221/SC2222）。
- `install.sh uninstall`：不再凭“包含 skill 名”删除 `.github/copilot-instructions.md`。
- `compatibility`：补 Audition 2025、NVIDIA/DXVK、内核 7.3.6；注明 Wine 11 WoW64/NTSync/Wayland。
- `glossary`：修正“专业 CAD 不用 DXVK”的过度概括。
- `validate.sh`：新增 shellcheck、install 目标回归、cases 索引检查；SKILL body 阈值降到 4500。
- `SKILL.md`：183 行 / 约 3550 tokens；description 补 Audition/Premiere/After Effects/Neutron/mudhut；NTFS 措辞改为“官方不支持/不推荐”。

### 说明

- 2.4.0 的“≥12GB”是旧估算；`vendor-adobe` §6.5 实测为 **≥6GB**。

## [2.4.1] - 2026-12-08

**主题：修正图标排查的两个误判。**

### 修复

- **`vendor-adobe` §6.6 图标排查**：不再建议手写精简版用户 `hicolor/index.theme`。精简版漏掉父目录 `Size` 与 `places`/`status`/`actions` 上下文，会让 DING 刷 `Theme directory ... has no size field`，并导致桌面主目录/回收站/磁盘图标消失。改为复制 `/usr/share/icons/hicolor/index.theme` 后用 `gtk-update-icon-cache -f -t` 重建。
- **`vendor-adobe` §6.6 DING 解析错误**：新增判据——`Couldn't parse X.desktop as a desktop file` 先查 `Exec=` 目标是否存在（例如卸载 `amber-package-manager` 后 `apm` 消失），重装原生包并替换桌面副本，而不是先怀疑图标主题。

## [2.4.0] - 2026-12-08

**主题：把「32 位能力」从静态推断改成实跑判定。**
起因是 Adobe Audition 2025（v25.6 win64）离线包实战：skill 判"32 位支持存在"，实际一个 32 位进程都起不来，白试两轮。

### 新增

- **`scripts/probe-32bit.sh`**：32 位能力实跑探针（唯一可信判据）
  - 直接跑一个 32 位 `cmd.exe`，按 **跑通 / 有明确报错 / 挂死** 三态判决，退出码 0/1/2/3
  - 用 `setsid` 起独立进程组，超时整组杀 —— 避免残留 wine 子进程干扰下次探测
  - 同时探测 wineserver 层（`wineserver -p`），用于区分「wineserver 挂」与「32 位 loader 挂」
  - 顺带报 NTsync 构建 + `/dev/ntsync` 是否存在
- **`methodology` §1.3.1**：32 位能力的三条常见判据全部证伪（附实测数据）
- **`methodology` §1.3.2**：★ 零输出挂死三分类（wineserver 层 / 32 位 loader 层 / prefix 创建层）
- **`methodology` §1.3.3**：NTsync 构建缺 `/dev/ntsync` 时整条启动路径静默挂死
- **`methodology` §1.4**：建不出 prefix 时的兜底 —— 克隆基线 prefix（附验证步骤与三条边界）
- **`diagnostics` §0.1**：`pgrep -f` 会匹配到自己的外层 shell，导致"进程还在"的误判

### 修复

- **`wine-env-probe.sh` 的假绿灯**：原来 `i386 PE 存在` 就报「32 位支持 = ...」，实测该判断会给出**完全相反**的结论。现改为「静态清单（仅供参考）+ 实跑判决」两行，判决交给 `probe-32bit.sh`。
- **`methodology` §1.3 事实错误**：原文称「Neutron 无 32 位 loader；系统 Wine 支持 WoW64，装不了就换系统 Wine」——**完全反了**。实测 Neutron 运行时带 `lib/wine/i386-unix`，而 `/usr/bin/wine` 11.23 是 wow64 构建（`WINEARCH=win32` 报 `not supported in wow64 mode`），且两套都跑不了 32 位。
- **`methodology` §1.3 判据错误**：原文「新建 prefix 的 `syswow64` 为空 ⇒ 纯 64 位构建」不成立 —— 实测 `syswow64` 有 881 个条目照样起不来。
- **`vendor-adobe` §6.3 重写**：删除"纯 64 位构建"这一伪结论，改为两套 Wine 的实测对照表 + 判据只剩 `probe-32bit.sh`。
- **`vendor-adobe` §6.4 自相矛盾**：原示例把 `--prefix` 指到 `$NEUTRON_ROOT/prefixes/...`（本机在 NTFS 上），而 §6.5 又写"Wine 无法在 NTFS 初始化 prefix"——上次 `mudhut` 卡在 `prereqs: prefix init` 正是踩这条。现改为家目录路径并补排查顺序。
- **`vendor-adobe` §6.5 磁盘预算**：从"约 7 GB"改为分项表（prefix 1.3–1.5 G + 程序 7 G + 解包临时 2 G + 已有 prefix），建议预留 ≥ 12 GB。
- **`analyze-installer.sh`**：目录型离线包的 32 位提示改为指向 `probe-32bit.sh` 并要求实测，不再暗示"换成系统 Wine 就行"。
- **`diagnostics`**：5 处 `pgrep -f 'app.exe'` 改为 `'[a]pp\.exe'`，消除自匹配。

### 说明

- SKILL.md 正文本轮已达 token 上限（4976 / 5000）。按项目自身规则，后续新增**必须先下沉到 `references/`**，否则 `validate.sh` 会硬失败。

## [2.3.0] - 2026-12-08

**主题：接入场景评测的自动评分器（grader）。**

### 新增

- **`evals/grade.py`**：场景评分器
  - 输入 transcript + `evals.json` 的 expectations，输出官方 `grading.json` 格式
  - **三档判定**：显式规则（`checks.json`）→ 自动提取（技术标识符 + 中文锚点）→ 无法判定（标 `null`，不计入通过率）
  - 支持 `--transcript`（单条）/ `--run-dir`（整批）/ `--json`（机器可读）
  - 判不了就诚实标 null——**不做假绿灯**

- **`evals/checks.json`**：20 条断言的显式判定规则
  - `must_include` / `must_not_include` / `any_of` 三种规则类型
  - 用于自动提取不可靠的两类断言：含否定语义的表述、只含软件名的断言

- **`evals/run-scenarios.sh`**：场景运行器
  - 自动探测 claude / codex / gemini / aider，也可 `--agent "<自定义命令>"`
  - `--transcripts <dir>` 模式：跳过运行，只给已有回答打分（任何来源都行）
  - 逐场景输出 transcript + grading.json，汇总通过率与阈值判定

- **`evals/fixtures/`**：6 份对照样本 + `cases.json`
  - 3 组"正确 vs 错误"配对，覆盖场景 2（OOM）、场景 3（三按钮负向断言）、场景 6（Steam 负向边界）
  - 判据：好样本必须 100%，坏样本必须 ≤ 40%
  - **这是评分器的元测试**——grader 自己也会坏，没有元测试它静默失效只表现为"全都通过"

- `.gitignore`：排除 runs/ 与评测运行产物

### 修复（均由元测试抓出）

- `grade.py` 假设 `checks.json` 是嵌套结构（`{eval_id: {exp: rule}}`），但实际写成扁平结构，导致**全部 20 条规则静默失效**。已改为兼容两种结构。
- `winecfg` 这类纯小写、无连字符、无数字的技术词**完全未被提取**，导致负向断言失效。已加 `KNOWN_TOOLS` 词典（winecfg / winetricks / prefix / dxvk 等）。
- 负向断言把"场景主语"当证据：断言"没有建议用 winecfg 改 AutoCAD 版本"，正确答案提到 AutoCAD 就被判失败。已加 `SUBJECT_NAMES` 排除名单。
- `checks.json` 中 1 条规则的键与 `evals.json` 断言文本不一致（"定位到" vs "指出"），导致该规则失效。已校正。

### 变更

- 场景 6 的两条断言改写为**可验证的正向表述**（"说明 X 不适用于游戏"而非"没有把 X 硬套"）——字符串匹配读不懂"不要用 X"，这是评测设计原则：**断言要按可验证的观察写，不要按不应发生写**
- `evals/README.md` 扩写：评分器原理、三档判定、两个实测踩过的坑、元测试说明、判据与可信度分级
- README 移除"grader 未接入"的已知限制，改为说明规则驱动的边界

### 实测

6 份对照样本全部正确区分：3 个正确回答 100% 通过、3 个错误回答 0% 通过、**0 条待复核**（自动判定覆盖 35 条断言的 100%）。

## [2.2.0] - 2026-12-08

**主题：评测集（evals/）——让"改坏了"可被自动发现。**

### 新增

- **`evals/evals.json`**：6 个场景评测（官方 schema：id/prompt/expected_output/expectations）
  1. 装 SolidWorks 2025 —— 测 vendor 覆盖缺口的诚实处理
  2. Origin OOM —— 测核心诊断能力（是否定位到 UCRT 转发器而非"内存泄漏"）
  3. AutoCAD 三按钮 —— 测窗口层机制理解（DWM / 虚拟桌面 / f012 vs f120）
  4. 卡在"正在初始化" —— 测 D-Bus 锁反转诊断
  5. setup.exe 预检 —— 测 v2.1.0 新增的预检能力与边界说明
  6. Steam 游戏 —— **负向场景**，测是否被引导到 Proton 而非硬套专业软件流程

- **`evals/trigger-queries.json`**：22 条触发测试（应触发 12 / 不应触发 10）
  - 负向样本刻意选**共享词汇但归属不同**的陷阱：Steam 游戏、Blender、Windows 侧缺 DLL、Docker 里 wine、Linux 装微信、Wine 没声音、Krita
  - 格式可直接喂给官方 `run_eval.py --eval-set`

- **`evals/run-evals.sh`**：两层评测运行器
  - 第一层（默认）：纯静态校验，**不依赖任何 agent CLI**——schema 合规、id 唯一、expectations 引用的脚本/文档存在、正负样本数量、description 术语覆盖
  - 第二层（`--trigger`）：真实触发测试，自动对接官方 `run_eval.py`

- **`evals/README.md`**：为何要评测、两层设计、六个场景说明、判据、如何加新评测、跨 agent 对接方式

### 评测首次运行就抓到问题

静态校验发现 **description 未覆盖 `locale`、`app_id`、`WoW64`、`AppDB` 四个核心术语**——意味着用户说"界面变英文"或"任务栏图标不对"时可能触发不准。已据此改进 description（592 字符，仍在 1024 上限内）。

### 变更

- `validate.sh` 增加第 7 节，把 evals 校验纳入质量门（现 22 项）
- README 补评测章节与目录结构
- AGENTS.md 补"改完跑 evals"的约束

## [2.1.0] - 2026-12-08

**主题：安装前预检——从"装完再修"变成"装前预判"。**

### 新增

- **`scripts/analyze-installer.sh`**：安装包预检
  - 识别安装器类型：MSI / NSIS / Inno Setup / InstallShield / 7z SFX / ISO / MSIX / 裸 PE
  - 按类型解包（`msiextract` / `innoextract` / `7z` / `basdtar` / `cabextract` 兜底），缺工具时给出可执行的安装命令
  - 解包失败且是 PE 时**退化为分析安装器自身**的导入表，仍能拿到运行库需求
  - 静态分析 PE 导入表（`objdump -p`），按 12 个类别聚合依赖
  - 映射到五层关卡，输出带风险等级的 Markdown 报告 + 建议安装顺序
  - **只读安装包、只写临时目录，不执行安装器、不碰 prefix**

- **`references/preflight.md`**：预检报告解读指南
  - 报告逐节解读、依赖分类 → 处置动作对照表
  - 安装器类型与解包工具对照（含各发行版安装命令）
  - **明确写出预检做不到什么**：看不到延迟加载/动态 `LoadLibrary`、看不到安装脚本行为、看不到许可机制、加壳包解不出
  - 手工补充分析的办法与"能不能跑"的经验法则

- **SKILL.md 阶段 0 增加"第 0 步：解剖安装包"**，工作流从"先查资料"提前到"先解剖安装包"
- 依赖清单补 `msitools` / `innoextract` / `p7zip-full`（预检解包用，可选）

### 实测验证

- 用真实 Origin64.exe 验证：正确识别 `mfc140u`、`vcruntime140`、8 个 `api-ms-win-crt-*`，风险表命中"高 · 第 1 层：UCRT 转发器"——与该项目实际踩的 OOM 根因完全一致
- 用真实 acad.exe 验证：正确识别 `mfc140u`、`msvcp140`、11 个 `api-ms-win-crt-*`
- 缺工具场景验证：给出明确的 `apt install` / `dnf install` 命令，并降级为分析安装器自身

### 修复

- `analyze-installer.sh` 分类正则 `^(msi|msiexec)` 误匹配 `msimg32`（GDI 图像库）→ 收紧为 `^(msiexec|msi)$`，`msimg32` 归入 GDI/图像
- 退化路径下"无 PE 可分析"误报（`N_PE=0` 但实际分析了安装器自身）

## [2.0.0] - 2026-12-08

**主题：从 WorkBuddy 专用 skill 升级为跨 agent 通用的专业 skill。**

### 新增

- **跨 agent 支持（核心变更）**
  - `SKILL.md` frontmatter 严格遵循 [Agent Skills 开放标准](https://agentskills.io/specification)：仅用 `name`/`description`/`license`/`compatibility`/`metadata`，通过官方 `skills-ref validate` 校验
  - 新增 `AGENTS.md`：面向 Codex、Cursor、Windsurf、Gemini CLI、Aider、Zed、GitHub Copilot coding agent、RooCode、goose、Amp、Junie、Devin 等 20+ agent 的项目级入口
  - 新增 `install.sh`：一键安装到 Claude Code / WorkBuddy / 项目级 / 任意 AGENTS.md 目录
  - 项目级安装生成 thin shim 适配层：`.agents/skills/`（最大公约数目录）+ `.claude/skills/` symlink + `.cursor/rules/*.mdc` + `.github/copilot-instructions.md` + `GEMINI.md` + `.clinerules/` + `.aider.conf.yml`
  - WorkBuddy 专属的 `agent_created: true` 改为安装时注入，仓库保持规范纯净

- **`references/glossary.md`**：术语表，覆盖 prefix / WINEARCH / WoW64 / API set 转发器 / DWM / 命中测试 / app_id / native vs builtin / llvmpipe / D-Bus 锁反转等 30 余个术语，每条含"为什么它会导致问题"

- **`references/compatibility.md`**：版本兼容性矩阵
  - Wine 版本 × 软件版本 × 评级（AutoCAD / Photoshop / CATIA / Origin 四家）
  - 已知回归版本清单（Wine 1.1.19–1.1.23、10.0、10.11/10.12 等）
  - 升级 Wine 前的 6 步检查流程
  - 本 skill 验证过的环境快照

- **`validate.sh`**：仓库自带质量门，检查目录结构、frontmatter 合规、SKILL.md 规模、引用完整性、脚本语法（含禁止 `set -e`）、官方 skills-ref

- **SKILL.md 新增章节**
  - **阶段 1.0 备份与回滚**：任何写 prefix 操作前的冷备流程（此前完全缺失，是最高风险缺口）
  - **阶段 1.1 前置依赖检查**：必需工具清单、发行版安装命令、权限边界（脚本不需要 root）
  - **阶段 5 可执行验收清单**：8 项检查，每项含量化判据与"未达标回退到哪一阶段"，取代原先的自然语言描述
  - **关键原则分组**：执行边界 / 脚本纪律 / 验证纪律 / 知识可信度四组共 10 条

### 变更

- `description` 增加负向边界（`Do NOT use for...`）与检索术语（winetricks、WoW64、AppDB、Wine prefix），提升触发准确性
- 五层关卡表的"详见"列精确到章节号（如 `methodology.md §4.5`），避免 agent 读取整份 777/1299 行文档
- `references/vendor-originlab.md` 新增「回滚与卸载」章节：备份、恢复 override、回滚转发器、删除硬链接、彻底重置（含 `wineboot -u` 破坏性警告）
- `references/vendor-dassault.md` 修正 `nofile 3000` → `16384`（原值不足）、维基链接域名、补充 SolidWorks 未覆盖说明
- `references/methodology.md` 修正 `n`/`b` 定义写反、新增 §4.5 UCRT 转发器、`wineboot -u` 加破坏性警告
- `references/diagnostics.md` 新增 §13 窗口诊断、§6 补 UCRT 根因
- 脚本 `nb` 非法 override 语法残留修正为 `n,b`
- `new-app-launcher.sh` 新增 `--arch` 参数（此前硬编码 `win64`，对 32 位软件是错误指导）；找不到 `wine-nobus` 时改为显式告警（此前静默裸跑，第 5 层保护失效无提示）

### 修复

- `wine-env-probe.sh --quiet` 失效（此前仍输出全部 8 节）
- `install-ucrt-fwd.sh` 对未初始化 prefix 返回 0（应为 1）
- `vendor-originlab.md` 示例脚本中 `set -euo pipefail` 与无保护 `cd` 的自杀模式

## [1.0.0] - 2026-12-08

### 新增

- 首个版本，WorkBuddy Skill 形态
- SKILL.md：五层适配关卡（prefix 与运行库 / 图形栈 / 窗口与 DWM / 会话与输入 / 稳定性兜底）、症状速查表、9 条关键原则
- `references/methodology.md`（777 行）：构建选择、prefix 管理、winetricks、DLL override 两套语法、图形栈、社区工具、安全边界
- `references/diagnostics.md`（1299 行）：WINEDEBUG 语法、错误码、死锁、崩溃分析、无 ptrace 线程快照、OOM、DLL 日志判读、脚本静默退出、陈旧 socket、locale、D-Bus 锁反转、重建 prefix、窗口诊断
- `references/vendor-autodesk.md` / `vendor-adobe.md` / `vendor-dassault.md` / `vendor-originlab.md`
- `scripts/` 8 个通用化脚本：`wine-env-probe.sh`、`install-ucrt-fwd.sh`、`fix-dll-case.sh`、`wine-nobus.sh`、`diag-dll-load.sh`、`diag-thread-stack.sh`、`diag-window-click.sh`、`new-app-launcher.sh`
- `README.md`、`LICENSE`（MIT）

### 背景

本项目源自两次完整的实战适配，而非理论整理：

- **Origin 2025b OOM**：`import_dll` 错误 13,175 → 0，加载模块 40 → 116，RSS 10.4 GiB → 533 MiB
- **AutoCAD 2025**：自绘标题栏三按钮恢复、还原按钮一次生效

---

## 版本号约定

- **主版本号**：破坏性变更（目录结构、frontmatter 字段、脚本参数不兼容）
- **次版本号**：新增文档、脚本、参考章节
- **修订号**：修正错误、更新版本矩阵数据、措辞改进
