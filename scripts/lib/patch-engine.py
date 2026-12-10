#!/usr/bin/env python3
"""patch-engine.py —— 补丁引擎：解析补丁定义、执行动作、维护账本、验证与回滚。

只做"声明式动作 + 文件/注册表编辑 + 调仓库脚本"，不猜、不做未声明的事。
所有写操作前先备份，账本记录到 <prefix>/.wine-patches/ledger.json，因此每个补丁都能 undo。

子命令：
  list     列出补丁库与本 prefix 的账本状态
  suggest  由 gate.json / 日志 / 症状推出建议补丁（只建议）
  plan     解析某个补丁：占位符、冲突、将要做什么（dry-run）
  apply    执行补丁（写文件/注册表/调脚本），逐动作更新账本
  undo     回滚某个补丁（恢复备份 + 执行 undo 动作）
  verify   只跑验证项

退出码：0 成功；1 动作或验证失败；2 参数错误；3 需要人确认（冲突/缺占位符/实验性补丁未授权）
"""
import argparse
import datetime
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys

FORBIDDEN = [
    (r"wineboot\s+(-u|--update)", "wineboot -u 会 revert 定制 Wine 的 patched builtin"),
    (r"(^|\s)sudo(\s|$)", "本 skill 不需要 root"),
    (r"pkill|killall|wineserver\s+-k", "会打断用户正在运行的程序，需要人确认"),
    (r"rm\s+-rf", "rm -rf 不在允许动作内（用快照回滚）"),
    (r"UNPP|unpp", "授权绕过工具不在允许范围"),
]

STALE_RE = re.compile(r"/(?:run/media|mnt)/[^\s\"'=,;)]+")


def now():
    return datetime.datetime.now().astimezone().isoformat(timespec="seconds")


def die(code, msg):
    print(f"  ❌ {msg}", file=sys.stderr)
    sys.exit(code)


def load_json(path, what, required=True):
    if not path:
        if required:
            die(2, f"缺 {what} 路径")
        return None
    if not os.path.isfile(path):
        die(2, f"{what} 不存在: {path}")
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except Exception as exc:  # noqa: BLE001
        die(2, f"{what} 不是合法 JSON: {path}（{exc}）")


def atomic_write(path, text):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write(text)
    os.replace(tmp, path)


# ---------------------------------------------------------------- 占位符
def detect_nvidia_icd():
    for cand in (
        "/usr/share/vulkan/icd.d/nvidia_icd.json",
        "/etc/vulkan/icd.d/nvidia_icd.json",
        "/usr/share/vulkan/icd.d/nvidia_icd.x86_64.json",
    ):
        if os.path.isfile(cand):
            return cand
    return ""


def detect_vdesk():
    for cmd in (["xrandr"], ["wlr-randr"]):
        try:
            out = subprocess.run(cmd, capture_output=True, text=True, timeout=10).stdout
        except Exception:  # noqa: BLE001
            continue
        m = re.search(r"(\d{3,5})x(\d{3,5})\s+\d+\.\d+\*", out) or re.search(r"(\d{3,5})x(\d{3,5})", out)
        if m:
            w, h = int(m.group(1)), int(m.group(2))
            # 虚拟桌面要比屏幕小一圈，否则贴边时命中测试会判成标题栏
            return f"{max(w - 128, 640)}x{max(h - 128, 480)}"
    return ""


def build_context(args):
    prefix = os.path.abspath(args.prefix) if args.prefix else ""
    neutron = bool(prefix) and any(
        os.path.isfile(os.path.join(prefix, n))
        for n in ("neutron-natives-staged.json", "neutron-appenv.conf", "neutron-env.conf")
    )
    env_file = os.path.join(prefix, "neutron-env.conf") if neutron else os.path.join(prefix, ".wine-patches", "env.conf")
    ctx = {
        "prefix": prefix,
        "prefix_name": os.path.basename(prefix.rstrip("/")) if prefix else "",
        "env_file": env_file,
        "run_dir": args.run_dir or "",
        "repo": args.repo or "",
        "home": os.path.expanduser("~"),
        "nvidia_icd": detect_nvidia_icd(),
        "vkd3d_cache": os.path.join(prefix, ".wine-patches", "vkd3d-cache") if prefix else "",
        "vdesk_auto": args.vdesk or detect_vdesk(),
        "shim_dll": args.shim_dll or "",
        "shim_exports": args.shim_exports or "",
        "neutron_prefix": neutron,
        "custom_wine": bool(args.custom_wine),
    }
    return ctx


PLACEHOLDER_RE = re.compile(r"\{([a-z_]+)\}")


def detect_runtime_version(ctx):
    """优先环境变量，其次 prefix 的 neutron-env.conf；判定不了就返回空。"""
    for key in ("NEUTRON_WINE_VERSION", "WINE_VERSION"):
        value = os.environ.get(key, "").strip()
        if value:
            return value
    env_file = ctx.get("env_file", "")
    if env_file and os.path.isfile(env_file):
        try:
            with open(env_file, encoding="utf-8", errors="replace") as fh:
                for line in fh:
                    m = re.match(r"(?:export\s+)?NEUTRON_WINE_VERSION=['\"]?([^'\"\s]+)", line)
                    if m:
                        return m.group(1)
        except OSError:
            pass
    return ""


