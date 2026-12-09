#!/usr/bin/env bash
# research-app.sh —— 查资料：本地 vendor/案例文档 + 可选抓取指定 URL + 记录人工结论。
#
# 用法：
#   research-app.sh --app "<软件名>" [--vendor <厂商>] [--run-dir <目录>] [--offline]
#   research-app.sh --app "Adobe Audition 2025" --url https://appdb.winehq.org/...
#   research-app.sh --app "..." --record "AppDB 评级 Gold；已知 workaround：虚拟桌面"
#
# 为什么这样设计：
#   「先查再动手」是本 skill 的第一原则，但**脚本不该替 agent 猜 URL**——AppDB / Bugzilla
#   的搜索端点经常变，猜错比不查更糟。所以本脚本：
#     · 本地：扫 references/vendor-*.md、compatibility.md、cases/，给出可读片段与行号
#     · 联网：只抓你**明确给出**的 --url（带缓存，失败不影响退出码）
#     · 记录：--record 把人工/agent 查到的结论写回 research.json，供 plan 与 evolve 复用
#   查询词与权威站点入口会打印出来，由 agent 用自己的联网工具去查。
#
# 退出码：0 有收获（本地命中 / URL 抓到 / 有记录）；2 参数错误；
#         3 什么都没查到（降级：需要 agent 自行联网，或按通用五层关卡走）
# shellcheck shell=bash

set -uo pipefail
# shellcheck source=lib/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

APP=""; VENDOR=""; RUN_DIR=""; OFFLINE=0; JSON=0
URLS=(); RECORDS=()

usage() { sed -n '2,24p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while [ "$#" -gt 0 ]; do
    case "$1" in
        --app)     [ "$#" -ge 2 ] || { wpa_err "--app 缺少取值"; exit 2; }; APP="$2"; shift 2 ;;
        --vendor)  [ "$#" -ge 2 ] || { wpa_err "--vendor 缺少取值"; exit 2; }; VENDOR="$2"; shift 2 ;;
        --run-dir) [ "$#" -ge 2 ] || { wpa_err "--run-dir 缺少取值"; exit 2; }; RUN_DIR="$2"; shift 2 ;;
        --url)     [ "$#" -ge 2 ] || { wpa_err "--url 缺少取值"; exit 2; }; URLS+=("$2"); shift 2 ;;
        --record)  [ "$#" -ge 2 ] || { wpa_err "--record 缺少取值"; exit 2; }; RECORDS+=("$2"); shift 2 ;;
        --offline) OFFLINE=1; shift ;;
        --json)    JSON=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) wpa_err "未知参数: $1"; usage >&2; exit 2 ;;
    esac
done

[ -n "$APP" ] || { wpa_err '缺少 --app "<软件名>"'; usage >&2; exit 2; }

RUN_DIR="$(wpa_run_dir_use "$RUN_DIR" "$(wpa_slug "$APP")")" || { wpa_err "无法创建 run-dir"; exit 1; }
OUT="$RUN_DIR/research.json"
CACHE_DIR="$WPA_STATE_DIR/cache/research"
mkdir -p "$CACHE_DIR" 2>/dev/null || true

# ---------------------------------------------------------------- 关键词
# 去掉版本号与通用词，剩下的才是有检索价值的词
KEYWORDS="$(printf '%s %s' "$APP" "$VENDOR" | tr 'A-Z' 'a-z' | tr -cs 'a-z0-9' '\n' \
    | grep -Ev '^(v?[0-9]+([.][0-9]+)*|pro|plus|bit|bits|win|windows|x64|x86|64bit|32bit|setup|install|installer|app|software|edition|standard)$' \
    | awk 'length($0) >= 3' | sort -u || true)"
[ -n "$KEYWORDS" ] || KEYWORDS="$(printf '%s' "$APP" | tr 'A-Z' 'a-z' | tr -cs 'a-z0-9' '\n' | head -3)"
KW_RE="$(printf '%s' "$KEYWORDS" | paste -sd'|' -)"

