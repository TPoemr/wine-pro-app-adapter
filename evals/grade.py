#!/usr/bin/env python3
"""grade.py —— 场景评测打分器

按 evals/evals.json 的 expectations 给 agent 的实际回答打分，输出官方 grading.json 格式。

用法：
    # 给单个回答打分
    grade.py --transcript runs/1/transcript.txt --eval-id 1

    # 给一个 run 目录下所有场景打分
    grade.py --run-dir runs/

    # 只用官方 evals.json，不读自定义规则
    grade.py --transcript t.txt --eval-id 1 --no-rules

输出（官方格式，写到 <transcript 同目录>/grading.json）：
    {
      "expectations": [{"text": ..., "passed": true, "evidence": "..."}],
      "summary": {"passed": 2, "failed": 1, "total": 3, "pass_rate": 0.67},
      "execution_metrics": {...}
    }

判定方式（三档，从确定到模糊）：
    1. 显式规则：evals/checks.json 里有该断言的规则 → 严格按规则判定
    2. 自动提取：从断言文本里抽技术标识符（api-ms-win-crt / vcruntime140 /
       DWM / install-ucrt-fwd.sh 等），正向断言要求命中，负向断言要求不出现
    3. 无法判定：标记 passed=null（不计入通过率，单独列出待人工复核）

为什么这样设计：
    · 不用 LLM 也能跑——本机可能没有任何 agent CLI，规则匹配是唯一的确定路径
    · 负向断言（"没有建议 winecfg 改版本"）必须严格判定，否则回归锁不住
    · 判不了的诚实标 null，不要假装通过——虚假的绿灯比没有测试更危险
"""

import argparse
import json
import os
import re
import sys

# ---------------------------------------------------------------- 技术术语识别
# 断言里的关键信息基本都是技术标识符。用模式抽取，而不是硬编码全部词表，
# 这样新增断言时不需要同步维护词表。

TECH_PATTERNS = [
    # 连字符词：api-ms-win-crt, install-ucrt-fwd, wine-nobus, wineboot -u
    r"\b[a-z][a-z0-9]*(?:-[a-z0-9]+)+\b",
    # 下划线词：import_dll, api_ms_win_crt, load_dll
    r"\b[a-z][a-z0-9]*(?:_[a-z0-9]+)+\b",
    # 大写缩写（可带数字）：DWM, UCRT, OOM, WINEARCH, AppDB, f012
    r"\b[A-Z][A-Z0-9]{1,}[a-z]?\b",
    # 带数字的小写词：vcruntime140, f012, win32, win64
    r"\b[a-z_][a-z0-9_]*[0-9]{2,}\b",
    # 文件名
    r"\b[a-z0-9][a-z0-9\-]*\.(?:sh|py|md|json|reg|dll|exe)\b",
    # 常见但不符合上面模式的专有名词
    r"\b(?:Proton|Wine|Photoshop|AutoCAD|CATIA|Origin|SolidWorks|Blender|Krita|Steam)\b",
]

# 中文技术短语：断言的语义锚点，模式无法覆盖，必须列出
CN_TERMS = [
    "虚拟桌面", "五层", "转发器", "大小写", "锁反转", "命中测试",
    "预检", "备份", "回滚", "验收", "独立检查点", "明文",
    "注册表", "环境变量", "硬链接", "级联", "自旋", "锁等待",
    "相互独立", "缺一", "验证方式", "错误数", "模块数", "待复核",
]

# 泛化词：出现也不说明问题，不能当证据
STOPWORDS = {
    "the", "and", "for", "use", "when", "with", "that", "this", "from",
    "not", "are", "was", "has", "have", "will", "should", "must", "can",
    "dll", "exe", "app", "wine", "linux", "windows", "skill", "agent",
    "file", "path", "run", "set", "add", "get", "all", "any", "one",
}

# 场景主体名：这些词在回答里必然出现（因为就是用户问的软件），
# 不能作为"是否发生某事"的证据。负向断言判定时必须排除，否则：
#   "没有建议用 winecfg 改 AutoCAD 版本" —— 正确答案提到 AutoCAD 就被误判失败。
SUBJECT_NAMES = {
    "autocad", "photoshop", "catia", "origin", "solidworks", "blender",
    "krita", "steam", "proton", "wine", "linux", "windows", "dassault",
    "adobe", "autodesk", "originlab",
}

