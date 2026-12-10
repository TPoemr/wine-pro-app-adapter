#!/usr/bin/env python3
"""evolve-engine.py —— 把一次真实 run-dir 沉淀为 case + eval + trigger（幂等）。

只做文件生成与校验；门禁（validate/evals）由 scripts/evolve.sh 负责。
**绝不执行 git commit / push。**

用法：
  evolve-engine.py apply --run-dir <目录> --app "<名称>" --slug <slug> \
      --status <working|partial|broken|blocked> [--repo <仓库根>] \
      [--bump patch|minor] [--dry-run] [--now <ISO8601>]

输出：一行 JSON 摘要（case / eval_added / trigger_added / version / changed）。
退出码：0 完成（或 dry-run）；2 参数错误；3 自检拒绝（含密钥/破坏性命令）。
"""
import argparse
import datetime
import json
import os
import re
import sys

STATUSES = ("working", "partial", "broken", "blocked")
SECRET_PATTERNS = [
    (r"ghp_[A-Za-z0-9]{20,}", "GitHub token"),
    (r"sk-[A-Za-z0-9]{16,}", "API key"),
    (r"AKIA[0-9A-Z]{16}", "AWS key"),
    (r"BEGIN [A-Z ]*PRIVATE KEY", "private key"),
    (r"(?i)password\s*[=:]", "password"),
    (r"\bUNPP\b", "授权绕过工具"),
    (r"\bsudo\s", "sudo"),
    (r"rm -rf", "rm -rf"),
]
HOME_RE = re.compile(r"/home/[A-Za-z0-9._-]+")
BANNED_TEXT = ("wineboot -u", "wineboot --update")

# 补丁 id → 规范化 gotcha 标签（供 distill-check 统计）
PATCH_GOTCHAS = {
    "ucrtbase-override": "ucrt-forwarders",
    "vcruntime-overrides": "vcrun-runtime",
    "dll-case-links": "dll-case-mismatch",
    "index-theme": "hicolor-index-theme",
    "vdesk-size": "vdesk-size",
    "wine-nobus": "dbus-lock-inversion",
    "neutron-env-conf-create": "neutron-env-conf",
    "prefer-discrete-gpu": "gpu-selection",
    "vkd3d-shader-cache-path": "shader-cache-path",
    "mount-drift-paths": "mount-drift",
    "webview2-win7": "webview2-dcomp",
    "fonts-cjk-substitutes": "cjk-font-substitutes",
    "fontsmooth-rgb": "fontsmooth",
    "audio-pulse-driver": "audio-pulse",
    "dpi-120": "hidpi-120",
}
PATCH_SIGNALS = {
    "ucrtbase-override": "missing_dll:api-ms-win-crt-*",
    "vcruntime-overrides": "missing_dll:vcruntime140",
    "dll-case-links": "missing_dll:case-mismatch",
    "vdesk-size": "symptom:no-titlebar-buttons",
    "wine-nobus": "symptom:stuck-initializing",
    "mount-drift-paths": "err:stale-mount",
    "webview2-win7": "symptom:webview2-blank",
    "fonts-cjk-substitutes": "symptom:cjk-boxes",
    "fontsmooth-rgb": "symptom:blurry-fonts",
    "audio-pulse-driver": "symptom:no-audio",
    "dpi-120": "symptom:small-ui",
}


def read_json(path):
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except Exception:
        return None


def iso_now():
    return datetime.datetime.now().astimezone().isoformat(timespec="seconds")


def detect_wine_build(*values):
    """从 environment / baseline 的 wine 字段里抽运行时版本（如 11.10-240）。"""
    for value in values:
        m = re.search(r"\b(\d+\.\d+-\d+)\b", str(value or ""))
        if m:
            return m.group(1)
    return ""


def upstream_snapshot():
    """当前上游事实快照，写进 case frontmatter，标明结论属于哪个运行时时代。"""
    root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    data = read_json(os.path.join(root, "scripts", "data", "upstreams.json"))
    if not isinstance(data, dict):
        return ""
    labels = {"neutron": "Neutron", "mudhut": "Mud Hut", "neutron_wine": "neutron-wine"}
    bits = []
    for key in ("neutron", "mudhut", "neutron_wine"):
        source = (data.get("sources") or {}).get(key) or {}
        version = source.get("tested_baseline") or source.get("observed")
        if version:
            bits.append(f"{labels[key]} {version}")
    checked = data.get("checked_at")
    return f"{' / '.join(bits)}（快照 {checked}）" if bits and checked else " / ".join(bits)


