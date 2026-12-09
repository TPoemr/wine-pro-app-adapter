#!/usr/bin/env python3
"""metrics.py —— 扫描历史 run 目录，量化「这个 skill 是否真的越来越好用」。

run 目录约定（由其它脚本产生，本脚本只读）:
  $HOME/.local/state/wine-pro-app-adapter/runs/<slug>-<YYYYmmdd-HHMMSS>/

每个 run 里可能出现的文件（都可能缺失，缺失就跳过该 run 或该项）:
  route.json    {"schema":1,"app":...,"slug":...,"goal":...,"stage":...,"created":...}
  gate.json     {"schema":1,"verdict":"go|no-go|undetermined","checks":[...],"blockers":[...]}
  plan.json     {"schema":1,"actions":[...],"matched_cases":[{"slug":...,"score":...}]}
  apply.json    {"schema":1,"applied":[...],"skipped":[...],"blocked":[...]}
  patches.json  {"schema":1,"entries":[{"id":...,"tier":"L0|L1|L2","applied_at":...}]}
  baseline.json {"schema":1,"verdict":"auto-pass|auto-fail|partial","failed_layers":[...]}
  evolve.json   {"schema":1,"case":"<slug>.md","eval_added":true,"gates":{...}}
  decisions.md  纯文本；每次人工确认追加一段，段首固定一行 `## <ISO8601> <问题一句话>`

用法:
  metrics.py [--runs-dir <目录>] [--json] [--last N]

退出码:
  0 正常（包括没有任何 run 的情况，此时输出「无 run 数据」）
  2 参数错误

不 import 任何第三方库。
"""
import argparse
import json
import os
import re
import sys
from datetime import datetime
from pathlib import Path

DEFAULT_RUNS_DIR = Path(os.path.expanduser("~/.local/state/wine-pro-app-adapter/runs"))

RUN_NAME_RE = re.compile(r"^(?P<slug>.+)-(?P<ts>\d{8}-\d{6})$")
DECISION_HEADING_RE = re.compile(r"^## ", re.M)

GATE_VERDICTS = ("go", "no-go", "undetermined")
VERIFY_VERDICTS = ("auto-pass", "auto-fail", "partial")
TIERS = ("L0", "L1", "L2")
NO_STAGE = "(无 route.json)"

JSON_FILES = ("route", "gate", "plan", "apply", "patches", "baseline", "evolve")


# ---------------------------------------------------------------- 读取工具

def load_json(path, warnings):
    """读 JSON；失败返回 None 并记一条警告（不崩）。"""
    try:
        with path.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
    except FileNotFoundError:
        return None
    except (OSError, UnicodeDecodeError) as exc:
        warnings.append(f"{path}: 读取失败（{exc}），已跳过")
        return None
    except json.JSONDecodeError as exc:
        warnings.append(f"{path}: JSON 解析失败（{exc}），已跳过")
        return None
    if not isinstance(data, dict):
        warnings.append(f"{path}: 顶层不是 JSON 对象，已跳过")
        return None
    return data


def parse_name_ts(name):
    m = RUN_NAME_RE.match(name)
    if not m:
        return None
    try:
        return datetime.strptime(m.group("ts"), "%Y%m%d-%H%M%S").timestamp()
    except ValueError:
        return None


def parse_iso(value):
    if not isinstance(value, str):
        return None
    text = value.strip()
    if not text:
        return None
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        return datetime.fromisoformat(text).timestamp()
    except ValueError:
        return None


def count_decision_sections(path, warnings):
    """统计 decisions.md 里 `## ` 段的数量；文件不存在返回 None。"""
    try:
        text = path.read_text(encoding="utf-8")
    except FileNotFoundError:
        return None
    except (OSError, UnicodeDecodeError) as exc:
        warnings.append(f"{path}: 读取失败（{exc}），已跳过")
        return None
    return len(DECISION_HEADING_RE.findall(text))


