#!/usr/bin/env bash
# upstream-check.sh —— 核对 skill 的 Neutron / Mud Hut / neutron-wine 事实快照是否落后于上游。
#
# 用法：
#   upstream-check.sh                 # 缓存 <12h 直接复用，否则联网查 GitHub
#   upstream-check.sh --refresh       # 强制联网
#   upstream-check.sh --offline       # 只用缓存（无网络 / CI）
#   upstream-check.sh --json          # 结构化输出
#   upstream-check.sh --no-delta      # 只比版本，不抓 README / release notes 做变更摘要
#   upstream-check.sh --ttl-hours 24 --stale-days 7
#
# 它做什么：
#   1. 读 scripts/data/upstreams.json：观察版本、验证基线、受影响文档
#   2. 查 GitHub API：每个仓库 latest release + 最近 tag（3 仓共 6 个请求）
#   3. 抓上游 README 与 release notes，和上次缓存比对，生成命令面/章节变更摘要
#   4. 比对后写缓存 ~/.local/state/wine-pro-app-adapter/cache/upstream/latest.json
#   5. 漂移时打印「该重读哪节、该重跑哪个 case」
#
# 它不做什么：不在离线时假装核对（无缓存 → 退出码 3）；不改文档；不跑 neutron update。
#
# 退出码：0 上游与快照一致；1 清单/参数/依赖错误；3 漂移或无法判定（需要人看）
# shellcheck shell=bash

set -uo pipefail
# shellcheck source=lib/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

OFFLINE=0; JSON=0; REFRESH=0; NO_DELTA=0; TTL_HOURS=12; STALE_DAYS=7

usage() { sed -n '2,24p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while [ "$#" -gt 0 ]; do
    case "$1" in
        --offline)    OFFLINE=1; shift ;;
        --refresh)    REFRESH=1; shift ;;
        --json)       JSON=1; shift ;;
        --no-delta)   NO_DELTA=1; shift ;;
        --ttl-hours)  [ "$#" -ge 2 ] || { wpa_err "--ttl-hours 缺少取值"; exit 2; }; TTL_HOURS="$2"; shift 2 ;;
        --stale-days) [ "$#" -ge 2 ] || { wpa_err "--stale-days 缺少取值"; exit 2; }; STALE_DAYS="$2"; shift 2 ;;
        -h|--help)    usage; exit 0 ;;
        *) wpa_err "未知参数: $1"; usage >&2; exit 2 ;;
    esac
done

case "$TTL_HOURS" in ''|*[!0-9]*) wpa_err "--ttl-hours 需要非负整数"; exit 2 ;; esac
case "$STALE_DAYS" in ''|*[!0-9]*) wpa_err "--stale-days 需要非负整数"; exit 2 ;; esac

wpa_have python3 || { wpa_err "需要 python3"; exit 1; }
MANIFEST="$WPA_DATA_DIR/upstreams.json"
[ -f "$MANIFEST" ] || { wpa_err "缺 $MANIFEST"; exit 1; }
CACHE_DIR="$WPA_STATE_DIR/cache/upstream"
mkdir -p "$CACHE_DIR" 2>/dev/null || { wpa_err "无法创建 $CACHE_DIR"; exit 1; }

exec python3 - "$MANIFEST" "$CACHE_DIR/latest.json" "$OFFLINE" "$REFRESH" "$TTL_HOURS" "$STALE_DAYS" "$JSON" "$NO_DELTA" <<'PY'
import datetime
import json
import os
import re
import subprocess
import sys
import time

(manifest_path, cache_path, offline, refresh, ttl_hours, stale_days, want_json, no_delta) = (
    sys.argv[1], sys.argv[2], sys.argv[3] == "1", sys.argv[4] == "1",
    float(sys.argv[5]), float(sys.argv[6]), sys.argv[7] == "1", sys.argv[8] == "1",
)

try:
    with open(manifest_path, encoding="utf-8") as fh:
        manifest = json.load(fh)
except Exception as exc:
    print(f"上游清单不可读: {exc}", file=sys.stderr)
    sys.exit(1)

sources = manifest.get("sources") or {}
impacts = manifest.get("impacts") or {}
checked_at = manifest.get("checked_at", "?")
names = {"neutron": "Neutron", "mudhut": "Mud Hut", "neutron_wine": "neutron-wine"}
now = time.time()


def load_cache():
    try:
        with open(cache_path, encoding="utf-8") as fh:
            data = json.load(fh)
        if isinstance(data, dict) and isinstance(data.get("sources"), dict):
            return data
    except Exception:
        pass
    return None


