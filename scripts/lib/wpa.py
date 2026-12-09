#!/usr/bin/env python3
"""wpa.py —— 共享 Python 助手：frontmatter 解析（支持 YAML 列表）与 JSON 读写。

用法：
  python3 scripts/lib/wpa.py frontmatter <file>   # 打印该文件 frontmatter 的 JSON
  python3 scripts/lib/wpa.py cases                 # 打印 references/cases/*.md 的 frontmatter 数组
  python3 scripts/lib/wpa.py get <file> <dotted.key>

为什么自己解析 frontmatter：仓库不保证有 PyYAML，而 case frontmatter 需要支持
`- key: value` 形式的列表（signals / gotchas）。
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CASES = ROOT / "references" / "cases"

_FM_RE = re.compile(r"^---\n(.*?)\n---\n", re.S)
_LIST_RE = re.compile(r"^\s*-\s+(.*)$")


def _unquote(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        return value[1:-1]
    return value


def _strip_inline_comment(value: str) -> str:
    """未加引号的值去掉行内 `# 注释`；加引号的值原样保留。"""
    value = value.strip()
    if value[:1] in ("\"", "'"):
        return _unquote(value)
    return re.sub(r"\s+#.*$", "", value).strip()


def parse_frontmatter(text: str) -> dict:
    m = _FM_RE.match(text)
    if not m:
        return {}
    data: dict = {}
    cur_key = None
    for raw in m.group(1).splitlines():
        line = raw.rstrip()
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        lm = _LIST_RE.match(line)
        if lm:
            if cur_key is None:
                continue
            if not isinstance(data.get(cur_key), list):
                data[cur_key] = []
            data[cur_key].append(_unquote(lm.group(1)))
            continue
        if ":" not in line:
            continue
        key, value = line.split(":", 1)
        key = key.strip()
        value = value.strip()
        if value == "":
            data[key] = []
            cur_key = key
            continue
        data[key] = _strip_inline_comment(value)
        cur_key = key
    return data


def read_json(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def write_json(path, obj) -> None:
    Path(path).write_text(json.dumps(obj, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def load_cases(cases_dir: Path = CASES) -> list:
    out = []
    for p in sorted(Path(cases_dir).glob("*.md")):
        if p.name in ("README.md", "_template.md"):
            continue
        fm = parse_frontmatter(p.read_text(encoding="utf-8"))
        if not fm:
            continue
        fm["_file"] = p.name
        out.append(fm)
    return out


def _cli(argv: list) -> int:
    if not argv:
        print(__doc__)
        return 2
    cmd = argv[0]
    if cmd == "frontmatter" and len(argv) == 2:
        print(json.dumps(parse_frontmatter(Path(argv[1]).read_text(encoding="utf-8")), ensure_ascii=False))
        return 0
    if cmd == "cases":
        print(json.dumps(load_cases(), ensure_ascii=False))
        return 0
    if cmd == "get" and len(argv) == 3:
        try:
            data = read_json(argv[1])
        except Exception as exc:  # noqa: BLE001
            print(f"读取失败: {exc}", file=sys.stderr)
            return 1
        cur = data
        for part in argv[2].split("."):
            if isinstance(cur, dict) and part in cur:
                cur = cur[part]
            else:
                return 1
        print(json.dumps(cur, ensure_ascii=False) if isinstance(cur, (dict, list)) else cur)
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(_cli(sys.argv[1:]))