def load_run(path, warnings):
    run = {"name": path.name, "path": str(path), "ts": None, "ts_source": None}
    for key in JSON_FILES:
        run[key] = load_json(path / f"{key}.json", warnings)

    run["asks"] = count_decision_sections(path / "decisions.md", warnings)

    route = run.get("route") or {}
    slug = route.get("slug") if isinstance(route, dict) else None
    m = RUN_NAME_RE.match(path.name)
    run["slug"] = slug or (m.group("slug") if m else path.name)

    ts = parse_name_ts(path.name)
    if ts is not None:
        run["ts"], run["ts_source"] = ts, "dirname"
    else:
        route = run.get("route") or {}
        ts = parse_iso(route.get("created"))
        if ts is not None:
            run["ts"], run["ts_source"] = ts, "route.created"
        else:
            try:
                run["ts"], run["ts_source"] = path.stat().st_mtime, "mtime"
            except OSError:
                run["ts"], run["ts_source"] = None, None
    return run


def discover_runs(runs_dir, warnings):
    runs = []
    try:
        entries = sorted(runs_dir.iterdir())
    except OSError as exc:
        warnings.append(f"{runs_dir}: 无法读取（{exc}）")
        return runs
    for path in entries:
        if path.name.startswith("."):
            continue
        if not path.is_dir():
            continue
        runs.append(load_run(path, warnings))
    runs.sort(key=lambda r: (r["ts"] if r["ts"] is not None else float("-inf"), r["name"]))
    return runs


# ---------------------------------------------------------------- 指标计算

def ratio(num, den):
    if den <= 0:
        return None
    return num / den


def fmt_pct(value):
    return "n/a" if value is None else f"{value * 100:.1f}%"


def fmt_num(value, digits=2):
    return "n/a" if value is None else f"{value:.{digits}f}"


def gate_verdict(run):
    gate = run.get("gate")
    if not isinstance(gate, dict):
        return None
    v = gate.get("verdict")
    return v if isinstance(v, str) else None


def verify_verdict(run):
    base = run.get("baseline")
    if not isinstance(base, dict):
        return None
    v = base.get("verdict")
    return v if isinstance(v, str) else None


def is_first_success(run):
    return gate_verdict(run) == "go" and verify_verdict(run) == "auto-pass"


def has_matched_cases(run):
    plan = run.get("plan")
    if not isinstance(plan, dict):
        return False
    matched = plan.get("matched_cases")
    return isinstance(matched, list) and len(matched) > 0


def group_metrics(group):
    with_baseline = [r for r in group if isinstance(r.get("baseline"), dict)]
    with_plan = [r for r in group if isinstance(r.get("plan"), dict)]
    asks_total = sum(r["asks"] for r in group if isinstance(r.get("asks"), int))
    return {
        "first_success": (
            sum(1 for r in with_baseline if is_first_success(r)),
            len(with_baseline),
        ),
        "asks": (asks_total, len(group)),
        "evolve": (sum(1 for r in group if isinstance(r.get("evolve"), dict)), len(group)),
        "reuse": (sum(1 for r in with_plan if has_matched_cases(r)), len(with_plan)),
    }