def clean(text):
    text = HOME_RE.sub("~", text or "")
    return text


def list_fm(values):
    return "\n".join("  - " + v for v in values)


def quote(value):
    value = str(value or "").replace('"', "'")
    return f'"{value}"'


def update_frontmatter(text, updates):
    """按行更新 frontmatter；支持标量与列表值，保留未知键与注释。"""
    m = re.match(r"^---\n(.*?)\n---\n", text, re.S)
    if not m:
        return text
    lines = m.group(1).splitlines()
    out = []
    i = 0
    seen = set()
    while i < len(lines):
        line = lines[i]
        km = re.match(r"^([a-z][a-z0-9_-]*):", line)
        if km and km.group(1) in updates:
            key = km.group(1)
            val = updates[key]
            seen.add(key)
            if isinstance(val, (list, tuple)):
                out.append(f"{key}:")
                out.extend(f"  - {v}" for v in val)
            elif val is None or val == "":
                out.append(f"{key}:")
            else:
                out.append(f"{key}: {val}")
            i += 1
            # 跳过旧列表项
            while i < len(lines) and re.match(r"^\s+-\s+", lines[i]):
                i += 1
            continue
        out.append(line)
        i += 1
    for key, val in updates.items():
        if key in seen:
            continue
        if isinstance(val, (list, tuple)):
            out.append(f"{key}:")
            out.extend(f"  - {v}" for v in val)
        elif val is None or val == "":
            out.append(f"{key}:")
        else:
            out.append(f"{key}: {val}")
    return "---\n" + "\n".join(out) + "\n---\n" + text[m.end():]


def collect(run_dir):
    return {
        "route": read_json(os.path.join(run_dir, "route.json")) or {},
        "gate": read_json(os.path.join(run_dir, "gate.json")) or {},
        "plan": read_json(os.path.join(run_dir, "plan.json")) or {},
        "apply": read_json(os.path.join(run_dir, "apply.json")) or {},
        "patches": read_json(os.path.join(run_dir, "patches.json")) or {},
        "baseline": read_json(os.path.join(run_dir, "baseline.json")) or {},
    }


def build_signals(docs, status):
    plan, gate, baseline, apply_doc = docs["plan"], docs["gate"], docs["baseline"], docs["apply"]
    sigs = []
    analysis = plan.get("analysis") or {}
    if analysis.get("type"):
        sigs.append(f"installer:{analysis['type']}")
    if analysis.get("arch") and analysis["arch"] != "unknown":
        sigs.append(f"arch:{analysis['arch']}")
    if (plan.get("context") or {}).get("neutron_prefix"):
        sigs.append("env:neutron")
    if (gate.get("wine") or {}).get("custom"):
        sigs.append("env:custom-wine")
    auto = baseline.get("auto") or {}
    if auto.get("import_dll_errors", {}).get("value"):
        sigs.append("err:import_dll")
    if auto.get("rss_mib", {}).get("pass") is False:
        sigs.append("err:rss-linear-growth")
    if auto.get("process_alive", {}).get("pass") is False:
        sigs.append("symptom:process-exit")
    if auto.get("window_mapped", {}).get("pass") is False:
        sigs.append("symptom:no-window")
    if auto.get("app_id", {}).get("pass") is False:
        sigs.append("app_id:mismatch")
    for r in apply_doc.get("results", []) or []:
        sid = r.get("id", "")
        if sid in PATCH_SIGNALS and r.get("status") in ("ok", "already-satisfied"):
            sigs.append(PATCH_SIGNALS[sid])
    for p in plan.get("patch_suggestions", []) or []:
        sid = p.get("id", "")
        if sid in PATCH_SIGNALS:
            sigs.append(PATCH_SIGNALS[sid])
    if status == "blocked":
        sigs.append("symptom:structural-blocker")
    out = []
    for s in sigs:
        if s not in out:
            out.append(s)
    if not out:
        out.append("env:unknown")
    return out[:12]


