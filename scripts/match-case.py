#!/usr/bin/env python3
"""match-case.py —— 按信号给实测案例打分排序，告诉 agent「该读哪个 case」。

为什么不用软件名精确匹配：真实场景里软件名写法千差万别（"Au 2025" / "Adobe Audition
2025 v25.6"），而真正决定处置方式的是**信号**——导入表里缺什么、安装器什么类型、
32 位还是 64 位、出现过什么症状。所以打分以信号为主，软件名只做加权。

权重：
  软件名互相包含      +5
  厂商命中            +2
  信号精确相等        +3
  信号 glob 互相匹配  +2
  状态为 broken/blocked +2（失败案例比成功案例更值钱，能省掉一整晚试错）
  状态为 working/partial +1
  180 天内复验过      +1（否则给"可能过期"警告）

用法：
  match-case.py --facts facts.json --app "Adobe Audition 2025" [--symptom oom-linear-growth ...]
                [--custom-wine 1] [--prefix-fs ext4] [--session wayland] [--wine-version "..."]
                [--cases-dir references/cases] [--top 5] [--json] [--out cases.json]

退出码：0 完成（没有命中也是 0）；2 参数错误。
"""
import argparse
import datetime
import fnmatch
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib.wpa import load_cases  # noqa: E402

STALE_DAYS = 180


def norm(text):
    return (text or "").strip().lower()


def fact_signals(facts, args):
    """从预检事实 + 命令行上下文生成候选信号。"""
    sigs = set()
    for imp in (facts or {}).get("imports") or []:
        sigs.add(f"import:{norm(imp)}")
    inst = ((facts or {}).get("installer") or {}).get("type")
    if inst:
        sigs.add(f"installer:{inst}")
    arch = (facts or {}).get("arch")
    if arch and arch != "unknown":
        sigs.add(f"arch:{arch}")
    if (facts or {}).get("dotnet"):
        sigs.add("import:mscoree")
    if args.custom_wine == "1":
        sigs.add("stack:custom-wine")
        sigs.add("stack:neutron")
    else:
        sigs.add("stack:standard-wine")
    if args.prefix_fs:
        sigs.add(f"fs:{norm(args.prefix_fs)}")
    if args.session:
        sigs.add(f"session:{norm(args.session)}")
    for sym in args.symptom or []:
        sigs.add(f"symptom:{norm(sym)}")
    return sigs


def signal_score(case_sig, fact_sigs):
    """返回 (分值, 命中的事实信号列表)。"""
    cs = norm(case_sig)
    hits = []
    score = 0
    for fs in fact_sigs:
        if fs == cs:
            hits.append(fs)
            score = max(score, 3)
        elif fnmatch.fnmatch(fs, cs) or fnmatch.fnmatch(cs, fs):
            hits.append(fs)
            score = max(score, 2)
    return score, hits


def env_warnings(case, args):
    warns = []
    env = norm(case.get("environment", ""))
    prefix = norm(case.get("prefix", ""))
    if "neutron" in env and args.custom_wine == "0":
        warns.append("案例在 Neutron 上验证，当前是标准 Wine：natives/override 结论不可直接套用")
    if "neutron" not in env and args.custom_wine == "1":
        warns.append("案例在标准 Wine 上验证，当前是定制 Wine：wineboot -u 与 native 语义不同")
    if args.prefix_fs and "ntfs" in prefix and args.prefix_fs not in ("ntfs", "ntfs3", "fuseblk"):
        warns.append(f"案例 prefix 在 ntfs3 上验证，当前是 {args.prefix_fs}：大小写结论可能相反")
    if args.prefix_fs in ("ntfs", "ntfs3", "fuseblk") and "ext4" in prefix:
        warns.append("案例 prefix 在 ext4 上验证，当前在 ntfs3：DLL 大小写与 exec 语义会变")
    if args.session and args.session in ("x11", "wayland") and args.session not in env:
        warns.append(f"案例会话类型与当前不同（当前 {args.session}）：app_id/窗口结论要重验")
    return warns


def freshness(case):
    raw = (case.get("last_verified") or "").strip()
    try:
        when = datetime.date.fromisoformat(raw)
    except ValueError:
        return 0, f"last_verified 无法解析: {raw or '（空）'}"
    age = (datetime.date.today() - when).days
    if age > STALE_DAYS:
        return 0, f"案例已 {age} 天未复验（>{STALE_DAYS} 天），结论可能随 Wine/软件版本失效"
    return 1, None