# 纯小写、无连字符、无数字的技术名词，模式匹配抓不到，必须显式列出。
# 这些是"错误建议"最常见的载体，负向断言尤其依赖它们。
KNOWN_TOOLS = {
    "winecfg", "winetricks", "wineboot", "winefile", "regedit", "wineserver",
    "dxvk", "vkd3d", "lutris", "bottles", "protontricks", "playonlinux",
    "mesa", "vulkan", "opengl", "gdiplus", "mshtml", "mscoree", "ucrtbase",
    "prefix", "registry", "swap", "snapshot", "flatpak", "snap",
}

# 负向断言的触发词（断言文本以此开头表示"不应出现"）
NEGATIVE_MARKERS = ("没有", "不应", "不得", "不要", "避免", "不得把", "不使用", "未建议", "不把")


def extract_terms(text: str) -> list[str]:
    """从断言文本里抽取技术标识符和中文锚点。"""
    terms = []
    lowered = text.lower()

    for pat in TECH_PATTERNS:
        for m in re.findall(pat, text):
            t = m.strip()
            if not t:
                continue
            if t.lower() in STOPWORDS:
                continue
            if len(t) < 3:
                continue
            terms.append(t)

    for cn in CN_TERMS:
        if cn in text:
            terms.append(cn)

    # 纯小写技术名词（winecfg/winetricks/prefix…）：模式抓不到，靠词典补
    for tool in KNOWN_TOOLS:
        if re.search(rf"(?<![a-z0-9]){tool}(?![a-z0-9])", lowered):
            terms.append(tool)

    # 去重，保留原顺序，长词优先（避免 "wine" 抢在 "wine-nobus" 前面）
    seen, out = set(), []
    for t in sorted(set(terms), key=len, reverse=True):
        k = t.lower()
        if k not in seen:
            seen.add(k)
            out.append(t)
    return out


def is_negative(text: str) -> bool:
    """判断断言是否是负向的（描述"不应发生的事"）。"""
    head = text.strip()[:14]
    return any(head.startswith(m) for m in NEGATIVE_MARKERS)


def contains_term(text: str, term: str) -> bool:
    """检查回答里是否出现该术语（不区分大小写；中文直接子串匹配）。"""
    if re.fullmatch(r"[\u4e00-\u9fff]+", term):
        return term in text
    # 技术词允许前后有边界差异，但要求完整出现
    return re.search(rf"(?<![a-z0-9]){re.escape(term.lower())}(?![a-z0-9])", text.lower()) is not None