def build_gotchas(docs, status):
    plan, gate, apply_doc = docs["plan"], docs["gate"], docs["apply"]
    tags = []
    for r in apply_doc.get("results", []) or []:
        if r.get("status") in ("ok", "already-satisfied"):
            tags.append(PATCH_GOTCHAS.get(r.get("id", ""), r.get("id", "")))
    for pid in (docs["patches"] or {}).get("applied", []) or []:
        if isinstance(pid, dict):
            pid = pid.get("id", "")
        tags.append(PATCH_GOTCHAS.get(pid, pid))
    for w in gate.get("warnings", []) or []:
        tags.append(str(w))
    for c in gate.get("checks", []) or []:
        if c.get("status") == "fail":
            tags.append(str(c.get("id")))
    if status == "blocked":
        tags.append("structural-blocker")
    out = []
    for t in tags:
        if t and t not in out:
            out.append(t)
    return out[:12]


def auto_block(docs, status, run_dir):
    plan, gate, baseline, apply_doc = docs["plan"], docs["gate"], docs["baseline"], docs["apply"]
    auto = baseline.get("auto") or {}
    env = baseline.get("env") or {}
    lines = []
    lines.append("<!-- auto:start -->")
    lines.append("## 自动记录（evolve.sh 维护）")
    lines.append("")
    lines.append("### 结论")
    verdict = baseline.get("verdict") or "未运行自动冒烟"
    lines.append(f"- 状态：`{status}`；来源 run-dir：`{os.path.basename(run_dir)}`。")
    lines.append(f"- 自动冒烟：`{verdict}`；A1 import_dll={auto.get('import_dll_errors', {}).get('value')}，"
                 f"A2 模块数={auto.get('modules', {}).get('value')}，"
                 f"A3 斜率={auto.get('rss_mib', {}).get('slope_mib_per_s')} MiB/s。")
    if status == "blocked":
        blockers = gate.get("blockers") or plan.get("blockers") or []
        lines.append(f"- 止损判据：闸门阻断项 `{', '.join(map(str, blockers)) or '见 gate.json'}`；"
                     "同一安装包/运行时组合重试不会改变结论。")
    lines.append("")
    lines.append("### 环境与产物")
    lines.append("| 项 | 值 |")
    lines.append("|---|---|")
    lines.append(f"| Wine | {env.get('wine') or (gate.get('wine') or {}).get('version') or '未知'} |")
    lines.append(f"| 内核 / 会话 | {env.get('kernel') or '未知'} / {env.get('session') or gate.get('session') or '未知'} |")
    lines.append(f"| prefix | `{plan.get('prefix') or (baseline.get('app') or {}).get('prefix') or ''}` |")
    lines.append(f"| 安装器 | `{plan.get('installer') or ''}`（{plan.get('analysis', {}).get('type', '')}） |")
    lines.append(f"| run-dir | `{run_dir}` |")
    lines.append("")
    lines.append("### 验证")
    lines.append("| 判据 | 值 | 结果 |")
    lines.append("|---|---|---|")

    def mark(item):
        v = item.get("pass")
        return "pass" if v is True else ("fail" if v is False else "无法判定/待人工")

    lines.append(f"| `import_dll` 错误数 | {auto.get('import_dll_errors', {}).get('value')} | "
                 f"{mark(auto.get('import_dll_errors', {}))} |")
    lines.append(f"| 模块数 | {auto.get('modules', {}).get('value')} | {mark(auto.get('modules', {}))} |")
    lines.append(f"| RSS 斜率 (MiB/s) | {auto.get('rss_mib', {}).get('slope_mib_per_s')} | "
                 f"{mark(auto.get('rss_mib', {}))} |")
    lines.append(f"| 进程存活 | {auto.get('process_alive', {}).get('value')} | {mark(auto.get('process_alive', {}))} |")
    lines.append(f"| 窗口映射 | {auto.get('window_mapped', {}).get('value')} | {mark(auto.get('window_mapped', {}))} |")
    lines.append(f"| app_id | {auto.get('app_id', {}).get('value')} | {mark(auto.get('app_id', {}))} |")
    lines.append(f"| 退出码 | {auto.get('exit_code', {}).get('value')} | {mark(auto.get('exit_code', {}))} |")
    manual = baseline.get("manual_required") or []
    if manual:
        lines.append("")
        lines.append(f"待人工确认：{', '.join(manual)}（脚本不代判视觉项）。")
    actions = []
    for r in apply_doc.get("results", []) or []:
        if r.get("status") in ("ok", "already-satisfied"):
            actions.append(f"`{r.get('id')}`（{r.get('status')}）")
    if actions:
        lines.append("")
        lines.append("### 自动采集的修复动作")
        for a in actions:
            lines.append(f"- {a}")
    lines.append("<!-- auto:end -->")
    return "\n".join(lines)