def build_trend(runs):
    """只有 >=2 个 run 且能比较时间先后时才给趋势，否则「样本不足」。"""
    ordered = [r for r in runs if r["ts"] is not None]
    if len(runs) < 2 or len(ordered) < 2:
        return "样本不足"

    n = len(ordered)
    half = n // 2
    if half < 1:
        return "样本不足"
    first, second = ordered[:half], ordered[n - half:]
    a, b = group_metrics(first), group_metrics(second)

    parts = []
    good = bad = 0

    def add(label, before, after, higher_is_better, kind):
        nonlocal good, bad
        if before is None or after is None:
            return
        if kind == "pct":
            shown_before, shown_after = fmt_pct(before), fmt_pct(after)
        else:
            shown_before, shown_after = fmt_num(before), fmt_num(after)
        if after > before:
            arrow = "↑"
        elif after < before:
            arrow = "↓"
        else:
            arrow = "→"
        if arrow != "→":
            improved = (after > before) == higher_is_better
            if improved:
                good += 1
            else:
                bad += 1
        parts.append(f"{label} {shown_before}→{shown_after} {arrow}")

    fs_a = ratio(*a["first_success"])
    fs_b = ratio(*b["first_success"])
    add("首次成功率", fs_a, fs_b, True, "pct")

    asks_a = ratio(*a["asks"])
    asks_b = ratio(*b["asks"])
    add("平均 ask", asks_a, asks_b, False, "num")

    ev_a = ratio(*a["evolve"])
    ev_b = ratio(*b["evolve"])
    add("evolve 覆盖", ev_a, ev_b, True, "pct")

    re_a = ratio(*a["reuse"])
    re_b = ratio(*b["reuse"])
    add("case 复用", re_a, re_b, True, "pct")

    if not parts:
        return "样本不足"

    if good > bad:
        verdict = "整体在变好用"
    elif good < bad:
        verdict = "有退化迹象，需人工复核"
    else:
        verdict = "整体持平"

    detail = "；".join(parts)
    return f"{detail} —— {verdict}（前半 {len(first)} 个 run vs 后半 {len(second)} 个 run，按时间排序）"