def version_tuple(value):
    text = str(value or "").strip().lower()
    if text.startswith("wine-"):
        text = text[5:]
    text = text.lstrip("v")
    m = re.search(r"(\d+\.\d+)-(\d+)", text)
    if m:
        return (tuple(int(x) for x in m.group(1).split(".")), int(m.group(2)))
    nums = tuple(int(x) for x in re.findall(r"\d+", text))
    return (nums, 0) if nums else None


def check_applies_to(patch, ctx):
    """返回 (verdict, runtime, reason)；verdict: none | ok | outside | unknown。"""
    spec = patch.get("applies_to") or {}
    if not spec:
        return "none", "", ""
    runtime = detect_runtime_version(ctx)
    if not runtime:
        return "unknown", "", "补丁声明了 applies_to，但无法判定当前运行时版本（设 NEUTRON_WINE_VERSION）"
    current = version_tuple(runtime)
    if current is None:
        return "unknown", runtime, f"无法解析运行时版本: {runtime}"
    low = spec.get("runtime_min")
    high = spec.get("runtime_max")
    if low and version_tuple(low) and current < version_tuple(low):
        return "outside", runtime, f"补丁适用于 >= {low}，当前 {runtime}"
    if high and version_tuple(high) and current > version_tuple(high):
        return "outside", runtime, f"补丁适用于 <= {high}，当前 {runtime}（可能已被上游修复，确认后再用）"
    return "ok", runtime, ""



def resolve(text, ctx, problems, where):
    if not isinstance(text, str):
        return text

    def sub(m):
        key = m.group(1)
        val = ctx.get(key)
        if val in (None, ""):
            problems.append(f"{where}: 占位符 {{{key}}} 无法解析（缺前置条件或需显式传参）")
            return m.group(0)
        return str(val)

    return PLACEHOLDER_RE.sub(sub, text)


def resolve_patch(patch, ctx):
    """返回 (解析后的动作列表, 问题列表)。"""
    problems = []
    out = {}
    for section in ("actions", "undo", "verify", "conflicts"):
        items = patch.get(section) or []
        resolved = []
        for i, item in enumerate(items):
            item = json.loads(json.dumps(item))
            for key, val in list(item.items()):
                if isinstance(val, str):
                    item[key] = resolve(val, ctx, problems, f"{section}[{i}].{key}")
                elif isinstance(val, dict):
                    item[key] = {k: resolve(v, ctx, problems, f"{section}[{i}].{key}.{k}") for k, v in val.items()}
                elif isinstance(val, list):
                    item[key] = [resolve(v, ctx, problems, f"{section}[{i}].{key}") for v in val]
            resolved.append(item)
        out[section] = resolved
    return out, problems


# ---------------------------------------------------------------- 账本
def ledger_path(prefix):
    return os.path.join(prefix, ".wine-patches", "ledger.json")


def ledger_load(prefix):
    path = ledger_path(prefix)
    if not os.path.isfile(path):
        return {"schema": 1, "entries": []}
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
    except Exception:  # noqa: BLE001
        return {"schema": 1, "entries": []}
    data.setdefault("entries", [])
    return data


def ledger_save(prefix, data):
    atomic_write(ledger_path(prefix), json.dumps(data, ensure_ascii=False, indent=2) + "\n")


def find_entry(ledger, pid):
    for e in ledger.get("entries", []):
        if e.get("id") == pid and not e.get("undone_at"):
            return e
    return None


def fingerprint(patch, resolved):
    blob = json.dumps({"a": resolved["actions"], "u": resolved["undo"]}, sort_keys=True, ensure_ascii=False)
    return hashlib.sha1(blob.encode("utf-8")).hexdigest()[:16]


# ---------------------------------------------------------------- 备份
def backup_file(path, backup_root, entry):
    if not os.path.isfile(path):
        return None
    rel = path.lstrip("/").replace(os.sep, "_")
    dst = os.path.join(backup_root, rel)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if not os.path.exists(dst):
        shutil.copy2(path, dst)
    entry.setdefault("backups", [])
    if not any(b["orig"] == path for b in entry["backups"]):
        entry["backups"].append({"orig": path, "backup": dst})
    return dst


# ---------------------------------------------------------------- 动作
def guard_cmd(cmd):
    for pat, why in FORBIDDEN:
        if re.search(pat, cmd):
            die(3, f"拒绝执行 `{cmd}`：{why}")