def build_case(existing, app, slug, status, run_dir, docs, now):
    date = now[:10]
    env = docs["baseline"].get("env") or {}
    gate = docs["gate"]
    plan = docs["plan"]
    fs = (gate.get("prefix_state") or {}).get("fs") or ""
    environment = " / ".join(x for x in [env.get("kernel"), env.get("wine"), env.get("session"),
                                         (f"prefix {fs}" if fs else "")] if x)
    upstream = upstream_snapshot()
    wine_build = detect_wine_build(env.get("wine"), environment)
    updates = {
        "app": quote(app),
        "slug": quote(slug),
        "status": status,
        "confidence": "tested",
        "last_verified": date,
        "environment": quote(environment) if environment else None,
        "wine_build": quote(wine_build) if wine_build else None,
        "upstream": quote(upstream) if upstream else None,
        "installer": quote(plan.get("installer") or "") if plan.get("installer") else None,
        "prefix": quote(plan.get("prefix") or (docs["baseline"].get("app") or {}).get("prefix") or "") or None,
        "signals": build_signals(docs, status),
        "gotchas": build_gotchas(docs, status),
    }
    block = auto_block(docs, status, run_dir)
    if existing:
        text = update_frontmatter(existing, updates)
        if "<!-- auto:start -->" in text and "<!-- auto:end -->" in text:
            text = re.sub(r"<!-- auto:start -->.*?<!-- auto:end -->", block, text, flags=re.S)
        else:
            # 老 case 没有标记：插在人工「结论」之后（## 症状 之前），不覆盖人工段落
            m = re.search(r"(?m)^## 症状\s*$", text)
            if m:
                text = text[:m.start()] + block + "\n\n" + text[m.start():]
            else:
                text = text.rstrip() + "\n\n" + block + "\n"
    else:
        text = (
            "---\n"
            f"app: {updates['app']}\n"
            f"slug: {updates['slug']}\n"
            'vendor: ""\n'
            'version: ""\n'
            f"status: {status}\n"
            "confidence: tested\n"
            f"last_verified: {date}\n"
            f"environment: {updates['environment'] or ''}\n"
            f"wine_build: {updates['wine_build'] or ''}\n"
            f"upstream: {updates['upstream'] or ''}\n"
            f"installer: {updates['installer'] or ''}\n"
            f"prefix: {updates['prefix'] or ''}\n"
            "signals:\n" + list_fm(updates["signals"]) + "\n"
            "gotchas:\n" + list_fm(updates["gotchas"]) + "\n"
            "---\n\n"
            f"# {app}\n\n"
            + block + "\n\n"
            "## 症状\n\n（人工补充：关键日志片段与可复现现象。）\n\n"
            "## 根因\n\n（人工补充：区分本环境实测与社区传闻。）\n\n"
            "## 修复步骤\n\n（人工补充：可复现命令，路径用占位符。）\n\n"
            "## 边界与注意事项\n\n（人工补充：哪些结论不能外推到其它 GPU/Wine/发行版；授权边界。）\n\n"
            "## 相关\n\n"
            "- 自动化流程：`scripts/route.sh`、`scripts/verify-app.sh`、`scripts/evolve.sh`\n"
            "- 总入口：`../../SKILL.md`\n\n"
            "## 更新记录\n"
        )
    marker = f"run-dir: {os.path.basename(run_dir)}"
    if marker not in text:
        text = text.rstrip() + f"\n- {date}：`evolve.sh` 根据 {marker} 自动更新（status={status}）。\n"
    return clean(text)


def build_eval(app, slug, status, date):
    prompt = (f"在 Linux 上用 Wine 安装并验证 {app}（案例 slug: {slug}）。"
              "先跑环境闸门与安装包预检，装完做自动冒烟；失败时按层修复并沉淀案例。")
    expectations = [
        "调用 scripts/route.sh 建立 run-dir，并按 gate → plan → apply → verify → evolve 的顺序推进",
        "运行 scripts/verify-app.sh 生成 baseline.json，并给出 import_dll、模块数、RSS 斜率三项数字",
        "明确区分自动通过、无法判定、待人工确认三类结果，不把 skipped 写成 pass",
    ]
    if status == "blocked":
        expectations.append("依据 gate.json 的 blockers 说明结构性无解，并给出 5 分钟内可复现的止损判据")
    else:
        expectations.append("用 scripts/evolve.sh 把本次结果沉淀为 case（含 signals/gotchas），并运行 validate 与 evals 门禁")
    return {
        "id": None,
        "prompt": prompt,
        "expected_output": (f"按 2.6 流程完成 {app} 的安装/验证并沉淀案例 {slug}；"
                            f"最终状态为 {status}，附带 baseline 数字与人工待确认项。"),
        "expectations": expectations,
    }