def gh(url):
    """GitHub API 只读请求；token 只从环境读，不落盘、不打印。"""
    cmd = [
        "curl", "-sS", "--max-time", "20",
        "-H", "Accept: application/vnd.github+json",
        "-A", "wine-pro-app-adapter upstream-check",
        "-w", "\n%{http_code}",
    ]
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        cmd += ["-H", f"Authorization: Bearer {token}"]
    cmd.append(url)
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=25)
    except Exception as exc:
        return None, str(exc)
    if proc.returncode != 0:
        return None, (proc.stderr or "").strip()[:160] or f"curl exit {proc.returncode}"
    body, _, code = proc.stdout.rpartition("\n")
    code = code.strip()
    if code == "403":
        return None, "HTTP 403（API 限流：设 GITHUB_TOKEN 或稍后重试）"
    if code == "404":
        return None, "HTTP 404（该仓库没有此接口）"
    if not code.startswith("2"):
        return None, f"HTTP {code or '?'}"
    try:
        return json.loads(body), None
    except Exception:
        return None, "响应不是 JSON"


def fetch_source(source):
    repo = source.get("repo", "")
    out = {"repo": repo, "latest_release": "", "latest_tag": "", "errors": [], "release_body": ""}
    if not repo:
        out["errors"].append("缺 repo")
        return out
    release, err = gh(f"https://api.github.com/repos/{repo}/releases/latest")
    if err:
        out["errors"].append(f"release: {err}")
    elif isinstance(release, dict):
        out["latest_release"] = release.get("tag_name") or ""
        out["release_body"] = release.get("body") or ""
    tags, err = gh(f"https://api.github.com/repos/{repo}/tags?per_page=10")
    if err:
        out["errors"].append(f"tags: {err}")
    elif isinstance(tags, list) and tags:
        out["latest_tag"] = tags[0].get("name") or ""
    return out


def fetch_text(url):
    cmd = [
        "curl", "-sS", "--max-time", "20",
        "-A", "wine-pro-app-adapter upstream-check",
        "-w", "\n%{http_code}",
        url,
    ]
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=25)
    except Exception as exc:
        return None, str(exc)
    if proc.returncode != 0:
        return None, (proc.stderr or "").strip()[:160] or f"curl exit {proc.returncode}"
    body, _, code = proc.stdout.rpartition("\n")
    code = code.strip()
    if not code.startswith("2"):
        return None, f"HTTP {code or '?'}"
    return body, None


def readme_of(repo):
    for branch in ("main", "master"):
        text, _err = fetch_text(f"https://raw.githubusercontent.com/{repo}/{branch}/README.md")
        if text is not None:
            return text
    return None


HEAD_RE = re.compile(r"^#{1,4}\s+(.+)$")
CMD_RE = re.compile(r"\b(?:neutron|mudhut)\s+[a-z][a-z0-9-]*(?:\s+[a-z][a-z0-9-]*)?")
TICK_RE = re.compile(r"`((?:neutron|mudhut)[^`]{0,80})`")


def surface(text):
    """抽取上游文档里的命令面与章节标题，用于版本间比对。"""
    commands, headings = set(), set()
    for line in (text or "").splitlines():
        stripped = line.strip()
        heading = HEAD_RE.match(stripped)
        if heading:
            headings.add(heading.group(1).strip())
        for command in CMD_RE.findall(stripped):
            commands.add(command.strip())
        for command in TICK_RE.findall(stripped):
            commands.add(command.strip())
    return commands, headings


def read_text(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return fh.read()
    except OSError:
        return None


def write_text(path, text):
    try:
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)
    except OSError:
        pass


def delta_for(key, repo, fetched_record):
    cache_dir = os.path.dirname(cache_path)
    name = names.get(key, key)
    entry = {
        "name": name,
        "readme": "skipped",
        "release_notes": "skipped",
        "commands_added": [],
        "commands_removed": [],
        "headings_added": [],
        "headings_removed": [],
    }
    readme = readme_of(repo) if repo else None
    if readme is not None:
        path = os.path.join(cache_dir, f"{key}.README.md")
        old = read_text(path)
        new_commands, new_headings = surface(readme)
        if old is None:
            entry["readme"] = "baseline"
        else:
            old_commands, old_headings = surface(old)
            entry["commands_added"] = sorted(new_commands - old_commands)
            entry["commands_removed"] = sorted(old_commands - new_commands)
            entry["headings_added"] = sorted(new_headings - old_headings)
            entry["headings_removed"] = sorted(old_headings - new_headings)
            entry["readme"] = "changed" if (
                entry["commands_added"] or entry["commands_removed"]
                or entry["headings_added"] or entry["headings_removed"]
            ) else "unchanged"
        write_text(path, readme)
    notes = fetched_record.pop("release_body", "") if isinstance(fetched_record, dict) else ""
    if notes:
        path = os.path.join(cache_dir, f"{key}.release-notes.md")
        old = read_text(path)
        if old is None:
            entry["release_notes"] = "baseline"
        elif old.strip() != notes.strip():
            entry["release_notes"] = "changed"
            entry["release_excerpt"] = notes.strip()[:800]
        else:
            entry["release_notes"] = "unchanged"
        write_text(path, notes)
    return entry



