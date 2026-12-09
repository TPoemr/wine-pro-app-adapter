#!/usr/bin/env python3
"""plan-engine.py —— 把「预检事实 + 规则 + 闸门 + 案例 + 资料」合成 plan.json。

纯计算：不读环境、不写 prefix、不执行任何外部命令。输入全是文件，输出一个 JSON。
这样做的好处是 plan 可复算、可 diff、可在 dry-run 里反复跑而不碰机器。

用法：
  plan-engine.py --facts facts.json --out plan.json \
      [--rules scripts/data/plan-rules.json] [--patches scripts/data/patches.json] \
      [--app "<软件名>"] [--slug <slug>] [--installer <路径>] [--prefix <路径>] \
      [--custom-wine 0|1] [--neutron-prefix 0|1] \
      [--gate gate.json] [--cases cases.json] [--research research.json]

退出码：0 成功；2 参数或输入文件错误。
"""
import argparse
import datetime
import fnmatch
import json
import os
import sys


def load_json(path, what):
    if not path:
        return None
    if not os.path.isfile(path):
        print(f"  ❌ 缺 {what}: {path}", file=sys.stderr)
        sys.exit(2)
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except Exception as exc:  # noqa: BLE001 - 任何解析失败都按输入错误处理
        print(f"  ❌ {what} 不是合法 JSON: {path}（{exc}）", file=sys.stderr)
        sys.exit(2)


def norm(text):
    return (text or "").strip().lower()


def rule_hits(rule, facts):
    """返回该规则命中的证据列表；空列表表示不适用。"""
    match = rule.get("match") or {}
    hits = set()
    imports = [norm(x) for x in (facts.get("imports") or [])]
    for pattern in match.get("import_glob") or []:
        pat = norm(pattern)
        for imp in imports:
            if fnmatch.fnmatch(imp, pat):
                hits.add(imp)
    inst = facts.get("installer", {}).get("type")
    if match.get("installer") and match["installer"] == inst:
        hits.add(f"installer:{inst}")
    arch = facts.get("arch")
    if match.get("arch") and match["arch"] == arch:
        hits.add(f"arch:{arch}")
    return sorted(hits)


def resolve_placeholders(text, context):
    """把 {prefix} / {prefix_name} 换成真实值，让 plan.json 可以直接照着执行。"""
    if not isinstance(text, str) or "{" not in text:
        return text
    prefix = context.get("prefix") or ""
    name = os.path.basename(prefix.rstrip("/")) if prefix else ""
    return text.replace("{prefix}", prefix).replace("{prefix_name}", name)


def step_from_rule(rule, evidence, context):
    action = rule.get("action") or {}
    kind = action.get("kind", "manual")
    step = {
        "id": rule["id"],
        "action": kind,
        "layer": rule.get("layer", 0),
        "confidence": rule.get("confidence", "unknown"),
        "why": rule.get("why", ""),
        "evidence": evidence,
        "status": "pending",
    }
    for key in ("cmd", "verb", "dll", "version", "note"):
        if key in action:
            step[key] = resolve_placeholders(action[key], context)

    skip = rule.get("skip_if") or {}
    reason = None
    if skip.get("custom_wine") and (context["custom_wine"] or context["neutron_prefix"]):
        why = skip.get("reason", "定制 Wine 已处理")
        if context["neutron_prefix"] and not context["custom_wine"]:
            why = f"{why}（判定依据：prefix 由 Neutron 管理）"
        reason = why
    elif skip.get("neutron_prefix") and context["neutron_prefix"]:
        reason = skip.get("reason", "Neutron prefix 已处理")

    if kind == "blocker":
        step["status"] = "blocked"
    elif kind == "manual":
        step["status"] = "manual"
    elif reason:
        step["status"] = "skipped"
        step["skip_reason"] = reason
    return step


def patch_suggestions(patches, gate):
    """闸门警告 → 建议补丁（只建议，不自动应用）。"""
    if not gate:
        return []
    warn_ids = set(gate.get("warnings") or [])
    if gate.get("stale_paths"):
        warn_ids.add("stale-paths")
    out = []
    for patch in patches or []:
        trigger = patch.get("trigger") or {}
        wanted = set(trigger.get("gate_warning") or [])
        if not wanted or not (wanted & warn_ids):
            continue
        out.append({
            "id": patch["id"],
            "tier": patch.get("tier"),
            "title": patch.get("title", ""),
            "why": patch.get("source", ""),
            "requires_confirm": bool(patch.get("requires_confirm")),
            "side_effects": patch.get("side_effects", ""),
        })
    return out