def act_env_file(action, ctx, entry, backup_root, dry):
    path = ctx["env_file"]
    sets = action.get("set") or {}
    unsets = action.get("unset") or []
    if dry:
        return {"kind": "env_file", "path": path, "set": sets, "unset": unsets, "dry": True}
    os.makedirs(os.path.dirname(path), exist_ok=True)
    existed = os.path.isfile(path)
    backup_file(path, backup_root, entry)
    lines = []
    if existed:
        with open(path, encoding="utf-8", errors="replace") as fh:
            lines = fh.read().splitlines()
    else:
        lines = ["# 由 wine-pro-app-adapter patch.sh 维护：KEY=VALUE，每行一条；行首 # 为注释"]
    for key, val in sets.items():
        prefix = f"{key}="
        replaced = False
        for i, ln in enumerate(lines):
            if ln.strip().startswith(prefix):
                lines[i] = f"{key}={val}"
                replaced = True
                break
        if not replaced:
            lines.append(f"{key}={val}")
    if unsets:
        lines = [ln for ln in lines if not any(ln.strip().startswith(f"{k}=") for k in unsets)]
    atomic_write(path, "\n".join(lines) + "\n")
    return {"kind": "env_file", "path": path, "set": sets, "unset": unsets, "created": not existed}


def act_touch_file(action, ctx, entry, backup_root, dry):
    path = action["path"]
    if dry:
        return {"kind": "touch_file", "path": path, "dry": True}
    if os.path.exists(path):
        return {"kind": "touch_file", "path": path, "noop": "已存在"}
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "a", encoding="utf-8"):
        pass
    return {"kind": "touch_file", "path": path, "created": True}


def act_file_copy(action, ctx, entry, backup_root, dry):
    src, dst = action["src"], action["dst"]
    if not os.path.isfile(src):
        die(1, f"file_copy 源文件不存在: {src}")
    if dry:
        return {"kind": "file_copy", "src": src, "dst": dst, "dry": True}
    os.makedirs(os.path.dirname(dst) or ".", exist_ok=True)
    backup_file(dst, backup_root, entry)
    shutil.copy2(src, dst)
    return {"kind": "file_copy", "src": src, "dst": dst}


def act_file_delete(action, ctx, entry, backup_root, dry):
    path = action["path"]
    if dry:
        return {"kind": "file_delete", "path": path, "dry": True}
    if not os.path.isfile(path):
        return {"kind": "file_delete", "path": path, "noop": "文件不存在"}
    backup_file(path, backup_root, entry)
    os.unlink(path)
    return {"kind": "file_delete", "path": path, "deleted": True}


def reg_section(key):
    k = key
    for head in ("HKCU\\", "HKEY_CURRENT_USER\\"):
        if k.startswith(head):
            k = k[len(head):]
            break
    return k


def reg_edit(user_reg, section_key, sets=None, deletes=None, dry=False, sets_dword=None):
    section = reg_section(section_key)
    header = "[" + section.replace("\\", "\\\\") + "]"
    if not os.path.isfile(user_reg):
        if dry:
            return {"kind": "reg", "path": user_reg, "section": section, "dry": True, "note": "user.reg 不存在"}
        die(1, f"user.reg 不存在: {user_reg}")
    with open(user_reg, encoding="utf-8", errors="replace") as fh:
        lines = fh.read().splitlines()

    start = None
    for i, ln in enumerate(lines):
        if ln.startswith(header):
            start = i
            break
    if start is None:
        if dry:
            return {"kind": "reg", "path": user_reg, "section": section, "dry": True, "note": "段不存在，将新建"}
        lines.append("")
        lines.append(f"{header} {int(datetime.datetime.now().timestamp())}")
        start = len(lines) - 1

    end = len(lines)
    for i in range(start + 1, len(lines)):
        if lines[i].startswith("["):
            end = i
            break

    changed = []
    for name, value in (sets or {}).items():
        pat = f'"{name}"='
        hit = None
        for i in range(start + 1, end):
            if lines[i].startswith(pat):
                hit = i
                break
        newline = f'"{name}"="{value}"'
        if hit is not None:
            if lines[hit] != newline:
                lines[hit] = newline
                changed.append(f"{name}={value}")
        else:
            lines.insert(end, newline)
            end += 1
            changed.append(f"{name}={value}")

    for name, value in (sets_dword or {}).items():
        pat = f'"{name}"='
        hit = None
        for i in range(start + 1, end):
            if lines[i].startswith(pat):
                hit = i
                break
        newline = f'"{name}"=dword:{int(value):08x}'
        if hit is not None:
            if lines[hit] != newline:
                lines[hit] = newline
                changed.append(f"{name}=dword:{int(value):08x}")
        else:
            lines.insert(end, newline)
            end += 1
            changed.append(f"{name}=dword:{int(value):08x}")

    for name in (deletes or []):
        pat = f'"{name}"='
        keep = []
        removed = False
        for i in range(start + 1, end):
            if lines[i].startswith(pat):
                removed = True
                continue
            keep.append(lines[i])
        if removed:
            lines[start + 1:end] = keep
            end = start + 1 + len(keep)
            changed.append(f"-{name}")

    if not dry and changed:
        atomic_write(user_reg, "\n".join(lines) + "\n")
    return {"kind": "reg", "path": user_reg, "section": section, "changed": changed, "dry": dry}


def act_reg(action, ctx, entry, backup_root, dry):
    user_reg = os.path.join(ctx["prefix"], "user.reg")
    if not dry:
        backup_file(user_reg, backup_root, entry)
    return reg_edit(user_reg, action["key"], action.get("values"), action.get("delete"), dry,
                    action.get("values_dword"))