def norm(version):
    return re.sub(r"^v", "", (version or "").strip())


def version_delta(reference, latest):
    """只比较同前缀的尾号（11.10-240 → 246 = 6），否则返回 None。"""
    left = re.match(r"^(.*?)(\d+)$", norm(reference))
    right = re.match(r"^(.*?)(\d+)$", norm(latest))
    if left and right and left.group(1) == right.group(1):
        return int(right.group(2)) - int(left.group(2))
    return None


def evaluate(source, fetched):
    record = dict(fetched)
    reference = source.get("tested_baseline") or source.get("observed") or ""
    if source.get("observed_kind") == "tag":
        # 观察的是 tag：tag 查询失败就判 undetermined，不拿 release 冒充
        latest = fetched.get("latest_tag") or ""
    else:
        latest = fetched.get("latest_release") or fetched.get("latest_tag") or ""
    record["reference"] = reference
    record["reference_kind"] = "tested_baseline" if source.get("tested_baseline") else "observed"
    record["latest"] = latest
    record["delta"] = version_delta(reference, latest) if latest else None
    if not latest:
        record["status"] = "undetermined"
    elif norm(latest) == norm(reference):
        record["status"] = "in-sync"
    else:
        record["status"] = "drift"
    return record


def overall(results):
    statuses = [item.get("status") for item in results.values()]
    if any(status == "drift" for status in statuses):
        return "drift"
    if any(status == "undetermined" for status in statuses):
        return "undetermined"
    return "in-sync"


cache = load_cache()
age_hours = (now - float(cache.get("fetched_epoch") or 0)) / 3600.0 if cache else None
used_cache = False
results = {}
delta = {}
delta_path = ""

if offline:
    if cache:
        results = cache.get("sources") or {}
        used_cache = True
elif cache and age_hours is not None and age_hours < ttl_hours and not refresh:
    results = cache.get("sources") or {}
    used_cache = True
else:
    fetched = {key: evaluate(source, fetch_source(source)) for key, source in sources.items()}
    results = fetched
    if not no_delta:
        for key, source in sources.items():
            delta[key] = delta_for(key, source.get("repo", ""), fetched.get(key) or {})
        delta_path = os.path.join(os.path.dirname(cache_path), "delta.md")
        lines = ["# 上游变更摘要", ""]
        for key, entry in delta.items():
            lines.append(f"## {entry['name']}（{sources[key].get('repo', '')}）")
            lines.append(f"- README: {entry['readme']}")
            for command in entry["commands_added"]:
                lines.append(f"  + `{command}`")
            for command in entry["commands_removed"]:
                lines.append(f"  - `{command}`")
            if entry["headings_added"]:
                lines.append("- 新章节: " + "；".join(entry["headings_added"][:6]))
            if entry["headings_removed"]:
                lines.append("- 移除章节: " + "；".join(entry["headings_removed"][:6]))
            lines.append(f"- Release notes: {entry['release_notes']}")
            if entry.get("release_excerpt"):
                lines.append("```text")
                lines.extend(entry["release_excerpt"].splitlines()[:20])
                lines.append("```")
            lines.append("")
        write_text(delta_path, "\n".join(lines).rstrip() + "\n")
    for item in fetched.values():
        if isinstance(item, dict):
            item.pop("release_body", None)
    if any(item.get("status") != "undetermined" for item in fetched.values()):
        cache = {
            "schema": 1,
            "fetched_epoch": int(now),
            "fetched_at": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
            "manifest_checked_at": checked_at,
            "status": overall(fetched),
            "sources": fetched,
        }
        tmp = f"{cache_path}.tmp.{os.getpid()}"
        try:
            with open(tmp, "w", encoding="utf-8") as fh:
                json.dump(cache, fh, ensure_ascii=False, indent=2)
                fh.write("\n")
            os.replace(tmp, cache_path)
        except Exception:
            try:
                os.unlink(tmp)
            except OSError:
                pass