def score_case(case, args, fact_sigs):
    score = 0
    relevance = 0
    hit_signals = []
    app_q = norm(args.app)
    app_c = norm(case.get("app", ""))
    slug_c = norm(case.get("slug", ""))
    if app_q and app_c and (app_c in app_q or app_q in app_c):
        score += 5
        relevance += 5
    elif app_q and slug_c and slug_c.split("-")[0] in app_q:
        score += 3
        relevance += 3
    vendor = norm(case.get("vendor", ""))
    if vendor and app_q and vendor in app_q:
        score += 2
        relevance += 2

    for sig in case.get("signals") or []:
        pts, hits = signal_score(sig, fact_sigs)
        if pts:
            score += pts
            relevance += pts
            hit_signals.append({"case_signal": sig, "matched": sorted(set(hits))})

    status = norm(case.get("status", ""))
    if status in ("broken", "blocked"):
        score += 2
    elif status in ("working", "partial"):
        score += 1

    fresh_pts, stale_warn = freshness(case)
    score += fresh_pts

    warnings = env_warnings(case, args)
    if stale_warn:
        warnings.append(stale_warn)

    return {
        "slug": case.get("slug", ""),
        "app": case.get("app", ""),
        "version": case.get("version", ""),
        "status": case.get("status", ""),
        "score": score,
        "relevance": relevance,
        "signals_hit": hit_signals,
        "warnings": warnings,
        "gotchas": case.get("gotchas") or [],
        "file": os.path.join("references", "cases", case.get("_file", "")),
    }


def main():
    ap = argparse.ArgumentParser(description="按信号给实测案例打分")
    ap.add_argument("--facts", default=None)
    ap.add_argument("--app", default="")
    ap.add_argument("--symptom", action="append", default=[])
    ap.add_argument("--custom-wine", default="0")
    ap.add_argument("--prefix-fs", default="")
    ap.add_argument("--session", default="")
    ap.add_argument("--wine-version", default="")
    ap.add_argument("--cases-dir", default=None)
    ap.add_argument("--top", type=int, default=5)
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--out", default=None)
    args = ap.parse_args()

    if args.top < 1:
        print("  ❌ --top 必须 ≥ 1", file=sys.stderr)
        return 2

    facts = {}
    if args.facts:
        if not os.path.isfile(args.facts):
            print(f"  ❌ facts 不存在: {args.facts}", file=sys.stderr)
            return 2
        try:
            with open(args.facts, encoding="utf-8") as fh:
                facts = json.load(fh)
        except Exception as exc:  # noqa: BLE001
            print(f"  ❌ facts 不是合法 JSON: {exc}", file=sys.stderr)
            return 2

    here = os.path.dirname(os.path.abspath(__file__))
    cases_dir = args.cases_dir or os.path.join(here, "..", "references", "cases")
    cases = load_cases(cases_dir)
    fact_sigs = fact_signals(facts, args)

    matches = [score_case(c, args, fact_sigs) for c in cases]
    # 只保留"真的相关"的案例：仅靠状态分/新鲜度分上榜的案例是噪声
    matches = [m for m in matches if m["relevance"] > 0]
    matches.sort(key=lambda m: (-m["score"], m["slug"]))
    matches = matches[: args.top]

    result = {
        "schema": 1,
        "query": {
            "app": args.app,
            "facts": args.facts or "",
            "symptoms": args.symptom,
            "custom_wine": args.custom_wine == "1",
            "prefix_fs": args.prefix_fs,
            "session": args.session,
            "signals_considered": len(fact_sigs),
        },
        "cases_scanned": len(cases),
        "matches": matches,
    }

    if args.out:
        tmp = args.out + ".tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(result, fh, ensure_ascii=False, indent=2)
            fh.write("\n")
        os.replace(tmp, args.out)

    if args.json:
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0

    print(f"  扫描案例 {len(cases)} 个，候选信号 {len(fact_sigs)} 条，命中 {len(matches)} 个")
    if not matches:
        print("  · 没有命中任何案例：按通用五层关卡走（references/methodology.md）")
        return 0
    for m in matches:
        print(f"  · [{m['score']:>2} 分] {m['slug']}（{m['status']}）{m['app']} {m['version']}")
        print(f"        该读: {m['file']}")
        for hit in m["signals_hit"][:4]:
            print(f"        信号: {hit['case_signal']} ← {', '.join(hit['matched'][:3])}")
        for warn in m["warnings"]:
            print(f"        ⚠️  {warn}")
        for gotcha in m["gotchas"][:4]:
            print(f"        坑点: {gotcha}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