def act_script(action, ctx, entry, backup_root, dry):
    cmd = action["cmd"]
    guard_cmd(cmd)
    if dry:
        return {"kind": "script", "cmd": cmd, "dry": True}
    env = dict(os.environ)
    env["WINEPREFIX"] = ctx["prefix"]
    proc = subprocess.run(cmd, shell=True, cwd=ctx["repo"] or None, env=env,
                          capture_output=True, text=True, timeout=900)
    tail = (proc.stdout + proc.stderr).strip().splitlines()[-6:]
    return {"kind": "script", "cmd": cmd, "exit": proc.returncode, "tail": tail}


def act_rewrite_paths(action, ctx, entry, backup_root, dry, gate):
    if not gate:
        die(3, "rewrite_paths 需要 --gate <gate.json>（要改哪些路径来自闸门的 stale_paths）")
    stale = gate.get("stale_paths") or []
    results = []
    for item in stale:
        f, old, new = item.get("file"), item.get("old"), item.get("new")
        if not f or not old:
            continue
        if not new:
            results.append({"file": f, "old": old, "skipped": "闸门没找到新位置，需人工确认"})
            continue
        if not os.path.isfile(f):
            results.append({"file": f, "old": old, "skipped": "文件已不存在"})
            continue
        if dry:
            results.append({"file": f, "old": old, "new": new, "dry": True})
            continue
        backup_file(f, backup_root, entry)
        with open(f, encoding="utf-8", errors="replace") as fh:
            text = fh.read()
        if old not in text:
            results.append({"file": f, "old": old, "skipped": "文件里已没有该路径（可能已被改写）"})
            continue
        atomic_write(f, text.replace(old, new))
        results.append({"file": f, "old": old, "new": new, "rewritten": True})
    return {"kind": "rewrite_paths", "results": results}


def act_launcher_hint(action, ctx, entry, backup_root, dry):
    hints = entry.setdefault("hints", {})
    for key, val in (action.get("set") or {}).items():
        hints[key] = val
    for key in (action.get("unset") or []):
        hints.pop(key, None)
    return {"kind": "launcher_hint", "hints": dict(hints), "dry": dry}


def act_manual(action, ctx, entry, backup_root, dry):
    return {"kind": "manual", "note": action.get("note", "")}


def act_shim(action, ctx, entry, backup_root, dry, args):
    if not args.allow_shim:
        die(3, "shim 属于 L2 实验性补丁：需要 --allow-shim 显式授权")
    dll = action["dll"]
    exports = [e.strip() for e in str(action["exports"]).split(",") if e.strip()]
    outdir = action["out"]
    if not dll or not exports:
        die(3, "shim 需要 --shim-dll 与 --shim-exports")
    if dry:
        return {"kind": "shim", "dll": dll, "exports": exports, "out": outdir, "dry": True}
    if not shutil.which("winegcc"):
        die(3, "缺 winegcc：无法生成 shim（装 wine 开发工具链）")
    os.makedirs(outdir, exist_ok=True)
    src = os.path.join(outdir, f"{dll}.c")
    spec = os.path.join(outdir, f"{dll}.spec")
    body = ["#include <windows.h>", "", "BOOL WINAPI DllMain(HINSTANCE h, DWORD r, LPVOID p) { return TRUE; }", ""]
    for name in exports:
        body.append(f"void WINAPI {name}(void) {{ }}")
    atomic_write(src, "\n".join(body) + "\n")
    atomic_write(spec, "\n".join(f"@ stdcall {name}()" for name in exports) + "\n")
    target = os.path.join(outdir, f"{dll}.dll")
    proc = subprocess.run(["winegcc", "-shared", "-o", target, src, spec],
                          capture_output=True, text=True, timeout=300)
    produced = target + ".so"
    ok = os.path.isfile(produced)
    return {"kind": "shim", "dll": dll, "exports": exports, "produced": produced if ok else "",
            "exit": proc.returncode, "tail": (proc.stdout + proc.stderr).strip().splitlines()[-5:],
            "note": "只生成 stub，是否能被加载未验证（需 WINEDLLPATH + override 实测）"}


def act_restore_backups(action, ctx, entry, backup_root, dry):
    results = []
    for b in reversed(entry.get("backups") or []):
        orig, bak = b["orig"], b["backup"]
        if not os.path.isfile(bak):
            results.append({"orig": orig, "skipped": "备份不存在"})
            continue
        if dry:
            results.append({"orig": orig, "dry": True})
            continue
        os.makedirs(os.path.dirname(orig) or ".", exist_ok=True)
        shutil.copy2(bak, orig)
        results.append({"orig": orig, "restored": True})
    return {"kind": "restore_backups", "results": results}


# ---------------------------------------------------------------- 验证
def scan_stale(prefix):
    out = []
    if not os.path.isdir(prefix):
        return out
    for name in os.listdir(prefix):
        if not (name.startswith("neutron-") and (name.endswith(".conf") or name.endswith(".json"))):
            continue
        path = os.path.join(prefix, name)
        try:
            with open(path, encoding="utf-8", errors="replace") as fh:
                text = fh.read()
        except OSError:
            continue
        for p in sorted(set(STALE_RE.findall(text))):
            if not os.path.exists(p):
                out.append({"file": path, "old": p})
    return out