def case_notes(cases):
    notes = []
    for case in cases or []:
        slug = case.get("slug", "?")
        status = case.get("status", "?")
        notes.append(f"命中案例 {slug}（{status}，得分 {case.get('score', 0)}）")
        for warn in case.get("warnings") or []:
            notes.append(f"案例 {slug} 环境差异：{warn}")
        for gotcha in case.get("gotchas") or []:
            notes.append(f"案例 {slug} 坑点：{gotcha}")
    return notes


def main():
    ap = argparse.ArgumentParser(description="合成 plan.json")
    ap.add_argument("--facts", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--rules", default=None)
    ap.add_argument("--patches", default=None)
    ap.add_argument("--app", default="")
    ap.add_argument("--slug", default="")
    ap.add_argument("--installer", default="")
    ap.add_argument("--prefix", default="")
    ap.add_argument("--custom-wine", default="0")
    ap.add_argument("--neutron-prefix", default="0")
    ap.add_argument("--gate", default=None)
    ap.add_argument("--cases", default=None)
    ap.add_argument("--research", default=None)
    args = ap.parse_args()

    here = os.path.dirname(os.path.abspath(__file__))
    rules_path = args.rules or os.path.join(here, "..", "data", "plan-rules.json")
    patches_path = args.patches or os.path.join(here, "..", "data", "patches.json")

    facts = load_json(args.facts, "facts")
    rules_doc = load_json(rules_path, "plan-rules")
    patches_doc = load_json(patches_path, "patches")
    gate = load_json(args.gate, "gate.json") if args.gate else None
    cases_doc = load_json(args.cases, "cases.json") if args.cases else None
    research = load_json(args.research, "research.json") if args.research else None

    context = {
        "prefix": args.prefix,
        "custom_wine": args.custom_wine == "1",
        "neutron_prefix": args.neutron_prefix == "1",
        "wine_version": (gate or {}).get("wine", {}).get("version", ""),
        "prefix_arch": (gate or {}).get("prefix_state", {}).get("arch", ""),
        "prefix_fs": (gate or {}).get("prefix_state", {}).get("fs", ""),
        "free_gb": (gate or {}).get("prefix_state", {}).get("free_gb", ""),
    }

    steps = []
    for rule in rules_doc.get("rules", []):
        evidence = rule_hits(rule, facts)
        if not evidence:
            continue
        steps.append(step_from_rule(rule, evidence, context))

    steps.sort(key=lambda s: (s["layer"], s["id"]))
    blockers = [s for s in steps if s["status"] == "blocked"]
    manual = [s for s in steps if s["status"] == "manual"]
    skipped = [s for s in steps if s["status"] == "skipped"]
    runnable = [s for s in steps if s["status"] == "pending"]

    cases = (cases_doc or {}).get("matches", []) if isinstance(cases_doc, dict) else (cases_doc or [])
    notes = []
    notes.extend((facts.get("notes") or []))
    notes.extend(case_notes(cases))
    if gate:
        for check in gate.get("checks", []):
            if check.get("status") == "warn":
                notes.append(f"闸门警告 {check['id']}：{check.get('detail', '')}")

    plan = {
        "schema": 1,
        "created": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
        "app": args.app or (facts.get("app") or ""),
        "slug": args.slug,
        "installer": args.installer or facts.get("installer", {}).get("path", ""),
        "prefix": args.prefix,
        "context": context,
        "analysis": {
            "type": facts.get("installer", {}).get("type", ""),
            "type_desc": facts.get("installer", {}).get("type_desc", ""),
            "arch": facts.get("arch", ""),
            "dotnet": bool(facts.get("dotnet")),
            "extracted": bool(facts.get("extracted")),
            "files": facts.get("files", 0),
            "pe_files": facts.get("pe_files", 0),
            "imports_analyzed": facts.get("imports_analyzed", 0),
            "main_pe": facts.get("main_pe", ""),
        },
        "steps": steps,
        "runnable": [s["id"] for s in runnable],
        "manual": [s["id"] for s in manual],
        "skipped": [s["id"] for s in skipped],
        "blockers": [s["id"] for s in blockers],
        "patch_suggestions": patch_suggestions(patches_doc.get("patches", []), gate),
        "cases": cases,
        "research": research or {},
        "notes": notes,
    }

    tmp = args.out + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(plan, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    os.replace(tmp, args.out)

    print(f"  步骤 {len(steps)} 条：可执行 {len(runnable)} / 人工 {len(manual)} / 跳过 {len(skipped)} / 阻断 {len(blockers)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