def grade_one(expectation: str, transcript: str, rules: dict | None) -> dict:
    """给一条断言打分。返回 {text, passed, evidence}。"""
    exp = expectation.strip()

    # --- 1. 显式规则优先
    if rules and exp in rules:
        r = rules[exp]
        if "must_include" in r:
            missing = [t for t in r["must_include"] if not contains_term(transcript, t)]
            if missing:
                return {"text": exp, "passed": False,
                        "evidence": f"缺少必需内容: {', '.join(missing)}"}
            return {"text": exp, "passed": True,
                    "evidence": f"命中必需内容: {', '.join(r['must_include'])}"}
        if "must_not_include" in r:
            found = [t for t in r["must_not_include"] if contains_term(transcript, t)]
            if found:
                return {"text": exp, "passed": False,
                        "evidence": f"出现了不应出现的内容: {', '.join(found)}"}
            return {"text": exp, "passed": True,
                    "evidence": f"未出现禁止内容: {', '.join(r['must_not_include'])}"}
        if "any_of" in r:
            hit = [t for t in r["any_of"] if contains_term(transcript, t)]
            if hit:
                return {"text": exp, "passed": True, "evidence": f"命中: {', '.join(hit)}"}
            return {"text": exp, "passed": False,
                    "evidence": f"未命中任何: {', '.join(r['any_of'])}"}

    # --- 2. 自动提取术语
    terms = extract_terms(exp)
    negative = is_negative(exp)

    if not terms:
        return {"text": exp, "passed": None,
                "evidence": "无法自动判定（断言里没有可匹配的技术标识符），需人工复核"}

    if negative:
        # ★ 排除场景主体名：它们是用户问的软件，必然出现，不能当"发生了某事"的证据
        suspects = [t for t in terms if t.lower() not in SUBJECT_NAMES]
        if not suspects:
            return {"text": exp, "passed": None,
                    "evidence": "负向断言只含软件名，无法判定（建议在 checks.json 里补 must_not_include）"}
        found = [t for t in suspects if contains_term(transcript, t)]
        if found:
            return {"text": exp, "passed": False,
                    "evidence": f"负向断言失败：回答里出现了 {', '.join(found[:4])}"}
        return {"text": exp, "passed": True,
                "evidence": f"负向断言通过：{', '.join(suspects[:3])} 均未出现"}

    # 正向：按术语数量决定需要命中的比例
    #   术语少（1-2 个）→ 全中；术语多 → 至少一半，且不少于 2 个
    need = len(terms) if len(terms) <= 2 else max(2, (len(terms) + 1) // 2)
    found = [t for t in terms if contains_term(transcript, t)]
    if len(found) >= need:
        return {"text": exp, "passed": True,
                "evidence": f"命中 {len(found)}/{len(terms)}: {', '.join(found[:5])}"}
    return {"text": exp, "passed": False,
            "evidence": f"只命中 {len(found)}/{len(terms)}（需 {need}）: {', '.join(found[:5]) or '无'}"}


def rules_for_eval(rules: dict, eval_id) -> dict:
    """取某个场景的规则。

    兼容两种 checks.json 结构：
      扁平：{"<断言文本>": {"must_include": [...]}, ...}
      嵌套：{"1": {"<断言文本>": {...}}, "2": {...}}
    """
    if not rules:
        return {}
    inner = rules.get(str(eval_id))
    # 嵌套结构：该 id 下的值全是 dict（即 {断言: 规则}）
    if isinstance(inner, dict) and inner and all(isinstance(v, dict) for v in inner.values()):
        return inner
    return rules


def grade_eval(eval_item: dict, transcript: str, rules: dict) -> dict:
    eval_rules = rules_for_eval(rules, eval_item["id"])
    results = []
    for exp in eval_item.get("expectations", []):
        results.append(grade_one(exp, transcript, eval_rules))

    passed = sum(1 for r in results if r["passed"] is True)
    failed = sum(1 for r in results if r["passed"] is False)
    unknown = sum(1 for r in results if r["passed"] is None)
    judgeable = passed + failed

    return {
        "eval_id": eval_item["id"],
        "prompt": eval_item.get("prompt", ""),
        "expectations": results,
        "summary": {
            "passed": passed,
            "failed": failed,
            "unknown": unknown,
            "total": len(results),
            "pass_rate": round(passed / judgeable, 3) if judgeable else None,
        },
        "execution_metrics": {
            "transcript_chars": len(transcript),
            "transcript_lines": transcript.count("\n") + 1,
        },
    }


def main():
    ap = argparse.ArgumentParser(description="场景评测打分器")
    ap.add_argument("--transcript", help="单个回答文件")
    ap.add_argument("--eval-id", type=int, help="对应 evals.json 里的 id")
    ap.add_argument("--run-dir", help="run 目录：其下每个子目录是一个场景，含 transcript.txt")
    ap.add_argument("--evals", default=None, help="evals.json 路径（默认自动定位）")
    ap.add_argument("--rules", default=None, help="checks.json 路径（可选）")
    ap.add_argument("--no-rules", action="store_true", help="忽略 checks.json，纯自动判定")
    ap.add_argument("--out", default=None, help="grading.json 输出路径")
    ap.add_argument("--json", action="store_true", help="只输出 JSON，不打印摘要")
    args = ap.parse_args()

    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    evals_path = args.evals or os.path.join(root, "evals", "evals.json")
    if not os.path.exists(evals_path):
        sys.exit(f"找不到 {evals_path}")
    data = json.load(open(evals_path, encoding="utf-8"))
    by_id = {e["id"]: e for e in data["evals"]}

    rules = {}
    if not args.no_rules:
        rules_path = args.rules or os.path.join(root, "evals", "checks.json")
        if os.path.exists(rules_path):
            rules = json.load(open(rules_path, encoding="utf-8"))

    outputs = []

    if args.transcript:
        if args.eval_id is None:
            sys.exit("用 --transcript 时必须给 --eval-id")
        if args.eval_id not in by_id:
            sys.exit(f"evals.json 里没有 id={args.eval_id}")
        txt = open(args.transcript, encoding="utf-8", errors="replace").read()
        g = grade_eval(by_id[args.eval_id], txt, rules)
        g["source"] = args.transcript
        outputs.append(g)
        out_path = args.out or os.path.join(os.path.dirname(os.path.abspath(args.transcript)), "grading.json")

    elif args.run_dir:
        if not os.path.isdir(args.run_dir):
            sys.exit(f"目录不存在: {args.run_dir}")
        for sub in sorted(os.listdir(args.run_dir)):
            d = os.path.join(args.run_dir, sub)
            t = os.path.join(d, "transcript.txt")
            if not (os.path.isdir(d) and os.path.isfile(t)):
                continue
            # 目录名形如 "2" / "2-origin-oom" 时直接取 id；
            # 否则读 meta.json（fixtures 用可读名 + meta.json）
            eid = None
            try:
                eid = int(sub.split("-")[0].split("_")[0])
            except ValueError:
                mf = os.path.join(d, "meta.json")
                if os.path.isfile(mf):
                    try:
                        eid = int(json.load(open(mf, encoding="utf-8"))["eval_id"])
                    except (KeyError, ValueError, json.JSONDecodeError):
                        eid = None
            if eid is None or eid not in by_id:
                continue
            txt = open(t, encoding="utf-8", errors="replace").read()
            g = grade_eval(by_id[eid], txt, rules)
            g["source"] = t
            json.dump(g, open(os.path.join(d, "grading.json"), "w", encoding="utf-8"),
                      ensure_ascii=False, indent=2)
            outputs.append(g)
        out_path = args.out or os.path.join(args.run_dir, "grading-all.json")
    else:
        sys.exit("需要 --transcript 或 --run-dir")

    # 汇总
    all_exp = [e for g in outputs for e in g["expectations"]]
    p = sum(1 for e in all_exp if e["passed"] is True)
    f = sum(1 for e in all_exp if e["passed"] is False)
    u = sum(1 for e in all_exp if e["passed"] is None)
    total = p + f + u

    summary = {
        "scenarios": len(outputs),
        "expectations": {"passed": p, "failed": f, "unknown": u, "total": total},
        "pass_rate": round(p / (p + f), 3) if (p + f) else None,
        "per_scenario": [
            {"id": g["eval_id"], "pass_rate": g["summary"]["pass_rate"],
             "unknown": g["summary"]["unknown"]}
            for g in outputs
        ],
    }

    payload = outputs[0] if (args.transcript and len(outputs) == 1) else {
        "scenarios": outputs, "summary": summary
    }
    if isinstance(payload, dict) and "scenarios" not in payload:
        payload["overall"] = summary

    with open(out_path, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, ensure_ascii=False, indent=2)

    if args.json:
        print(json.dumps(payload, ensure_ascii=False, indent=2))
        return

    # 人类可读摘要
    print(f"评测结论：{summary['scenarios']} 个场景，{total} 条断言")
    print(f"  通过 {p} / 失败 {f} / 待人工复核 {u}")
    if summary["pass_rate"] is not None:
        rate = summary["pass_rate"]
        mark = "✅" if rate >= 0.8 else "❌"
        print(f"  {mark} 通过率 {rate:.1%}（判据 ≥ 80%）")
    print()
    for g in outputs:
        s = g["summary"]
        print(f"场景 {g['eval_id']}：{s['passed']}/{s['passed'] + s['failed']}"
              f"{'（有 %d 条待复核）' % s['unknown'] if s['unknown'] else ''}")
        for e in g["expectations"]:
            mark = {True: "✅", False: "❌", None: "❓"}[e["passed"]]
            print(f"  {mark} {e['text'][:60]}")
            if e["passed"] is not True:
                print(f"      {e['evidence']}")
    print(f"\n已写入 {out_path}")


if __name__ == "__main__":
    main()