def run_verify(items, ctx, entry, args):
    results = []
    for item in items:
        kind = item.get("kind")
        if kind == "env_has":
            path = ctx["env_file"]
            ok = False
            if os.path.isfile(path):
                with open(path, encoding="utf-8", errors="replace") as fh:
                    for ln in fh:
                        if ln.strip().startswith(f"{item['key']}="):
                            val = ln.strip().split("=", 1)[1]
                            ok = ("value" not in item) or (val == item["value"])
                            break
            results.append({"kind": kind, "key": item["key"], "status": "pass" if ok else "fail"})
        elif kind == "reg_has":
            user_reg = os.path.join(ctx["prefix"], "user.reg")
            ok = False
            if os.path.isfile(user_reg):
                section = reg_section(item["key"])
                header = "[" + section.replace("\\", "\\\\") + "]"
                inside = False
                with open(user_reg, encoding="utf-8", errors="replace") as fh:
                    for ln in fh:
                        ln = ln.rstrip("\n")
                        if ln.startswith("["):
                            inside = ln.startswith(header)
                            continue
                        if inside and ln.startswith(f'"{item["name"]}"='):
                            raw = ln.split("=", 1)[1].strip()
                            if item.get("dword"):
                                want = f"dword:{int(item['value']):08x}"
                                ok = raw == want
                            else:
                                val = raw.strip('"')
                                ok = ("value" not in item) or (val == item["value"])
                            break
            results.append({"kind": kind, "name": item["name"], "status": "pass" if ok else "fail"})
        elif kind == "file_exists":
            ok = os.path.exists(item["path"])
            results.append({"kind": kind, "path": item["path"], "status": "pass" if ok else "fail"})
        elif kind == "cmd_exit0":
            guard_cmd(item["cmd"])
            env = dict(os.environ)
            env["WINEPREFIX"] = ctx["prefix"]
            try:
                proc = subprocess.run(item["cmd"], shell=True, cwd=ctx["repo"] or None, env=env,
                                      capture_output=True, text=True, timeout=600)
                status = "pass" if proc.returncode == 0 else "fail"
                detail = f"exit={proc.returncode}"
            except Exception as exc:  # noqa: BLE001
                status, detail = "undetermined", str(exc)
            results.append({"kind": kind, "cmd": item["cmd"], "status": status, "detail": detail})
        elif kind == "hint_has":
            hints = (entry or {}).get("hints") or {}
            ok = item["key"] in hints
            results.append({"kind": kind, "key": item["key"], "status": "pass" if ok else "fail"})
        elif kind == "no_stale_path":
            stale = scan_stale(ctx["prefix"])
            results.append({"kind": kind, "status": "pass" if not stale else "fail", "stale": stale})
        else:
            results.append({"kind": kind, "status": "undetermined", "detail": "未实现的验证类型"})
    return results


# ---------------------------------------------------------------- 冲突
def detect_conflicts(conflicts, ctx, prefix):
    out = []
    for c in conflicts:
        kind = c.get("kind")
        if kind == "file_exists":
            if os.path.exists(c["path"]):
                out.append({"kind": kind, "path": c["path"], "reason": c.get("reason", "已存在"), "soft": True})
        elif kind == "custom_wine":
            if ctx["custom_wine"] or ctx["neutron_prefix"]:
                out.append({"kind": kind, "reason": c.get("reason", "定制 Wine 已处理")})
        elif kind == "neutron_prefix":
            if ctx["neutron_prefix"]:
                out.append({"kind": kind, "reason": c.get("reason", "Neutron prefix 已处理")})
        elif kind == "reg_value_exists":
            user_reg = os.path.join(prefix, "user.reg")
            if os.path.isfile(user_reg):
                with open(user_reg, encoding="utf-8", errors="replace") as fh:
                    text = fh.read()
                if f'"{c.get("name")}"=' in text:
                    out.append({"kind": kind, "name": c.get("name"), "reason": c.get("reason", "注册表已有该值")})
        else:
            out.append({"kind": kind, "reason": c.get("reason", "未知冲突类型"), "undetermined": True})
    return out


def needs_reg(patch_resolved):
    return any(a.get("kind") == "reg" for a in patch_resolved["actions"] + patch_resolved["undo"])


