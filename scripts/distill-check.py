#!/usr/bin/env python3
"""distill-check.py —— 知识上升提示（只提示，绝不修改任何文档）

扫描 references/cases/*.md 的 YAML frontmatter，统计**规范化 gotcha 标签**在
多少个 case 里出现，提示哪些经验该从「个案」上升到「通用层」。

用法:
  distill-check.py [--cases-dir <目录>] [--json] [--min-count N]

参数:
  --cases-dir <目录>  case 目录，默认 <仓库根>/references/cases
  --json              输出 JSON 而不是人类可读文本
  --min-count N       提示上升的阈值，默认 2

阈值:
  出现 >= --min-count 次  -> 建议上升到通用层（并给出候选位置）
  出现 >= max(3, N) 次    -> 额外建议补一条 evals 断言
  带 vendor: 前缀的标签    -> 产品专属，一律不提示上升，单独列出

退出码:
  0 无上升建议
  1 有上升建议（便于 CI 提示，**不是错误**）
  2 解析失败（frontmatter 缺失/未闭合/读不了，或参数错误）

说明:
  * 不 import yaml（仓库不保证有 PyYAML），自己逐行解析 frontmatter；
    支持「列表项用 `- ` 缩进两格」的新格式，也容忍引号与行内 `#` 注释。
  * 同一个 case 里重复出现的标签只计一次（按 case 计数，不是按出现次数）。
  * 只读：不写任何文件。
"""
import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CASES_DIR = ROOT / "references" / "cases"

# 索引/模板不算 case
SKIP_FILES = {"README.md", "_template.md"}

# 产品专属标签前缀：带它的一律不提示上升
VENDOR_PREFIX = "vendor:"

# 映射表里没有的标签，候选位置写这个
FALLBACK_LOCATION = "references/methodology.md（待人工定位）"

# 规范化 gotcha 标签 -> 候选上升位置
PROMOTE_LOCATIONS = {
    "ucrt-forwarders": "references/methodology.md §3（运行库与 winetricks）",
    "dll-case": "references/methodology.md §3",
    "vdesk": "references/diagnostics.md §13（窗口与 DWM）",
    "app-id": "references/methodology.md §5（会话与输入）",
    "ntfs3-prefix": "references/vendor-adobe.md §6.5",
    "dbus-deadlock": "references/diagnostics.md §11",
    "32bit-loader": "references/methodology.md §1.3",
    "mount-drift": "references/patching.md",
    "index-theme": "references/vendor-adobe.md §6.6",
}

EVAL_MIN_COUNT = 3

KEY_RE = re.compile(r"^([A-Za-z0-9_.\-]+)\s*:\s*(.*)$")
ITEM_RE = re.compile(r"^(\s*)-\s*(.*)$")


class ParseError(Exception):
    """frontmatter 解析失败。"""


def strip_inline_comment(text):
    """去掉行内 `#` 注释；引号内的 `#` 不算注释。"""
    out = []
    in_single = False
    in_double = False
    for i, ch in enumerate(text):
        if ch == "'" and not in_double:
            in_single = not in_single
        elif ch == '"' and not in_single:
            in_double = not in_double
        elif ch == "#" and not in_single and not in_double:
            if i == 0 or text[i - 1].isspace():
                break
        out.append(ch)
    return "".join(out)


def clean_scalar(value):
    """去掉首尾空白与成对引号。"""
    v = value.strip()
    if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
        v = v[1:-1]
    return v.strip()


def normalize_tag(raw):
    """规范化 gotcha 标签：去注释、去引号、去空白、统一小写。"""
    v = strip_inline_comment(raw)
    v = clean_scalar(v)
    v = re.sub(r"\s+", " ", v).strip().lower()
    v = v.strip(" ,;")
    return v


