#!/usr/bin/env python3
"""生成/校验 references/cases/README.md 的案例索引。

用法:
  python3 scripts/case-index.py --write    # 重新生成索引
  python3 scripts/case-index.py --check    # 只校验是否与 case 文件一致
  python3 scripts/case-index.py --strict   # check + 过期 case 视为失败
"""
import argparse
import datetime as dt
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CASES = ROOT / "references" / "cases"
README = CASES / "README.md"
START = "<!-- cases:start -->"
END = "<!-- cases:end -->"
STALE_DAYS = 180


def parse_frontmatter(text: str):
    m = re.match(r"^---\n(.*?)\n---\n", text, re.S)
    if not m:
        return {}
    data = {}
    for line in m.group(1).splitlines():
        if ":" not in line or line.lstrip().startswith("#"):
            continue
        key, value = line.split(":", 1)
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        data[key.strip()] = value
    return data


def collect():
    rows, errors = [], []
    today = dt.date.today()
    for path in sorted(CASES.glob("*.md")):
        if path.name in ("README.md", "_template.md"):
            continue
        fm = parse_frontmatter(path.read_text(encoding="utf-8"))
        missing = [k for k in ("app", "slug", "status", "confidence", "last_verified", "environment")
                   if not fm.get(k)]
        if missing:
            errors.append(f"{path.name}: frontmatter 缺少 {', '.join(missing)}")
            continue
        try:
            verified = dt.date.fromisoformat(fm["last_verified"])
        except ValueError:
            errors.append(f"{path.name}: last_verified 不是 YYYY-MM-DD")
            continue
        stale = (today - verified).days > STALE_DAYS
        rows.append({
            "app": fm["app"],
            "version": fm.get("version", ""),
            "status": fm["status"],
            "confidence": fm["confidence"] + (" / stale" if stale else ""),
            "environment": fm["environment"],
            "last_verified": fm["last_verified"] + (" ⚠️ stale" if stale else ""),
            "slug": fm["slug"],
            "stale": stale,
        })
    rows.sort(key=lambda r: (r["app"].lower(), r["version"]))
    return rows, errors, today


def render(rows):
    lines = [
        START,
        "| App | Version | Status | Confidence | Environment | Last verified | Case |",
        "|---|---|---|---|---|---|---|",
    ]
    for r in rows:
        def esc(v):
            return str(v).replace("|", "\\|")
        lines.append(
            f"| {esc(r['app'])} | {esc(r['version'])} | {esc(r['status'])} | "
            f"{esc(r['confidence'])} | {esc(r['environment'])} | {esc(r['last_verified'])} | "
            f"[`{r['slug']}.md`]({r['slug']}.md) |"
        )
    lines.append(END)
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--write", action="store_true")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--strict", action="store_true")
    args = ap.parse_args()
    if not (args.write or args.check or args.strict):
        args.check = True

    rows, errors, today = collect()
    if errors:
        for e in errors:
            print(f"❌ {e}", file=sys.stderr)
        return 1

    block = render(rows)
    if args.write:
        text = README.read_text(encoding="utf-8") if README.exists() else "# 实测案例库\n\n"
        if START in text and END in text:
            text = re.sub(re.escape(START) + r".*?" + re.escape(END), block, text, flags=re.S)
        else:
            text = text.rstrip() + "\n\n" + block + "\n"
        README.write_text(text, encoding="utf-8")
        print(f"✅ 已生成 {README.relative_to(ROOT)}（{len(rows)} 个 case）")
        return 0

    if not README.exists():
        print("❌ references/cases/README.md 不存在，先运行 --write", file=sys.stderr)
        return 1
    text = README.read_text(encoding="utf-8")
    m = re.search(re.escape(START) + r".*?" + re.escape(END), text, re.S)
    if not m:
        print("❌ README.md 缺少 cases 标记，先运行 --write", file=sys.stderr)
        return 1
    if m.group(0).strip() != block.strip():
        print("❌ cases 索引与 case 文件不一致，请运行: python3 scripts/case-index.py --write",
              file=sys.stderr)
        return 1

    stale = [r for r in rows if r["stale"]]
    if stale:
        print(f"⚠️  {len(stale)} 个 case 超过 {STALE_DAYS} 天未复核:", file=sys.stderr)
        for r in stale:
            print(f"   - {r['app']} ({r['last_verified']})", file=sys.stderr)
    print(f"✅ cases 索引一致（{len(rows)} 个 case）")
    if args.strict and stale:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