# ---------------------------------------------------------------- 子命令
def cmd_list(args):
    doc = load_json(args.patches, "patches.json")
    ledger = ledger_load(args.prefix) if args.prefix else {"entries": []}
    applied = {e["id"]: e for e in ledger.get("entries", []) if not e.get("undone_at")}
    patches = doc.get("patches", [])
    visible = [p for p in patches if getattr(args, "all", False) or p.get("status", "active") != "retired"]
    retired = len(patches) - len([p for p in patches if p.get("status", "active") != "retired"])
    print(f"  补丁库 {len(patches)} 个（退役 {retired}，--all 显示）；本 prefix 已应用 {len(applied)} 个")
    for p in visible:
        state = "已应用" if p["id"] in applied else "未应用"
        flags = []
        if p.get("requires_confirm"):
            flags.append("需确认")
        if p.get("experimental"):
            flags.append("实验性")
        if p.get("status") == "retired":
            flags.append("已退役")
        spec = p.get("applies_to") or {}
        if spec:
            flags.append(f"runtime {spec.get('runtime_min', '*')}..{spec.get('runtime_max', '*')}")
        print(f"    [{p.get('tier')}] {p['id']:<26} {state:<6} {'/'.join(flags):<10} {p.get('title', '')}")
    return 0


def cmd_suggest(args):
    doc = load_json(args.patches, "patches.json")
    gate = load_json(args.gate, "gate.json", required=False) if args.gate else None
    ledger = ledger_load(args.prefix) if args.prefix else {"entries": []}
    applied = {e["id"] for e in ledger.get("entries", []) if not e.get("undone_at")}
    ctx = build_context(args) if args.prefix else {"custom_wine": False, "neutron_prefix": False}

    warn_ids = set((gate or {}).get("warnings") or [])
    if (gate or {}).get("stale_paths"):
        warn_ids.add("stale-paths")
    log_text = ""
    if args.log and os.path.isfile(args.log):
        with open(args.log, encoding="utf-8", errors="replace") as fh:
            log_text = fh.read()
    symptoms = {s.strip().lower() for s in (args.symptom or [])}

    sig_doc = (load_json(args.signatures, "error-signatures.json", required=False)
               if args.signatures else None) or {"signatures": []}

    def match_signature(sig):
        trig = sig.get("match") or {}
        why = []
        if set(trig.get("gate_warning") or []) & warn_ids:
            why.append("闸门警告: " + ", ".join(sorted(set(trig.get("gate_warning") or []) & warn_ids)))
        if log_text and trig.get("log_regex"):
            hot = [pat for pat in trig["log_regex"] if re.search(pat, log_text)]
            if hot:
                why.append("日志: " + ", ".join(hot))
        if set(trig.get("symptom") or []) & symptoms:
            why.append("症状: " + ", ".join(sorted(set(trig.get("symptom") or []) & symptoms)))
        return why

    sig_hits = []
    for sig in sig_doc.get("signatures", []):
        why = match_signature(sig)
        if why:
            sig_hits.append({"id": sig.get("id"), "layer": sig.get("layer"),
                             "remedy": sig.get("remedy", ""), "ask": bool(sig.get("ask")),
                             "patches": sig.get("patches", []), "why": why})
    sig_hits.sort(key=lambda x: (x.get("layer") or 99, x["id"] or ""))

    out = []
    for p in doc.get("patches", []):
        if p.get("status", "active") == "retired":
            continue
        trig = p.get("trigger") or {}
        why = []
        if set(trig.get("gate_warning") or []) & warn_ids:
            why.append("闸门警告: " + ", ".join(sorted(set(trig.get("gate_warning") or []) & warn_ids)))
        if log_text and trig.get("log_regex"):
            counts = {pat: len(re.findall(pat, log_text)) for pat in trig["log_regex"]}
            need = trig.get("min_count", 1)
            hot = [f"{pat}×{n}" for pat, n in counts.items() if n >= need]
            if hot:
                why.append("日志: " + ", ".join(hot))
        if set(trig.get("symptom") or []) & symptoms:
            why.append("症状: " + ", ".join(sorted(set(trig.get("symptom") or []) & symptoms)))
        if not why:
            continue
        conflicts = detect_conflicts(p.get("conflicts") or [], ctx, args.prefix or "") if args.prefix else []
        out.append({
            "id": p["id"], "tier": p.get("tier"), "title": p.get("title", ""),
            "why": why, "confidence": p.get("confidence", ""),
            "requires_confirm": bool(p.get("requires_confirm")),
            "experimental": bool(p.get("experimental")),
            "applied": p["id"] in applied,
            "conflicts": conflicts,
            "side_effects": p.get("side_effects", ""),
        })

    out.sort(key=lambda x: (x["tier"] or "L9", x["id"]))
    if args.json:
        print(json.dumps({"schema": 1, "suggestions": out, "signatures": sig_hits},
                         ensure_ascii=False, indent=2))
        return 0
    if not out and not sig_hits:
        print("  · 没有命中任何补丁触发条件或错误签名")
        return 0
    if sig_hits:
        print(f"  命中签名 {len(sig_hits)} 条（处置建议，不一定有自动补丁）：")
        for sig in sig_hits:
            flag = " · 需人确认" if sig["ask"] else ""
            print(f"    [L{sig['layer']}] {sig['id']}{flag} — {sig['remedy']}")
        print("")
    if not out:
        return 0
    print(f"  建议补丁 {len(out)} 个（只建议，不自动应用）：")
    for s in out:
        flags = []
        if s["applied"]:
            flags.append("已应用")
        if s["requires_confirm"]:
            flags.append("需确认")
        if s["experimental"]:
            flags.append("实验性")
        print(f"    [{s['tier']}] {s['id']} {'/'.join(flags)}")
        print(f"        {s['title']}")
        for w in s["why"]:
            print(f"        触发: {w}")
        for c in s["conflicts"]:
            print(f"        ⛔ 冲突: {c.get('reason')}")
        if s["side_effects"]:
            print(f"        副作用: {s['side_effects']}")
    return 0