def split_flow_list(value):
    """解析 `gotchas: [a, b]` 这种行内列表。"""
    inner = value.strip()
    if inner.startswith("[") and inner.endswith("]"):
        inner = inner[1:-1]
    parts = []
    buf = []
    in_single = False
    in_double = False
    for ch in inner:
        if ch == "'" and not in_double:
            in_single = not in_single
            buf.append(ch)
        elif ch == '"' and not in_single:
            in_double = not in_double
            buf.append(ch)
        elif ch == "," and not in_single and not in_double:
            parts.append("".join(buf))
            buf = []
        else:
            buf.append(ch)
    parts.append("".join(buf))
    return parts


def split_frontmatter(text, name):
    """返回 frontmatter 的行列表；缺失或未闭合时抛 ParseError。"""
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    start = None
    for i, line in enumerate(lines):
        if line.strip() == "":
            continue
        if line.strip() == "---":
            start = i + 1
        break
    if start is None:
        raise ParseError(f"{name}: 缺少 YAML frontmatter（首行应为 ---）")
    for j in range(start, len(lines)):
        if lines[j].strip() == "---":
            return lines[start:j]
    raise ParseError(f"{name}: frontmatter 未闭合（缺少结尾的 ---）")


def parse_frontmatter(fm_lines, name):
    """极简 frontmatter 解析：返回 (标量字典, 列表字典)。"""
    scalars = {}
    lists = {}
    current_key = None
    for raw in fm_lines:
        line = raw.rstrip()
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue

        m_item = ITEM_RE.match(line)
        if m_item and current_key is not None:
            lists.setdefault(current_key, []).append(m_item.group(2))
            continue

        if line[:1].isspace():
            # 缩进的子键（嵌套映射）本脚本不需要，忽略
            continue

        m_key = KEY_RE.match(line)
        if not m_key:
            raise ParseError(f"{name}: 无法解析的 frontmatter 行: {stripped!r}")
        key = m_key.group(1)
        value = strip_inline_comment(m_key.group(2)).strip()
        current_key = key
        if value == "":
            lists.setdefault(key, [])
        elif value.startswith("["):
            lists[key] = split_flow_list(value)
        else:
            scalars[key] = clean_scalar(value)
    return scalars, lists


def extract_gotchas(scalars, lists):
    """取出 gotchas 标签（规范化 + 去重，保持首次出现顺序）。"""
    raw_items = lists.get("gotchas")
    if raw_items is None:
        scalar = scalars.get("gotchas")
        raw_items = [scalar] if scalar else []
    tags = []
    seen = set()
    for item in raw_items:
        tag = normalize_tag(item)
        if not tag or tag in seen:
            continue
        seen.add(tag)
        tags.append(tag)
    return tags


def collect(cases_dir):
    """扫描 case 目录，返回 (每个 case 的标签列表, 解析错误列表)。"""
    results = []
    errors = []
    for path in sorted(cases_dir.glob("*.md")):
        if path.name in SKIP_FILES:
            continue
        try:
            text = path.read_text(encoding="utf-8")
            fm_lines = split_frontmatter(text, path.name)
            scalars, lists = parse_frontmatter(fm_lines, path.name)
        except ParseError as exc:
            errors.append(str(exc))
            continue
        except (OSError, UnicodeDecodeError) as exc:
            errors.append(f"{path.name}: 读取失败（{exc}）")
            continue
        results.append((path.name, extract_gotchas(scalars, lists)))
    return results, errors


def build_report(results, min_count):
    counts = {}
    cases_of = {}
    for case_name, tags in results:
        for tag in tags:
            counts[tag] = counts.get(tag, 0) + 1
            cases_of.setdefault(tag, []).append(case_name)

    eval_threshold = max(EVAL_MIN_COUNT, min_count)

    promote = []
    product_specific = []
    below = []
    for tag in sorted(counts, key=lambda t: (-counts[t], t)):
        entry = {
            "tag": tag,
            "count": counts[tag],
            "cases": cases_of.get(tag, []),
        }
        if tag.startswith(VENDOR_PREFIX):
            product_specific.append(entry)
        elif counts[tag] >= min_count:
            entry["location"] = PROMOTE_LOCATIONS.get(tag, FALLBACK_LOCATION)
            entry["suggest_eval"] = counts[tag] >= eval_threshold
            promote.append(entry)
        else:
            below.append(entry)
    return counts, promote, product_specific, below


