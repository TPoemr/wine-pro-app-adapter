#!/usr/bin/env python3
"""support-matrix.py —— 从实测 case 生成“软件 × 运行时”支持矩阵，并检查基线是否有证据。

用法:
  support-matrix.py                # 人类可读矩阵
  support-matrix.py --json         # 结构化输出
  support-matrix.py --check        # 门禁用：tested_baseline 必须有 case 证据
  support-matrix.py --fresh-days 180

它做什么:
  1. 扫 references/cases/*.md，读 status / last_verified / wine_build（缺失时从 environment 解析）
  2. 与 scripts/data/upstreams.json 的 tested_baseline 比对
  3. --check：基线必须至少有一个 working|partial、版本匹配、未过期的 case

它不做什么：不写文档、不改 manifest、不联网。

退出码：0 正常 / 证据充分；1 --check 发现基线没有证据；2 参数或数据错误。
"""
import argparse
import json
import re
import sys
from datetime import date, datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CASES_DIR = ROOT / "references" / "cases"
MANIFEST = ROOT / "scripts" / "data" / "upstreams.json"
SKIP_FILES = {"README.md", "_template.md"}
OK_STATUS = {"working", "partial"}
BUILD_RE = re.compile(r"\b(\d+\.\d+-\d+)\b")
TAIL_RE = re.compile(r"^(.*?)(\d+)$")

sys.path.insert(0, str(Path(__file__).resolve().parent / "lib"))
from wpa import parse_frontmatter  # noqa: E402


def load_manifest(path):
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except Exception as exc:
        print(f"❌ 上游清单不可读: {exc}", file=sys.stderr)
        raise SystemExit(2)


def days_old(value):
    try:
        then = datetime.strptime(str(value), "%Y-%m-%d").date()
    except Exception:
        return None
    return (date.today() - then).days


def normalize_build(value):
    m = BUILD_RE.search(str(value or ""))
    return m.group(1) if m else ""


def compare_build(build, baseline):
    if not build:
        return "unknown"
    if not baseline:
        return "no-baseline"
    if build == baseline:
        return "baseline"
    left, right = TAIL_RE.match(build), TAIL_RE.match(baseline)
    if left and right and left.group(1) == right.group(1):
        return "newer" if int(left.group(2)) > int(right.group(2)) else "older"
    return "different"


def collect(cases_dir):
    rows = []
    for path in sorted(cases_dir.glob("*.md")):
        if path.name in SKIP_FILES:
            continue
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        fm = parse_frontmatter(text)
        explicit = str(fm.get("wine_build") or "").strip()
        build = normalize_build(explicit) or normalize_build(fm.get("environment"))
        try:
            rel = str(path.relative_to(ROOT))
        except ValueError:
            rel = str(path)
        rows.append({
            "app": str(fm.get("app") or "").strip(),
            "version": str(fm.get("version") or "").strip(),
            "slug": str(fm.get("slug") or path.stem),
            "status": str(fm.get("status") or "").strip(),
            "confidence": str(fm.get("confidence") or "").strip(),
            "last_verified": str(fm.get("last_verified") or "").strip(),
            "age_days": days_old(fm.get("last_verified")),
            "wine_build": build,
            "build_source": "frontmatter" if explicit else ("environment" if build else "unknown"),
            "file": rel,
        })
    return rows


def build_report(rows, baseline, fresh_days):
    for row in rows:
        row["vs_baseline"] = compare_build(row["wine_build"], baseline)
        row["fresh"] = row["age_days"] is not None and row["age_days"] <= fresh_days
        row["evidence_ok"] = (
            row["status"] in OK_STATUS
            and row["wine_build"] == baseline
            and row["fresh"]
        )
    evidence = [row for row in rows if row["evidence_ok"]]
    newer = [row for row in rows if row["vs_baseline"] == "newer" and row["status"] in OK_STATUS]
    unknown = [row for row in rows if not row["wine_build"]]
    return {
        "schema": 1,
        "baseline": baseline,
        "fresh_days": fresh_days,
        "rows": rows,
        "evidence": [r["slug"] for r in evidence],
        "baseline_backed": bool(evidence),
        "newer_verified": [r["slug"] for r in newer],
        "unknown_build": [r["slug"] for r in unknown],
    }


def print_human(report):
    rows = report["rows"]
    print("== 支持矩阵 ==")
    if report["baseline"]:
        print(f"  验证基线: {report['baseline']}（新鲜期 {report['fresh_days']} 天）")
    else:
        print("  ⚠️ 清单里没有 tested_baseline：无法判定支持状态")
    if not rows:
        print("  （没有 case）")
        return
    print(f"  {'软件':<22} {'状态':<8} {'运行时':<12} {'相对基线':<9} {'验证日期':<11} {'案例'}")
    for row in rows:
        app = (row["app"] or "?")[:20]
        build = row["wine_build"] or "?"
        print(
            f"  {app:<22} {row['status'] or '?':<8} {build:<12} "
            f"{row['vs_baseline']:<9} {row['last_verified'] or '?':<11} {row['slug']}"
        )
    print()
    if report["baseline_backed"]:
        print(f"  ✅ 基线 {report['baseline']} 有证据: {', '.join(report['evidence'])}")
    else:
        print(f"  ❌ 基线 {report['baseline'] or '?'} 没有可用的 case 证据（working|partial + 版本匹配 + 未过期）")
    if report["newer_verified"]:
        print(f"  ↑ 已在新版运行时验证、可考虑前移基线: {', '.join(report['newer_verified'])}")
    if report["unknown_build"]:
        print(f"  ? 未记录运行时版本: {', '.join(report['unknown_build'])}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cases-dir", default=str(CASES_DIR))
    ap.add_argument("--manifest", default=str(MANIFEST))
    ap.add_argument("--fresh-days", type=int, default=180)
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()

    manifest = load_manifest(args.manifest)
    source = (manifest.get("sources") or {}).get("neutron_wine") or {}
    baseline = str(source.get("tested_baseline") or "").strip()
    rows = collect(Path(args.cases_dir))
    report = build_report(rows, baseline, args.fresh_days)

    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2))
    else:
        print_human(report)

    if args.check and not report["baseline_backed"]:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