def prepare(args, need_prefix=True):
    if need_prefix and not args.prefix:
        die(2, "缺 --prefix")
    doc = load_json(args.patches, "patches.json")
    patch = next((p for p in doc.get("patches", []) if p["id"] == args.id), None)
    if not patch:
        die(2, f"补丁库里没有 id={args.id}")
    if not os.path.isdir(args.prefix):
        die(2, f"prefix 不存在: {args.prefix}")
    ctx = build_context(args)
    resolved, problems = resolve_patch(patch, ctx)
    gate = load_json(args.gate, "gate.json", required=False) if args.gate else None
    conflicts = detect_conflicts(patch.get("conflicts") or [], ctx, args.prefix)
    return patch, ctx, resolved, problems, gate, conflicts


def print_plan(patch, ctx, resolved, problems, conflicts, ledger):
    print(f"  补丁 {patch['id']}（{patch.get('tier')}）{patch.get('title', '')}")
    print(f"  副作用: {patch.get('side_effects', '（未声明）')}")
    print(f"  env_file: {ctx['env_file']}")
    if problems:
        for p in problems:
            print(f"  ❌ {p}")
    if conflicts:
        for c in conflicts:
            mark = "⏭️  软冲突" if c.get("soft") else "⛔ 冲突"
            print(f"  {mark}: {c.get('reason')}")
    print("  将执行:")
    for i, a in enumerate(resolved["actions"], 1):
        print(f"    {i}. {json.dumps(a, ensure_ascii=False)}")
    print("  验证项:")
    for v in resolved["verify"]:
        print(f"    · {json.dumps(v, ensure_ascii=False)}")
    e = find_entry(ledger, patch["id"])
    if e:
        print(f"  账本: 已应用于 {e.get('applied_at')}（指纹 {e.get('fingerprint')}）")


def cmd_plan(args):
    patch, ctx, resolved, problems, gate, conflicts = prepare(args)
    ledger = ledger_load(args.prefix)
    verdict, runtime, reason = check_applies_to(patch, ctx)
    if runtime:
        print(f"  运行时: {runtime}")
    if verdict in ("outside", "unknown"):
        print(f"  ⚠️ 适用范围: {reason}")
    print_plan(patch, ctx, resolved, problems, conflicts, ledger)
    if problems:
        return 3
    if verdict == "outside" and not args.allow_outdated:
        return 3
    hard = [c for c in conflicts if not c.get("soft")]
    if hard:
        return 3
    return 0


def run_actions(actions, ctx, entry, backup_root, dry, gate, args):
    done = []
    for action in actions:
        kind = action.get("kind")
        if kind == "env_file":
            res = act_env_file(action, ctx, entry, backup_root, dry)
        elif kind == "touch_file":
            res = act_touch_file(action, ctx, entry, backup_root, dry)
        elif kind == "file_copy":
            res = act_file_copy(action, ctx, entry, backup_root, dry)
        elif kind == "file_delete":
            res = act_file_delete(action, ctx, entry, backup_root, dry)
        elif kind == "reg":
            res = act_reg(action, ctx, entry, backup_root, dry)
        elif kind == "script":
            res = act_script(action, ctx, entry, backup_root, dry)
        elif kind == "rewrite_paths":
            res = act_rewrite_paths(action, ctx, entry, backup_root, dry, gate)
        elif kind == "launcher_hint":
            res = act_launcher_hint(action, ctx, entry, backup_root, dry)
        elif kind == "manual":
            res = act_manual(action, ctx, entry, backup_root, dry)
        elif kind == "shim":
            res = act_shim(action, ctx, entry, backup_root, dry, args)
        elif kind == "restore_backups":
            res = act_restore_backups(action, ctx, entry, backup_root, dry)
        else:
            die(2, f"未知的动作类型: {kind}")
        done.append(res)
        entry.setdefault("actions_done", [])
        entry["actions_done"].append(res)
        if not dry and kind == "script" and res.get("exit", 0) != 0:
            print(f"  ❌ 脚本失败（exit={res.get('exit')}）: {res.get('cmd')}")
            for ln in res.get("tail", []):
                print(f"      {ln}")
            return done, 1
    return done, 0