# ---------------------------------------------------------------- 本地扫描
HITS_TSV="$RUN_DIR/logs/research-local.tsv"
mkdir -p "$RUN_DIR/logs" 2>/dev/null || true
: > "$HITS_TSV"
N_LOCAL=0
if [ -n "$KW_RE" ]; then
    for f in "$WPA_ROOT"/references/vendor-*.md "$WPA_ROOT"/references/compatibility.md \
             "$WPA_ROOT"/references/cases/*.md; do
        [ -f "$f" ] || continue
        rel="${f#$WPA_ROOT/}"
        grep -in -m3 -E "$KW_RE" "$f" 2>/dev/null | while IFS= read -r line; do
            ln="${line%%:*}"
            txt="${line#*:}"
            txt="$(printf '%s' "$txt" | tr '\t' ' ' | cut -c1-200)"
            printf '%s\t%s\t%s\n' "$rel" "$ln" "$txt" >> "$HITS_TSV"
        done
    done
    N_LOCAL="$(wc -l < "$HITS_TSV" 2>/dev/null | tr -d ' ' || echo 0)"
fi

# ---------------------------------------------------------------- URL 抓取（带缓存）
URL_TSV="$RUN_DIR/logs/research-urls.tsv"
: > "$URL_TSV"
N_URL=0; N_URL_FAIL=0
if [ "${#URLS[@]}" -gt 0 ] && [ "$OFFLINE" -eq 0 ]; then
    for url in "${URLS[@]}"; do
        case "$url" in
            http://*|https://*) ;;
            *) wpa_warn "跳过非 http(s) URL: $url"; N_URL_FAIL=$((N_URL_FAIL + 1)); continue ;;
        esac
        key="$(printf '%s' "$url" | sha1sum 2>/dev/null | cut -c1-16 || printf 'nourl')"
        cache="$CACHE_DIR/$key.html"
        cached=0
        if [ -s "$cache" ]; then
            cached=1
        elif wpa_have curl; then
            if curl -fsSL --max-time 25 -A 'wine-pro-app-adapter research' -o "$cache" "$url" 2>/dev/null; then
                cached=0
            else
                printf '%s\t%s\t%s\t%s\n' "$url" "error" "" "" >> "$URL_TSV"
                N_URL_FAIL=$((N_URL_FAIL + 1))
                continue
            fi
        else
            printf '%s\t%s\t%s\t%s\n' "$url" "no-curl" "" "" >> "$URL_TSV"
            N_URL_FAIL=$((N_URL_FAIL + 1))
            continue
        fi
        parsed="$(python3 - "$cache" <<'PY' 2>/dev/null || true
import html, re, sys
try:
    raw = open(sys.argv[1], encoding="utf-8", errors="replace").read()
except OSError:
    sys.exit(0)
raw = re.sub(r"(?is)<(script|style)[^>]*>.*?</\1>", " ", raw)
m = re.search(r"(?is)<title[^>]*>(.*?)</title>", raw)
title = html.unescape(m.group(1)).strip() if m else ""
text = re.sub(r"(?s)<[^>]+>", " ", raw)
text = re.sub(r"\s+", " ", html.unescape(text)).strip()
print(title.replace("\t", " ")[:120])
print(text.replace("\t", " ")[:900])
PY
)"
        title="$(printf '%s' "$parsed" | sed -n '1p')"
        snippet="$(printf '%s' "$parsed" | sed -n '2p')"
        status="fetched"; [ "$cached" -eq 1 ] && status="cached"
        printf '%s\t%s\t%s\t%s\n' "$url" "$status" "$title" "$snippet" >> "$URL_TSV"
        N_URL=$((N_URL + 1))
    done
elif [ "${#URLS[@]}" -gt 0 ] && [ "$OFFLINE" -eq 1 ]; then
    wpa_warn "--offline：跳过 ${#URLS[@]} 个 URL 抓取"
fi

# ---------------------------------------------------------------- 合并写入 research.json
python3 - "$OUT" "$APP" "$VENDOR" "$HITS_TSV" "$URL_TSV" "$(wpa_iso)" \
        "$KW_RE" "${RECORDS[@]:-}" <<'PY' || { wpa_err "research.json 写入失败"; exit 1; }
import json, os, sys
out, app, vendor, hits_tsv, url_tsv, ts, kw_re = sys.argv[1:8]
records = [r for r in sys.argv[8:] if r]

prev = {}
if os.path.exists(out):
    try:
        prev = json.load(open(out, encoding="utf-8"))
    except Exception:
        prev = {}

def read_tsv(path, ncols):
    rows = []
    if not os.path.isfile(path):
        return rows
    for line in open(path, encoding="utf-8", errors="replace"):
        parts = line.rstrip("\n").split("\t")
        if len(parts) >= ncols:
            rows.append(parts[:ncols])
    return rows

local_hits = [{"file": r[0], "line": r[1], "snippet": r[2]} for r in read_tsv(hits_tsv, 3)]
urls = []
for r in read_tsv(url_tsv, 4):
    urls.append({"url": r[0], "status": r[1], "title": r[2], "snippet": r[3]})

queries = [
    f"{app} wine",
    f"{app} appdb winehq",
    f"{app} wine bug workaround",
    f"{app} linux wine 安装",
]
notes = list(prev.get("notes") or [])
for rec in records:
    notes.append({"ts": ts, "text": rec})

data = {
    "schema": 1,
    "app": app,
    "vendor": vendor,
    "updated": ts,
    "keywords": kw_re,
    "queries": queries,
    "local_hits": local_hits,
    "urls": urls,
    "notes": notes,
    "entry_points": [
        "https://appdb.winehq.org/",
        "https://bugs.winehq.org/",
    ],
}
tmp = out + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, out)
PY

N_NOTES=0
[ -f "$OUT" ] && N_NOTES="$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1],encoding="utf-8")).get("notes",[])))' "$OUT" 2>/dev/null || echo 0)"

# ---------------------------------------------------------------- 输出
wpa_head "资料检索: $APP"
wpa_note "run-dir   : $RUN_DIR"
wpa_note "关键词    : $KW_RE"
wpa_note "本地命中  : $N_LOCAL 条"
wpa_note "URL 抓取  : 成功 $N_URL / 失败 $N_URL_FAIL"
wpa_note "人工记录  : $N_NOTES 条"

if [ "$N_LOCAL" -gt 0 ]; then
    printf '\n  本地文档命中（前 12 条）:\n'
    head -12 "$HITS_TSV" | while IFS=$'\t' read -r f ln txt; do
        printf '    %s:%s\n      %s\n' "$f" "$ln" "$txt"
    done
fi

if [ "$N_URL" -gt 0 ]; then
    printf '\n  URL 抓取:\n'
    while IFS=$'\t' read -r url status title snippet; do
        [ -n "$url" ] || continue
        printf '    [%s] %s\n      %s\n' "$status" "$url" "${title:-（无标题）}"
        [ -n "$snippet" ] && printf '      %s\n' "$(printf '%s' "$snippet" | cut -c1-160)"
    done < "$URL_TSV"
fi

printf '\n  建议查询词:\n'
printf '    · %s wine\n' "$APP"
printf '    · %s appdb winehq\n' "$APP"
printf '    · %s wine bug workaround\n' "$APP"
printf '  权威入口: https://appdb.winehq.org/ 、 https://bugs.winehq.org/\n'
printf '  查到结论后写回: scripts/research-app.sh --app "%s" --run-dir "%s" --record "<结论>"\n' "$APP" "$RUN_DIR"

if [ "$JSON" -eq 1 ] && [ -f "$OUT" ]; then
    printf '\n  research.json:\n'
    sed 's/^/    /' "$OUT"
fi

if [ "$N_LOCAL" -eq 0 ] && [ "$N_URL" -eq 0 ] && [ "$N_NOTES" -eq 0 ]; then
    wpa_next \
        "用 agent 自带的联网工具按上面查询词查 AppDB / Bugzilla，再用 --record 写回结论" \
        "references/methodology.md（通用五层关卡）、references/compatibility.md" \
        "查不到任何资料 → 按通用五层关卡走，并在 case 里记「无先例」，这本身是有价值的结论" \
        "凭印象编造 workaround / 把社区配方当成官方保证"
    exit 3
fi

wpa_next \
    "scripts/plan.sh --run-dir \"$RUN_DIR\" --app \"$APP\" --prefix <prefix> --installer <安装包>（把预检+案例+资料合成 plan.json）" \
    "$RUN_DIR/research.json、命中的 references/vendor-*.md 与 cases/*.md" \
    "资料与预检冲突时以**实测**为准：先按 plan 装，再把差异记进 case" \
    "把社区配方当官方保证 / 产品专属 workaround 跨产品套用"
exit 0