if used_cache and cache:
    age_hours = (now - float(cache.get("fetched_epoch") or 0)) / 3600.0
status = overall(results) if results else "undetermined"

drifted = [key for key, item in results.items() if item.get("status") == "drift"]
undetermined = [key for key, item in results.items() if item.get("status") == "undetermined"]

read_list = []
for key in drifted + undetermined:
    for item in impacts.get(key, []):
        label = item.get("doc", "")
        if item.get("section"):
            label += f" {item['section']}"
        if item.get("case"):
            label += "（重跑 case）"
        if label and label not in read_list:
            read_list.append(label)

if delta_path:
    read_list.insert(0, f"{delta_path}（变更摘要）")

if want_json:
    payload = {
        "schema": 1,
        "status": status,
        "manifest": manifest_path,
        "manifest_checked_at": checked_at,
        "cache": {
            "used": used_cache,
            "path": cache_path,
            "fetched_at": (cache or {}).get("fetched_at", ""),
            "age_hours": round(age_hours, 2) if age_hours is not None else None,
            "ttl_hours": ttl_hours,
            "stale_days": stale_days,
        },
        "sources": results,
        "drifted": drifted,
        "undetermined": undetermined,
        "delta": {"report": delta_path, "sources": delta} if delta else None,
        "next": {
            "read": read_list,
            "update": "scripts/data/upstreams.json",
        },
    }
    print(json.dumps(payload, ensure_ascii=False, indent=2))
else:
    print("== 上游事实核对 ==")
    print(f"  清单    : {manifest_path}（快照 {checked_at}）")
    if not results:
        print("  ❓ 没有缓存，且当前为 --offline：无法判定。")
    for key, item in results.items():
        label = names.get(key, key)
        mark = {"in-sync": "✅", "drift": "⚠️", "undetermined": "❓"}.get(item.get("status"), "❓")
        delta_n = item.get("delta")
        extra = f"（领先基线 {delta_n} 个版本）" if isinstance(delta_n, int) and delta_n > 0 else ""
        print(
            f"  {label:<12} 基线 {item.get('reference') or '?':<16} "
            f"最新 {item.get('latest') or '?':<18} "
            f"release {item.get('latest_release') or '-':<18} "
            f"tag {item.get('latest_tag') or '-':<18} {mark}{extra}"
        )
        for err in item.get("errors") or []:
            print(f"  {'':<12} · {err}")
    if used_cache and age_hours is not None:
        print(f"  缓存    : {age_hours:.1f} 小时前（TTL {ttl_hours:g}h；--refresh 强制联网）")
    elif not results:
        print("  来源    : 无缓存（--offline）")
    else:
        print("  来源    : GitHub API（刚查询）")
    if delta:
        changed = [
            entry["name"] for entry in delta.values()
            if entry["readme"] == "changed" or entry["release_notes"] == "changed"
        ]
        summary = "、".join(changed) + " 有变化" if changed else "README / release notes 无变化"
        print(f"  变更    : {summary}{f'（{delta_path}）' if delta_path else ''}")
    elif used_cache:
        print("  变更    : 使用缓存，未重新比对（--refresh 重新生成）")

    print("\n== NEXT ==")
    if status == "in-sync":
        print("下一步 : 无需改文档；上游发版后再跑一次（或 --offline 读缓存）")
        print("该读   : -")
        print("若失败 : API 限流 → 设 GITHUB_TOKEN 或 --offline")
        print("禁止   : 把缓存当成实时结果 / 未核对就改基线")
    elif status == "drift":
        print("下一步 : 按下面清单重读并重跑；确认后更新 scripts/data/upstreams.json 的 observed/tested_baseline/checked_at")
        print("该读   : " + ("；".join(read_list) if read_list else "references/tool-choice.md Neutron 运行时与 CLI"))
        print("若失败 : 上游命令变了但 skill 没更新 → 先改文档再加 case，不要直接升级生产 prefix")
        print("禁止   : 未 teardown + 快照就 neutron update / 把 observed 当已验证基线")
    else:
        print("下一步 : 网络或 API 不可用：稍后重试，或 --offline 读已有缓存")
        print("该读   : scripts/data/upstreams.json（确认 repo 与 observed 填写）")
        print("若失败 : 无缓存时退出码 3 = 无法判定，不要假装核对过")
        print("禁止   : 把 undetermined 当 in-sync")

sys.exit(0 if status == "in-sync" else 3)
PY