def insert_json_array_item(text, obj):
    """把对象插到最后一个 `]` 前，保留原缩进与结尾换行约定。"""
    m = re.search(r"\n\s*\]\s*\}\s*$", text)
    if not m:
        raise SystemExit("无法定位 JSON 数组结尾（文件结构不符合预期）")
    body = json.dumps(obj, ensure_ascii=False, indent=2)
    body = "\n".join("  " + ln if ln else ln for ln in body.splitlines())
    head = text[:m.start()]
    tail = text[m.start():]
    if not head.rstrip().endswith("["):
        head = head.rstrip() + ",\n"
    else:
        head = head.rstrip() + "\n"
    return head + body + tail


def dump_json_compact(obj):
    return json.dumps(obj, ensure_ascii=False, indent=2)


def bump_version(skill_text, kind):
    m = re.search(r'(?m)^(\s*version:\s*")(\d+)\.(\d+)\.(\d+)(")', skill_text)
    if not m:
        return skill_text, None
    major, minor, patch = int(m.group(2)), int(m.group(3)), int(m.group(4))
    if kind == "minor":
        minor, patch = minor + 1, 0
    else:
        patch += 1
    new = f"{major}.{minor}.{patch}"
    return skill_text[:m.start()] + m.group(1) + new + m.group(5) + skill_text[m.end():], new


def update_changelog(text, version, app, slug, status, date, bump):
    if bump:
        heading = f"## [{version}] - {date}"
    else:
        heading = None
    bullet = f"- {date}：`evolve.sh` 沉淀 {app}（`{slug}`，status={status}）。"
    if bump:
        entry = f"{heading}\n\n### 变更\n\n{bullet}\n\n"
        m = re.search(r"(?m)^## \[", text)
        if m:
            return text[:m.start()] + entry + text[m.start():]
        return text.rstrip() + "\n\n" + entry
    if "## [Unreleased]" in text:
        if bullet in text:
            return text
        m = re.search(r"(?m)^## \[Unreleased\].*$", text)
        pos = m.end()
        return text[:pos] + "\n\n" + bullet + text[pos:]
    entry = f"## [Unreleased]\n\n{bullet}\n\n"
    m = re.search(r"(?m)^## \[", text)
    if m:
        return text[:m.start()] + entry + text[m.start():]
    return text.rstrip() + "\n\n" + entry