def compute(runs_dir, runs):
    stages = {}
    gate_counts = {k: 0 for k in GATE_VERDICTS}
    verify_counts = {k: 0 for k in VERIFY_VERDICTS}
    failed_layers = {}
    tiers = {k: 0 for k in TIERS}
    tier_other = 0
    patch_ids = {}

    runs_with_gate = 0
    runs_with_baseline = 0
    runs_with_plan = 0
    first_success_num = 0
    reuse_num = 0
    evolve_num = 0
    asks_total = 0
    done = 0
    durations = []
    by_slug = {}

    for run in runs:
        route = run.get("route")
        stage = route.get("stage") if isinstance(route, dict) else None
        stage = stage if isinstance(stage, str) and stage else NO_STAGE
        stages[stage] = stages.get(stage, 0) + 1
        if stage == "done":
            done += 1

        gv = gate_verdict(run)
        if gv is not None:
            runs_with_gate += 1
            gate_counts[gv] = gate_counts.get(gv, 0) + 1

        base = run.get("baseline")
        if isinstance(base, dict):
            runs_with_baseline += 1
            vv = verify_verdict(run)
            if vv is not None:
                verify_counts[vv] = verify_counts.get(vv, 0) + 1
            layers = base.get("failed_layers")
            if isinstance(layers, list):
                for layer in layers:
                    key = str(layer)
                    failed_layers[key] = failed_layers.get(key, 0) + 1
            if is_first_success(run):
                first_success_num += 1

        plan = run.get("plan")
        if isinstance(plan, dict):
            runs_with_plan += 1
            if has_matched_cases(run):
                reuse_num += 1

        if isinstance(run.get("evolve"), dict):
            evolve_num += 1

        patches = run.get("patches")
        if isinstance(patches, dict):
            entries = patches.get("entries")
            if isinstance(entries, list):
                for entry in entries:
                    if not isinstance(entry, dict):
                        continue
                    tier = entry.get("tier")
                    if isinstance(tier, str) and tier in tiers:
                        tiers[tier] += 1
                    else:
                        tier_other += 1
                    pid = entry.get("id")
                    if isinstance(pid, str) and pid:
                        patch_ids[pid] = patch_ids.get(pid, 0) + 1

        if isinstance(run.get("asks"), int):
            asks_total += run["asks"]

        # 失败→定位耗时：gate.checked_at → baseline.checked_at
        if isinstance(run.get("gate"), dict) and isinstance(base, dict):
            t0 = parse_iso(run["gate"].get("checked_at"))
            t1 = parse_iso(base.get("checked_at"))
            if t0 is not None and t1 is not None and t1 >= t0:
                durations.append(t1 - t0)

        by_slug.setdefault(run["slug"], []).append(run)

    total = len(runs)
    top_ids = sorted(patch_ids.items(), key=lambda kv: (-kv[1], kv[0]))[:5]
    layer_rank = sorted(failed_layers.items(), key=lambda kv: (-kv[1], kv[0]))

    # 复发率：同一 slug ≥2 次 run，且首个 run 之后的 run 仍出现 failed_layers
    repeat_den = 0
    repeat_num = 0
    for slug, items in by_slug.items():
        if len(items) < 2:
            continue
        repeat_den += 1
        items = sorted(items, key=lambda r: (r["ts"] if r["ts"] is not None else float("-inf")))
        later_fail = False
        for r in items[1:]:
            b = r.get("baseline")
            if isinstance(b, dict) and b.get("failed_layers"):
                later_fail = True
        if later_fail:
            repeat_num += 1

    durations.sort()
    median_s = durations[len(durations) // 2] if durations else None

    return {
        "schema": 1,
        "runs_dir": str(runs_dir),
        "runs_total": total,
        "runs_done": done,
        "stages": stages,
        "gate_verdicts": gate_counts,
        "runs_with_gate": runs_with_gate,
        "verify_verdicts": verify_counts,
        "runs_with_baseline": runs_with_baseline,
        "failed_layers": [{"layer": k, "count": v} for k, v in layer_rank],
        "first_success": {"numerator": first_success_num, "denominator": runs_with_baseline},
        "first_success_rate": ratio(first_success_num, runs_with_baseline),
        "asks_total": asks_total,
        "avg_asks": ratio(asks_total, total),
        "patches": {
            "tiers": tiers,
            "tier_other": tier_other,
            "top_ids": [{"id": k, "count": v} for k, v in top_ids],
        },
        "case_reuse": {"numerator": reuse_num, "denominator": runs_with_plan},
        "case_reuse_rate": ratio(reuse_num, runs_with_plan),
        "evolve": {"numerator": evolve_num, "denominator": total},
        "evolve_coverage": ratio(evolve_num, total),
        "time_to_verify": {"samples": len(durations), "median_s": median_s},
        "recurrence": {"numerator": repeat_num, "denominator": repeat_den,
                       "rate": ratio(repeat_num, repeat_den)},
        "trend": build_trend(runs),
    }


# ---------------------------------------------------------------- 输出

def render_text(data):
    out = []
    out.append("== wine-pro-app-adapter 度量 ==")
    out.append(f"runs 目录 : {data['runs_dir']}")
    out.append(f"run 总数  : {data['runs_total']}（完成到 done: {data['runs_done']}）")
    out.append("")

    if data["runs_total"] == 0:
        out.append("无 run 数据")
        return "\n".join(out)

    out.append("[stage 分布]")
    for stage, count in sorted(data["stages"].items(), key=lambda kv: (-kv[1], kv[0])):
        out.append(f"  {stage:<14} {count}")
    out.append("")

    out.append(f"[gate 结论分布]（有 gate.json 的 run: {data['runs_with_gate']}）")
    for k in GATE_VERDICTS:
        out.append(f"  {k:<14} {data['gate_verdicts'].get(k, 0)}")
    extra = {k: v for k, v in data["gate_verdicts"].items() if k not in GATE_VERDICTS}
    for k, v in sorted(extra.items()):
        out.append(f"  {k:<14} {v}")
    out.append("")

    out.append(f"[verify 结论分布]（有 baseline.json 的 run: {data['runs_with_baseline']}）")
    for k in VERIFY_VERDICTS:
        out.append(f"  {k:<14} {data['verify_verdicts'].get(k, 0)}")
    extra = {k: v for k, v in data["verify_verdicts"].items() if k not in VERIFY_VERDICTS}
    for k, v in sorted(extra.items()):
        out.append(f"  {k:<14} {v}")
    out.append("")

    out.append("[failed_layers 频次排行]")
    if data["failed_layers"]:
        for item in data["failed_layers"]:
            out.append(f"  层 {item['layer']:<10} ×{item['count']}")
    else:
        out.append("  （无）")
    out.append("")

    fs = data["first_success"]
    cr = data["case_reuse"]
    ev = data["evolve"]
    out.append("[关键比率]")
    out.append(
        f"  首次成功率   : {fmt_pct(data['first_success_rate'])}"
        f"  ({fs['numerator']}/{fs['denominator']}，gate=go 且 baseline=auto-pass / 有 baseline 的 run)"
    )
    out.append(
        f"  平均 ask 次数: {fmt_num(data['avg_asks'])}"
        f"  (decisions.md 共 {data['asks_total']} 段 / {data['runs_total']} 个 run；越低越好)"
    )
    out.append(
        f"  case 复用率  : {fmt_pct(data['case_reuse_rate'])}"
        f"  ({cr['numerator']}/{cr['denominator']}，matched_cases 非空 / 有 plan.json 的 run)"
    )
    out.append(
        f"  evolve 覆盖率: {fmt_pct(data['evolve_coverage'])}"
        f"  ({ev['numerator']}/{ev['denominator']}，有 evolve.json 的 run / run 总数)"
    )
    ttv = data["time_to_verify"]
    med = ttv["median_s"]
    out.append(
        "  失败→定位耗时: "
        + (f"{med:.0f}s 中位数（{ttv['samples']} 个 run，gate.checked_at → baseline.checked_at）"
           if med is not None else "（无数据）")
    )
    rc = data["recurrence"]
    out.append(
        f"  复发率       : {fmt_pct(rc['rate'])}"
        f"  ({rc['numerator']}/{rc['denominator']}，同一 slug ≥2 次 run 中后续仍出现 failed_layers)"
    )
    out.append("")

    patches = data["patches"]
    tiers = patches["tiers"]
    out.append("[补丁使用统计]")
    out.append(
        "  tier 计数 : "
        + "  ".join(f"{k}={tiers.get(k, 0)}" for k in TIERS)
        + f"  其它={patches['tier_other']}"
    )
    out.append("  top 5 补丁 id:")
    if patches["top_ids"]:
        for item in patches["top_ids"]:
            out.append(f"    - {item['id']} ×{item['count']}")
    else:
        out.append("    （无 patches.json 数据）")
    out.append("")

    out.append("[趋势]")
    out.append(f"趋势判断：{data['trend']}")
    return "\n".join(out)


def main(argv=None):
    ap = argparse.ArgumentParser(
        prog="metrics.py",
        description="扫描历史 run 目录，输出「这个 skill 是否真的越来越好用」的量化指标（只读）。",
    )
    ap.add_argument("--runs-dir", default=str(DEFAULT_RUNS_DIR), help="runs 目录（默认 $HOME/.local/state/wine-pro-app-adapter/runs）")
    ap.add_argument("--json", action="store_true", help="输出 JSON")
    ap.add_argument("--last", type=int, default=0, help="只看最近 N 个 run（默认全部）")
    args = ap.parse_args(argv)

    if args.last < 0:
        print("❌ --last 需要一个非负整数", file=sys.stderr)
        return 2

    runs_dir = Path(args.runs_dir).expanduser()
    if runs_dir.exists() and not runs_dir.is_dir():
        print(f"❌ --runs-dir 不是目录: {runs_dir}", file=sys.stderr)
        return 2

    warnings = []
    runs = discover_runs(runs_dir, warnings) if runs_dir.is_dir() else []
    if args.last > 0:
        runs = runs[-args.last:]

    data = compute(runs_dir, runs)

    for w in warnings:
        print(f"⚠️  {w}", file=sys.stderr)

    if args.json:
        print(json.dumps(data, ensure_ascii=False, indent=2))
    else:
        print(render_text(data))
    return 0


if __name__ == "__main__":
    sys.exit(main())