def cmd_apply(args):
    patch, ctx, resolved, problems, gate, conflicts = prepare(args)
    ledger = ledger_load(args.prefix)
    if patch.get("status", "active") == "retired" and not args.allow_retired:
        die(3, f"{patch['id']} 已退役：确认仍需要请加 --allow-retired")
    verdict, runtime, reason = check_applies_to(patch, ctx)
    if verdict == "outside" and not args.allow_outdated:
        die(3, f"{reason}；确认仍适用请加 --allow-outdated")
    if problems:
        for p in problems:
            print(f"  ❌ {p}")
        return 3
    hard = [c for c in conflicts if not c.get("soft")]
    if hard:
        for c in hard:
            print(f"  ⛔ 冲突: {c.get('reason')}")
        return 3
    if patch.get("experimental") and not args.allow_shim:
        die(3, f"{patch['id']} 是实验性补丁：需要 --allow-shim")

    fp = fingerprint(patch, resolved)
    existing = find_entry(ledger, patch["id"])
    if existing and existing.get("fingerprint") == fp and not args.reapply:
        print(f"  · {patch['id']} 已应用（指纹 {fp}），跳过。需要重做请加 --reapply")
        return 0

    backup_root = os.path.join(args.prefix, ".wine-patches", "backups", datetime.datetime.now().strftime("%Y%m%d-%H%M%S"))
    entry = {
        "id": patch["id"],
        "tier": patch.get("tier"),
        "title": patch.get("title", ""),
        "fingerprint": fp,
        "applied_at": now(),
        "backups": [],
        "actions_done": [],
        "hints": {},
    }
    if not args.dry_run:
        ledger["entries"].append(entry)
        ledger_save(args.prefix, ledger)

    print(f"  → 执行 {patch['id']}（{'dry-run' if args.dry_run else '实写'}）")
    _, rc = run_actions(resolved["actions"], ctx, entry, backup_root, args.dry_run, gate, args)
    if not args.dry_run:
        ledger_save(args.prefix, ledger)
    if rc != 0:
        print("  ❌ 动作失败：账本已记录已完成的动作，可用 patch.sh undo 回滚")
        return 1

    if args.dry_run:
        print("  · dry-run：没有写任何文件")
        return 0

    results = run_verify(resolved["verify"], ctx, entry, args)
    entry["verify"] = results
    entry["verified_at"] = now()
    ledger_save(args.prefix, ledger)
    bad = [r for r in results if r["status"] == "fail"]
    und = [r for r in results if r["status"] == "undetermined"]
    for r in results:
        print(f"    验证 {r['kind']}: {r['status']}")
    if bad:
        print("  ❌ 验证未通过：建议 patch.sh undo 后换方案")
        return 1
    if und:
        print("  ❔ 有验证项无法判定（不是失败，也不是通过）")
        return 3
    print(f"  ✅ {patch['id']} 已应用并验证")
    return 0


def cmd_undo(args):
    patch, ctx, resolved, problems, gate, conflicts = prepare(args)
    ledger = ledger_load(args.prefix)
    entry = find_entry(ledger, patch["id"])
    if not entry:
        print(f"  · 账本里没有 {patch['id']} 的有效记录，无需 undo")
        return 0
    if problems:
        for p in problems:
            print(f"  ⚠️  {p}")
    backup_root = os.path.join(args.prefix, ".wine-patches", "backups", "undo")
    print(f"  → 回滚 {patch['id']}")
    run_actions(resolved["undo"], ctx, entry, backup_root, False, gate, args)
    entry["undone_at"] = now()
    ledger_save(args.prefix, ledger)
    print(f"  ✅ {patch['id']} 已回滚（账本保留历史）")
    return 0


def cmd_verify(args):
    patch, ctx, resolved, problems, gate, conflicts = prepare(args)
    ledger = ledger_load(args.prefix)
    entry = find_entry(ledger, patch["id"])
    results = run_verify(resolved["verify"], ctx, entry, args)
    for r in results:
        print(f"    {r['kind']}: {r['status']}" + (f"（{r.get('detail')}）" if r.get("detail") else ""))
    if any(r["status"] == "fail" for r in results):
        return 1
    if any(r["status"] == "undetermined" for r in results):
        return 3
    return 0


def main():
    ap = argparse.ArgumentParser(description="补丁引擎")
    ap.add_argument("cmd", choices=["list", "suggest", "plan", "apply", "undo", "verify"])
    ap.add_argument("--patches", required=True)
    ap.add_argument("--signatures", default="")
    ap.add_argument("--id", default="")
    ap.add_argument("--prefix", default="")
    ap.add_argument("--run-dir", default="")
    ap.add_argument("--repo", default="")
    ap.add_argument("--gate", default="")
    ap.add_argument("--log", default="")
    ap.add_argument("--symptom", action="append", default=[])
    ap.add_argument("--vdesk", default="")
    ap.add_argument("--shim-dll", default="")
    ap.add_argument("--shim-exports", default="")
    ap.add_argument("--allow-shim", action="store_true")
    ap.add_argument("--allow-outdated", action="store_true")
    ap.add_argument("--allow-retired", action="store_true")
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--custom-wine", action="store_true")
    ap.add_argument("--reapply", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    if args.cmd in ("plan", "apply", "undo", "verify") and not args.id:
        die(2, f"{args.cmd} 需要 --id <补丁id>")

    handlers = {
        "list": cmd_list,
        "suggest": cmd_suggest,
        "plan": cmd_plan,
        "apply": cmd_apply,
        "undo": cmd_undo,
        "verify": cmd_verify,
    }
    return handlers[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