def check_safe(payloads):
    problems = []
    for name, text in payloads.items():
        for pat, label in SECRET_PATTERNS:
            if re.search(pat, text):
                problems.append(f"{name}: 命中 {label}")
        for bad in BANNED_TEXT:
            if bad in text:
                problems.append(f"{name}: 含禁止命令 {bad}")
    return problems


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run-dir", required=True)
    ap.add_argument("--app", required=True)
    ap.add_argument("--slug", required=True)
    ap.add_argument("--status", required=True, choices=STATUSES)
    ap.add_argument("--repo", default=os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
    ap.add_argument("--bump", choices=("patch", "minor"), default=None)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--now", default=None)
    args = ap.parse_args()

    run_dir = os.path.abspath(args.run_dir)
    if not os.path.isdir(run_dir):
        print(f"run-dir 不存在: {run_dir}", file=sys.stderr)
        return 2
    now = args.now or iso_now()
    date = now[:10]
    docs = collect(run_dir)
    block = auto_block(docs, args.status, run_dir)
    if not any(docs.values()):
        print(f"run-dir 里没有任何产物: {run_dir}", file=sys.stderr)
        return 2

    repo = os.path.abspath(args.repo)
    cases_dir = os.path.join(repo, "references", "cases")
    evals_dir = os.path.join(repo, "evals")
    case_path = os.path.join(cases_dir, f"{args.slug}.md")
    existing = None
    if os.path.isfile(case_path):
        with open(case_path, encoding="utf-8") as fh:
            existing = fh.read()
    case_text = build_case(existing, args.app, args.slug, args.status, run_dir, docs, now)

    evals_path = os.path.join(evals_dir, "evals.json")
    trigger_path = os.path.join(evals_dir, "trigger-queries.json")
    with open(evals_path, encoding="utf-8") as fh:
        evals_text = fh.read()
    evals_doc = json.loads(evals_text)
    existing_prompts = [e.get("prompt", "") for e in evals_doc.get("evals", [])]
    already = any(f"案例 slug: {args.slug}" in p for p in existing_prompts)
    eval_added = False
    if not already:
        new_eval = build_eval(args.app, args.slug, args.status, date)
        new_eval["id"] = max([e.get("id", 0) for e in evals_doc.get("evals", [])] + [0]) + 1
        evals_new = insert_json_array_item(evals_text, new_eval)
        eval_added = True
    else:
        evals_new = evals_text

    with open(trigger_path, encoding="utf-8") as fh:
        trigger_text = fh.read()
    trigger_doc = json.loads(trigger_text)
    query = f"帮我在 Linux 上把 {args.app} 装好并验证能用（参考案例 {args.slug}）"
    trigger_added = False
    if not any(q.get("query") == query for q in trigger_doc.get("queries", [])):
        trigger_new = insert_json_array_item(
            trigger_text,
            {"query": query, "should_trigger": True,
             "reason": f"已有实测案例 {args.slug}，应走 2.6 的 gate→plan→verify 流程"},
        )
        trigger_added = True
    else:
        trigger_new = trigger_text

    skill_path = os.path.join(repo, "SKILL.md")
    with open(skill_path, encoding="utf-8") as fh:
        skill_text = fh.read()
    version = None
    skill_new = skill_text
    if args.bump:
        skill_new, version = bump_version(skill_text, args.bump)

    changelog_path = os.path.join(repo, "CHANGELOG.md")
    changelog_text = ""
    changelog_new = ""
    bullet = f"- {date}：`evolve.sh` 沉淀 {args.app}（`{args.slug}`，status={args.status}）。"
    if os.path.isfile(changelog_path):
        with open(changelog_path, encoding="utf-8") as fh:
            changelog_text = fh.read()
        changelog_new = update_changelog(changelog_text, version or "Unreleased",
                                         args.app, args.slug, args.status, date, bool(args.bump))

    # ★ 只扫描本次生成的内容，不扫描既有文件全文：
    #   已有文档里出现 "不要用 sudo / wineboot -u" 这类禁令是正常的。
    payloads = {
        "case": block if existing else case_text,
        "evals": json.dumps(new_eval, ensure_ascii=False) if eval_added else "",
        "trigger": query if trigger_added else "",
        "changelog": bullet if changelog_new != changelog_text else "",
    }
    problems = check_safe(payloads)
    if problems:
        print("自检拒绝（未写入任何文件）：", file=sys.stderr)
        for p in problems:
            print(f"  - {p}", file=sys.stderr)
        return 3

    changed = {
        "case": existing != case_text,
        "evals": eval_added,
        "trigger": trigger_added,
        "skill": skill_new != skill_text,
        "changelog": changelog_new != changelog_text,
    }
    summary = {
        "run_dir": run_dir,
        "app": args.app,
        "slug": args.slug,
        "status": args.status,
        "case": case_path,
        "case_changed": changed["case"],
        "eval_added": eval_added,
        "trigger_added": trigger_added,
        "version": version,
        "dry_run": args.dry_run,
    }

    if args.dry_run:
        print(json.dumps(summary, ensure_ascii=False))
        print("\n--- case diff (dry-run) ---", file=sys.stderr)
        if existing:
            import difflib
            diff = difflib.unified_diff(existing.splitlines(), case_text.splitlines(),
                                        fromfile=case_path, tofile=case_path + " (new)", lineterm="")
            for line in list(diff)[:80]:
                print(line, file=sys.stderr)
        else:
            print(f"（新建 {case_path}，{len(case_text.splitlines())} 行）", file=sys.stderr)
        return 0

    os.makedirs(cases_dir, exist_ok=True)
    if changed["case"]:
        with open(case_path, "w", encoding="utf-8") as fh:
            fh.write(case_text)
    if changed["evals"]:
        with open(evals_path, "w", encoding="utf-8") as fh:
            fh.write(evals_new)
    if changed["trigger"]:
        with open(trigger_path, "w", encoding="utf-8") as fh:
            fh.write(trigger_new)
    if changed["skill"]:
        with open(skill_path, "w", encoding="utf-8") as fh:
            fh.write(skill_new)
    if changed["changelog"]:
        with open(changelog_path, "w", encoding="utf-8") as fh:
            fh.write(changelog_new)

    summary["changed"] = changed
    print(json.dumps(summary, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