def render_text(cases_dir, results, counts, promote, product_specific, below, min_count):
    eval_threshold = max(EVAL_MIN_COUNT, min_count)
    out = []
    out.append("== distill-check ==")
    out.append(f"cases 目录 : {cases_dir}")
    out.append(f"扫描 case  : {len(results)} 个（忽略 README.md / _template.md）")
    out.append(f"标签统计   : {len(counts)} 个规范化 gotcha 标签（按 case 计数，同一 case 内去重）")
    out.append("")

    if not counts:
        out.append("（没有任何 case 声明 gotchas 字段）")
        out.append("")

    if promote:
        out.append(f"[建议上升到通用层]（出现 >= {min_count} 次）")
        for e in promote:
            out.append(f"  - {e['tag']} ×{e['count']}  （case: {', '.join(e['cases'])}）")
            out.append(f"      候选位置 : {e['location']}")
            if e["suggest_eval"]:
                out.append(f"      建议补一条 evals 断言（出现 >= {eval_threshold} 次）")
        out.append("")
    else:
        out.append("[建议上升到通用层]")
        out.append("  无上升建议")
        out.append("")

    out.append("[产品专属（不上升）]")
    if product_specific:
        for e in product_specific:
            out.append(f"  - {e['tag']} ×{e['count']}  （case: {', '.join(e['cases'])}）")
    else:
        out.append("  （无）")
    out.append("")

    if below:
        out.append(f"[未达阈值]（< {min_count} 次，仅供参考）")
        for e in below:
            out.append(f"  - {e['tag']} ×{e['count']}")
        out.append("")

    if promote:
        out.append(f"结论 : 有 {len(promote)} 条上升建议（退出码 1）。本脚本只提示，不改任何文档。")
    else:
        out.append("结论 : 无上升建议（退出码 0）。本脚本只提示，不改任何文档。")
    return "\n".join(out)


def main(argv=None):
    ap = argparse.ArgumentParser(
        prog="distill-check.py",
        description="统计 case frontmatter 的 gotchas 标签，提示哪些经验该上升到通用层（只读）。",
    )
    ap.add_argument("--cases-dir", default=str(DEFAULT_CASES_DIR), help="case 目录（默认 <仓库根>/references/cases）")
    ap.add_argument("--json", action="store_true", help="输出 JSON")
    ap.add_argument("--min-count", type=int, default=2, help="提示上升的阈值（默认 2）")
    args = ap.parse_args(argv)

    if args.min_count < 1:
        print("❌ --min-count 至少为 1", file=sys.stderr)
        return 2

    cases_dir = Path(args.cases_dir).expanduser()
    if not cases_dir.is_dir():
        print(f"❌ case 目录不存在: {cases_dir}", file=sys.stderr)
        return 2

    results, errors = collect(cases_dir)
    if errors:
        for e in errors:
            print(f"❌ {e}", file=sys.stderr)
        print("❌ frontmatter 解析失败，未产生任何建议。", file=sys.stderr)
        return 2

    counts, promote, product_specific, below = build_report(results, args.min_count)

    if args.json:
        payload = {
            "schema": 1,
            "counts": counts,
            "promote": [
                {
                    "tag": e["tag"],
                    "count": e["count"],
                    "location": e["location"],
                    "suggest_eval": e["suggest_eval"],
                }
                for e in promote
            ],
            "product_specific": [
                {"tag": e["tag"], "count": e["count"]} for e in product_specific
            ],
        }
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    else:
        print(
            render_text(
                cases_dir, results, counts, promote, product_specific, below, args.min_count
            )
        )

    return 1 if promote else 0


if __name__ == "__main__":
    sys.exit(main())
