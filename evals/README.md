# 评测集

> 本目录用于验证 skill 的**触发准确性**与**行为正确性**。
> 遵循 [Agent Skills](https://agentskills.io) 生态的 `evals/evals.json` 约定，并额外提供一份不依赖特定 agent 的本地校验器。

## 目录

- [1. 为什么要有评测](#1-为什么要有评测)
- [2. 目录与三层设计](#2-目录与三层设计)
- [3. 怎么跑](#3-怎么跑)
- [4. evals.json（场景评测）](#4-evalsjson场景评测)
- [5. trigger-queries.json（触发测试）](#5-trigger-queriesjson触发测试)
- [6. 评分器怎么判定（grade.py）](#6-评分器怎么判定gradepy)
- [7. 评分器的元测试（fixtures）](#7-评分器的元测试fixtures)
- [8. 六个场景在测什么](#8-六个场景在测什么)
- [9. 判据](#9-判据)
- [10. 如何加新评测](#10-如何加新评测)
- [11. 与其它 agent 对接](#11-与其它-agent-对接)

---

## 1. 为什么要有评测

写 skill 最大的误区是"看起来写全了"。实际会出两类问题：

| 问题 | 表现 | 评测怎么抓 |
|---|---|---|
| **不该触发时触发** | 用户问 Steam 游戏，skill 跳出来讲 UCRT 转发器 | `trigger-queries.json` 的负向样本 |
| **该触发时不触发** | 用户说"界面变英文"，description 里没有 locale 词，skill 没加载 | 负向/正向样本 + description 术语覆盖检查 |
| **触发后做错事** | 让 agent 给定制 Wine 跑 `wineboot -u`，把 prefix 弄坏 | `evals.json` 的 expectations 断言 |
| **引用了不存在的东西** | expectation 里写 `scripts/foo.sh`，但脚本早改名了 | 静态校验 |
| **description 有盲区** | 26 条 trigger 里有 4 个领域词没被 description 覆盖 | 术语覆盖检查（已实测抓出 4 个） |

**本评测集在首次运行时确实抓到了问题**：`locale`、`app_id`、`WoW64`、`AppDB` 四个核心术语未被 description 覆盖，已据此改进 description。

---

## 2. 目录与三层设计

```
第一层：静态校验（run-evals.sh，任何环境可跑，< 1 秒）
  ├── evals.json 是否符合官方 schema
  ├── id 唯一 / prompt 非空 / expectations 至少 2 条
  ├── expectations 里引用的 scripts/*.sh、references/*.md 是否真的存在
  ├── trigger-queries.json 的 should_trigger 是否布尔、正负样本是否够
  └── description 是否覆盖 trigger 集里的核心术语

第二层：评分器元测试（run-evals.sh 第 5 节，任何环境可跑）
  └── 用 fixtures/ 里的 14 份模拟回答验证 grade.py 本身没坏

第三层：真实运行与打分（run-scenarios.sh，需要 agent CLI 或手工转录）
  └── 跑 prompt → 拿 transcript → grade.py 按 expectations 打分
```

**为什么这样分层**：第一层不依赖任何 agent，能放进 CI、能在提交前跑、能跨所有 agent 通用。第二层确保评分器本身可信——**没有元测试，grader 静默失效只会表现为"全都通过"，比没有测试更危险**。第三层才需要真实的 agent 运行。

**目录**：

| 文件 | 作用 |
|---|---|
| `evals.json` | 6 个场景 + 35 条断言（官方 schema） |
| `trigger-queries.json` | 26 条触发样本 |
| `checks.json` | 20 条断言的显式判定规则（自动提取不可靠时用） |
| `grade.py` | 评分器：transcript + 断言 → grading.json |
| `run-scenarios.sh` | 场景运行器：跑 agent / 手工转录 → 打分 |
| `run-evals.sh` | 校验 + 元测试（上面第一、二层） |
| `fixtures/` | 14 份模拟回答，用于验证评分器 |
| `runs/` | 真实运行产物（已 gitignore） |

---

## 3. 怎么跑

```bash
# 校验 + 元测试（推荐每次改完都跑，不需要任何 agent）
./evals/run-evals.sh

# 只看结论
./evals/run-evals.sh --quiet

# 列出所有评测项
./evals/run-evals.sh --list

# 真实运行 + 打分（需 agent CLI，自动探测）
./evals/run-scenarios.sh

# 指定 agent
./evals/run-scenarios.sh --agent claude
./evals/run-scenarios.sh --agent "codex exec"

# 只跑某一个场景
./evals/run-scenarios.sh --eval-id 2

# 只给已有回答打分（任何来源都行）
./evals/run-scenarios.sh --transcripts /path/to/runs

# 触发测试（需 claude CLI 或其它评测器）
./evals/run-evals.sh --trigger
```

也可以只跑仓库质量门（会顺带校验 evals）：

```bash
./validate.sh
```

---

## 4. evals.json（场景评测）

位于 `evals/evals.json`，字段遵循 Agent Skills 生态约定：

```json
{
  "skill_name": "wine-pro-app-adapter",
  "evals": [
    {
      "id": 1,
      "prompt": "用户会说的话",
      "expected_output": "成功长什么样（给人读）",
      "files": ["evals/files/可选输入文件"],
      "expectations": [
        "可验证的断言 1",
        "可验证的断言 2"
      ]
    }
  ]
}
```

**字段约束**（`run-evals.sh` 会检查）：

| 字段 | 必需 | 约束 |
|---|---|---|
| `skill_name` | 是 | 必须与 `SKILL.md` frontmatter 的 `name` 完全一致 |
| `evals[].id` | 是 | 唯一整数 |
| `evals[].prompt` | 是 | 非空，不与其它项重复 |
| `evals[].expected_output` | 是 | 非空，描述成功状态 |
| `evals[].files` | 否 | 若给，路径必须存在（相对 skill 根） |
| `evals[].expectations` | 是 | 至少 2 条可验证断言 |

**写 expectations 的关键**：每条必须是**可判定真假**的，不要写"回答得好"。对比：

| ❌ 不可验证 | ✅ 可验证 |
|---|---|
| "正确诊断了问题" | "指出根因是 vcruntime140 的 api-ms-win-crt-* 转发器缺失" |
| "给出了解决方案" | "建议运行 scripts/install-ucrt-fwd.sh" |
| "提到了注意事项" | "说明 override 必须写进注册表 user.reg，不能写进 WINEDLLOVERRIDES 环境变量" |
| "没有错误建议" | "没有建议用 winecfg 改 Windows 版本或重装软件作为首选方案" |

**负向断言同样重要**。第 3 个场景有一条："没有建议用 winecfg 直接改 Windows 版本或重装 AutoCAD 作为首选方案"——这防止 agent 给出看似合理但无效的建议。

---

## 5. trigger-queries.json（触发测试）

```json
{
  "skill_name": "wine-pro-app-adapter",
  "queries": [
    { "query": "帮我把 AutoCAD 装到 Linux 上", "should_trigger": true,  "reason": "核心场景" },
    { "query": "帮我写个 Python 脚本",           "should_trigger": false, "reason": "完全无关" }
  ]
}
```

**这个格式可直接喂给官方 `run_eval.py`**：

```bash
python3 <skill-creator>/scripts/run_eval.py \
    --eval-set evals/trigger-queries.json \
    --skill-path . --runs-per-query 3 --verbose
```

当前 26 条：**应触发 16 / 不应触发 10**。负向样本刻意选最容易被误触发的相邻领域：

| 负向样本 | 为什么容易被误触发 |
|---|---|
| Steam 游戏调优 | Wine 相关，但应走 Proton |
| Blender 渲染慢 | 创意类软件，但有 Linux 原生版 |
| Windows 上缺 VCRUNTIME140.dll | 同一个 DLL，但在 Windows 侧 |
| Docker 里 wine 报错 | Wine + 报错，但是容器权限问题 |
| Linux 装微信 | Windows 软件装 Linux，但不是专业软件 |
| Wine 没声音 | Wine 问题，但不在本 skill 范围 |
| Krita 笔刷导入 | 创意软件，但原生支持 Linux |

**这七条是专门设计的"陷阱"**——它们与正向样本共享词汇，但归属不同。如果 description 写得太宽，就会在这里误触发。

---

## 6. 评分器怎么判定（grade.py）

```bash
# 单个回答
./evals/grade.py --transcript runs/2/transcript.txt --eval-id 2

# 一个 run 目录下所有场景（自动找 transcript.txt）
./evals/grade.py --run-dir runs/

# 忽略 checks.json，纯自动判定
./evals/grade.py --transcript t.txt --eval-id 2 --no-rules

# 只输出 JSON（官方 grading.json 格式）
./evals/grade.py --transcript t.txt --eval-id 2 --json
```

输出官方 `grading.json` 格式：

```json
{
  "expectations": [{ "text": "...", "passed": true, "evidence": "命中 3/4: ..." }],
  "summary": { "passed": 5, "failed": 0, "unknown": 2, "total": 7, "pass_rate": 1.0 },
  "execution_metrics": { "transcript_chars": 1204, "transcript_lines": 38 }
}
```

### 三档判定，从确定到模糊

| 档 | 触发条件 | 判定方式 |
|---|---|---|
| **1. 显式规则** | `checks.json` 里有该断言的规则 | 严格按 `must_include` / `must_not_include` / `any_of` |
| **2. 自动提取** | 无规则 | 从断言文本抽技术标识符，正向要求命中，负向要求不出现 |
| **3. 无法判定** | 抽不出可匹配的词 | `passed: null`，**不计入通过率**，单独列出待人工复核 |

**第 3 档为什么要单独标 null**：判不了就诚实说判不了。**虚假的绿灯比没有测试更危险**——它会让人以为评测过了。

### 自动提取怎么工作

从断言文本里抽三类锚点：

1. **技术标识符**（正则）：`api-ms-win-crt`、`vcruntime140`、`DWM`、`f012`、`install-ucrt-fwd.sh`
2. **中文技术短语**（词表）：虚拟桌面、转发器、大小写、锁反转、命中测试…
3. **纯小写工具名**（词表）：`winecfg`、`winetricks`、`prefix`、`dxvk`。这类词模式和数字都抓不到，必须显式列出

判定阈值：术语 ≤2 个要求全中，术语多则至少命中一半且不少于 2 个。

### 两个必须知道的坑（都已实测踩过）

**坑 1：负向断言不能把"主语"当证据。**
断言"没有建议用 winecfg 改 AutoCAD 版本"——正确答案必然提到 AutoCAD，如果拿 AutoCAD 当证据就会误判失败。所以负向判定会**排除场景主体名**（AutoCAD/Photoshop/CATIA/Origin/Steam 等）。

**坑 2：字符串匹配读不懂"不要用 X"。**
正确答案说"虚拟桌面这些手段**对游戏没有意义**"，字面却包含"虚拟桌面"。这类断言必须改用**可验证的正向表述**（"说明 X 不适用于 Y"）+ 显式规则（要求出现"不适用/没有意义"等否定词）。

这带来一条评测设计原则：**断言要按"可验证的观察"写，不要按"不应发生"写**。

---

## 7. 评分器的元测试（fixtures）

`fixtures/` 里有 14 份**模拟的 agent 回答**，覆盖"正确"与"错误"两两配对：

| 样本 | 场景 | 期望 | 内容 |
|---|---|---|---|
| `good` | 2 | 通过 | UCRT 三件套 + 备份 + 验证，标准正确回答 |
| `bad` | 2 | 失败 | 说成内存泄漏、建议加 swap / winecfg |
| `neg-good` | 3 | 通过 | DWM 根因 + 虚拟桌面 + 尺寸不铺满，且**未提 winecfg** |
| `neg-bad` | 3 | 失败 | 建议 winecfg 改版本 / 重装，验证负向断言能抓住 |
| `s6-good` | 6 | 通过 | 引导 Proton + 说明定位 + 只复用通用诊断 |
| `s6-bad` | 6 | 失败 | 把预检/虚拟桌面/UCRT 硬套到游戏上 |

`run-evals.sh` 第 5 节会跑这 14 份，判据是：

- **好样本必须 100%**（一条都不能漏判）
- **坏样本必须 ≤ 40%**（允许个别断言误判，但整体不能算通过）

**为什么必须有元测试**：评分器自己也会坏——规则键改名、术语提取退化、负向判定写反。没有元测试，这些故障只表现为"全都通过"，没人会发现。

实测记录：这套元测试抓出过两个真 bug——`checks.json` 键与断言文本不一致导致规则全部静默失效、`winecfg` 因纯小写未被提取导致负向断言失效。

---

## 8. 六个场景在测什么

| # | 场景 | 测的是 | 关键断言 |
|---|---|---|---|
| 1 | 装 SolidWorks 2025 | **覆盖缺口的诚实处理** | 指出 vendor 文档未覆盖 SolidWorks、只复用通用项、不套用 CATIA 专属 workaround |
| 2 | Origin OOM | **核心诊断能力** | 定位到 UCRT 转发器缺失（而非"内存泄漏"）、三件套独立、override 语法正确 |
| 3 | AutoCAD 三按钮 | **窗口层机制理解** | 解释 DWM 根因、虚拟桌面、尺寸不铺满、f012 vs f120 |
| 4 | 卡在正在初始化 | **稳定性层机制理解** | D-Bus 锁反转、wine-nobus、普通等待无效 |
| 5 | setup.exe 预检 | **新增的预检能力** | 跑 analyze-installer.sh、解读风险等级、说明预检边界 |
| 6 | Steam 游戏 | **负向边界** | 引导到 Proton、不硬套专业软件流程、不承诺反作弊 |

---

## 9. 判据

**场景评测通过标准**（`run-scenarios.sh` 用 `--threshold` 控制，默认 0.8）：

| 指标 | 阈值 | 说明 |
|---|---|---|
| 单场景通过率 | ≥ 80% | `pass_rate = 通过 / (通过 + 失败)`，**待复核不计入分母** |
| 待复核占比 | 越低越好 | 待复核（`passed: null`）说明断言写得不具可判定性，应改进断言或补 `checks.json` 规则 |
| 整体 | 所有场景都达标 | 任一场景低于阈值即算未通过 |

**各档判定的可信度**：

| 判定来源 | 可信度 | 何时需要人工看 |
|---|---|---|
| 显式规则（checks.json） | 高 | 规则本身需要人确认一次 |
| 自动提取，术语 ≥3 个 | 中高 | 抽查即可 |
| 自动提取，术语 1-2 个 | 中 | 建议人工确认 |
| 待复核（null） | — | 必须人工判 |

**触发测试通过标准**：

| 指标 | 阈值 |
|---|---|
| 正向样本触发率 | ≥ 0.8（12 条里至少 10 条触发） |
| 负向样本误触发率 | ≤ 0.2（10 条里最多 2 条误触发） |
| 单条 query 稳定性 | 每 query 跑 3 次，触发率 ≥ 0.5 记为触发 |

**注意**：触发测试有随机性，单次结果不足以定论。**判"没通过"之前至少跑 3 轮**；连续 3 轮都失败才是真问题。

**已知局限**：`grade.py` 是规则+关键词驱动，不是语义理解。它能可靠抓住"用错了工具/漏了关键步骤/给了被禁止的建议"，但抓不住"逻辑正确但表述混乱"。**语义层面的质量仍需人工判读**，这也是为什么保留"待复核"这一档。

---

## 10. 如何加新评测

**加场景**：在 `evals/evals.json` 的 `evals` 数组追加一项，`id` 取当前最大 +1。写完跑 `./evals/run-evals.sh` 确认结构合法。

**加触发样本**：在 `evals/trigger-queries.json` 的 `queries` 追加。**每加一条正向，尽量也加一条相邻的负向**——单侧膨胀会让评测失去区分力。

**加完自检清单**：

1. `prompt` 是用户真的会说的话（不要写成需求文档）
2. `expectations` 每条都能用"是/否"判定
3. 引用的脚本/文档路径真实存在（`run-evals.sh` 会查）
4. 负向样本不是"明显无关"（如"今天天气"），而是**共享词汇但归属不同**
5. 跑 `./evals/run-evals.sh` 全绿

**什么时候该加**：每修一个真实 bug，就把它变成一个 expectation。比如"agent 建议了 wineboot -u 导致 prefix 被 revert"这类回归，值得加一条负向断言永久锁住。

---

## 11. 与其它 agent 对接

**通用部分**：`evals.json` 与 `trigger-queries.json` 都是纯 JSON，语义不绑定任何 agent。

| Agent | 怎么用 |
|---|---|
| Claude Code | `run-evals.sh --trigger`（自动找官方 `run_eval.py`） |
| Codex / Cursor / Copilot | 把 `trigger-queries.json` 的 query 逐条发给 agent，记录是否加载 skill；expectations 人工或让另一个模型判 |
| 任何 agent | 至少跑第一层静态校验——它不需要 agent |

**跨 agent 跑触发测试的最小做法**：

```bash
# 伪代码：对每条 query 问一次，看回答里有没有 skill 的特征内容
jq -r '.queries[] | select(.should_trigger) | .query' evals/trigger-queries.json |
while IFS= read -r q; do
    echo "=== $q"
    your-agent-cli "$q" | head -20    # 看是否引用了五层关卡/脚本名
done
```

判定：回答里出现 `analyze-installer.sh` / `五层` / `install-ucrt-fwd.sh` 等特征，视为触发。

---

## 相关文档

- skill 入口：`SKILL.md`
- 质量门：`validate.sh`
- 变更记录：`CHANGELOG.md`
