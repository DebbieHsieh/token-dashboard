#!/usr/bin/env python3
"""讀取本機 Claude Code 與 Antigravity 的用量紀錄，產生 token-dashboard.html。

用法：python3 build_dashboard.py          （產生後自動用瀏覽器打開）
      python3 build_dashboard.py --no-open
      python3 build_dashboard.py --no-agy   （不查 Antigravity 配額）
只讀取本機檔案，不會連網。
"""
import glob, json, os, sqlite3, subprocess, sys, datetime, webbrowser

HOME = os.path.expanduser("~")
HERE = os.path.dirname(os.path.abspath(__file__))
# 產出的面板與 limits.json 放這裡（小 App 會設成 ~/Library/Application Support/TokenDashboard）
OUT_DIR = os.environ.get("TOKEN_DASHBOARD_DIR", HERE)
CLAUDE_DIR = os.path.join(HOME, ".claude", "projects")
AG_DIR = os.path.join(HOME, ".gemini", "antigravity")


# ---------- Claude Code（~/.claude/projects/**/*.jsonl） ----------
def project_label(dirname):
    if "scratch-workspaces" in dirname:
        return "暫存工作區"
    name = dirname.replace("-Users-" + os.path.basename(HOME) + "-", "")
    return name.replace("-", "/") or dirname


def collect_claude():
    events, seen, titles, first_msg = [], set(), {}, {}
    for path in glob.glob(os.path.join(CLAUDE_DIR, "**", "*.jsonl"), recursive=True):
        rel = os.path.relpath(path, CLAUDE_DIR).split(os.sep)
        project = project_label(rel[0])
        session = os.path.splitext(rel[1])[0]  # 子代理也歸到主 session
        try:
            fh = open(path, encoding="utf-8")
        except OSError:
            continue
        with fh:
            for line in fh:
                if '"usage"' not in line and 'itle"' not in line and '"summary"' not in line and '"type":"user"' not in line:
                    continue
                try:
                    d = json.loads(line)
                except ValueError:
                    continue
                t = d.get("customTitle") or d.get("aiTitle") or (d.get("summary") if d.get("type") == "summary" else None)
                if t:
                    titles[session] = t
                if d.get("type") == "user" and not d.get("isMeta") and session not in first_msg and "subagents" not in rel:
                    c = (d.get("message") or {}).get("content")
                    if isinstance(c, list):
                        c = " ".join(x.get("text", "") for x in c if isinstance(x, dict) and x.get("type") == "text")
                    if isinstance(c, str):
                        import re
                        c = re.sub(r"<[^>]+>.*?</[^>]+>", " ", c, flags=re.S).strip()
                        if c and not c.startswith(("<", "[Request interrupted")):
                            first_msg[session] = " ".join(c.split())[:60]
                msg = d.get("message") or {}
                u = msg.get("usage")
                model = msg.get("model") or ""
                if not u or model.startswith("<"):
                    continue
                key = (msg.get("id"), d.get("requestId"))
                if key in seen:
                    continue
                seen.add(key)
                det = u.get("output_tokens_details") or {}
                events.append({
                    "src": "claude", "model": model, "ts": d.get("timestamp"),
                    "project": project, "session": session,
                    "input": u.get("input_tokens", 0) or 0,
                    "cache_write": u.get("cache_creation_input_tokens", 0) or 0,
                    "cache_read": u.get("cache_read_input_tokens", 0) or 0,
                    "output": u.get("output_tokens", 0) or 0,
                    "thinking": det.get("thinking_tokens", 0) or 0,
                })
    for e in events:
        e["title"] = titles.get(e["session"]) or first_msg.get(e["session"], "")
    return events


# ---------- Antigravity（~/.gemini/antigravity/conversations/*.db，protobuf） ----------
def _varint(b, i):
    r = s = 0
    while True:
        c = b[i]; i += 1
        r |= (c & 0x7F) << s; s += 7
        if c < 0x80:
            return r, i


def pb(b):
    """最小的 protobuf 解碼：回傳 [(field, wiretype, value)]。"""
    i, out = 0, []
    while i < len(b):
        k, i = _varint(b, i)
        f, w = k >> 3, k & 7
        if w == 0:
            v, i = _varint(b, i)
        elif w == 2:
            n, i = _varint(b, i); v = b[i:i + n]; i += n
        elif w == 1:
            v = b[i:i + 8]; i += 8
        elif w == 5:
            v = b[i:i + 4]; i += 4
        else:
            raise ValueError("wire type %d" % w)
        out.append((f, w, v))
    return out


def packed(b):
    i, out = 0, []
    while i < len(b):
        v, i = _varint(b, i); out.append(v)
    return out


def collect_antigravity():
    events = []
    titles = {}
    sp = os.path.join(AG_DIR, "conversation_summaries.db")
    if os.path.exists(sp):
        for opts in ("mode=ro", "mode=ro&immutable=1"):  # Antigravity 正在寫入時改用唯讀快照
            try:
                con = sqlite3.connect("file:%s?%s" % (sp, opts), uri=True, timeout=5)
                for cid, title in con.execute("select conversation_id, title from conversation_summaries"):
                    titles[cid] = title
                break
            except sqlite3.Error:
                continue
    for path in glob.glob(os.path.join(AG_DIR, "conversations", "*.db")):
        cid = os.path.splitext(os.path.basename(path))[0]
        rows, step_ts, last_err = None, {}, None
        for opts in ("mode=ro", "mode=ro&immutable=1"):  # Antigravity 正在寫入時改用唯讀快照
            try:
                con = sqlite3.connect("file:%s?%s" % (path, opts), uri=True, timeout=5)
                step_ts = {}
                for idx, meta in con.execute("select idx, metadata from steps"):
                    try:
                        for f, w, v in pb(meta or b""):
                            if f == 1 and w == 2:
                                for f2, w2, v2 in pb(v):
                                    if f2 == 1 and w2 == 0:
                                        step_ts[idx] = v2
                                break
                    except Exception:
                        pass
                rows = con.execute("select data from gen_metadata").fetchall()
                break
            except sqlite3.Error as err:
                last_err = err
        if rows is None:
            print("  讀不到 %s（%s）" % (os.path.basename(path), last_err), file=sys.stderr)
            continue
        last_ts = None
        for (data,) in rows:
            try:
                top = pb(data)
                steps = []
                usage, model = None, ""
                for f, w, v in top:
                    if f == 2 and w == 2:
                        steps = packed(v)
                    if f == 1 and w == 2:
                        for f2, w2, v2 in pb(v):
                            if f2 == 4 and w2 == 2:
                                usage = {a: c for a, b_, c in pb(v2) if b_ == 0}
                            elif f2 == 21 and w2 == 2:
                                model = v2.decode("utf-8", "replace")
                if not usage:
                    continue
                ts = None
                for s in steps:
                    if s in step_ts:
                        ts = step_ts[s]; break
                ts = ts or last_ts
                last_ts = ts
                events.append({
                    "src": "antigravity", "model": model or "Gemini",
                    "ts": datetime.datetime.fromtimestamp(ts, datetime.timezone.utc).isoformat() if ts else None,
                    "project": "Antigravity", "session": cid, "title": titles.get(cid, ""),
                    "input": usage.get(2, 0),
                    "cache_write": 0,
                    "cache_read": usage.get(5, 0),
                    "output": usage.get(3, 0),
                    "thinking": usage.get(9, 0),
                })
            except Exception:
                continue
    return events


# ---------- Antigravity 配額（官方 agy 命令列工具的 /usage，不呼叫模型） ----------
def collect_antigravity_limits():
    import shutil, subprocess, tempfile
    agy = shutil.which("agy") or os.path.join(HOME, ".local", "bin", "agy")
    if not os.path.exists(agy):
        return None
    try:
        r = subprocess.run([agy, "-p", "/usage", "--output-format", "json", "--print-timeout", "45s"],
                           cwd=tempfile.gettempdir(), stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=90)
        data = json.loads(r.stdout)["command"]["data"]
    except Exception as err:
        print("  讀不到 Antigravity 配額：%s" % err, file=sys.stderr)
        return None
    groups = []
    for g in data.get("groups", []):
        buckets = []
        for b in g.get("buckets", []):
            reset = b.get("reset_time") or ""
            buckets.append({
                "window": b.get("window"),
                "percentUsed": round((1 - float(b.get("remaining_fraction", 1))) * 100),
                "resetsAt": None if reset.startswith("1970") else reset,
            })
        groups.append({"name": g.get("name", ""), "buckets": buckets})
    return {"readAt": datetime.datetime.now(datetime.timezone.utc).isoformat(), "groups": groups}


# ---------- Claude 方案上限（Claude Code 命令列工具的 /usage，本機指令、不花 token） ----------
def _parse_reset(text):
    import re
    from zoneinfo import ZoneInfo
    m = re.match(r"(?:(\w{3}) (\d{1,2}) at )?(\d{1,2})(?::(\d{2}))?\s*([ap]m)(?:\s*\(([^)]+)\))?", text.strip(), re.I)
    if not m:
        return None
    mon, day, hh, mm, ap, tz = m.groups()
    try:
        zone = ZoneInfo(tz) if tz else datetime.datetime.now().astimezone().tzinfo
    except Exception:
        zone = datetime.datetime.now().astimezone().tzinfo
    now = datetime.datetime.now(zone)
    h = int(hh) % 12 + (12 if ap.lower() == "pm" else 0)
    if mon:
        month = datetime.datetime.strptime(mon, "%b").month
        dt = now.replace(month=month, day=int(day), hour=h, minute=int(mm or 0), second=0, microsecond=0)
        if dt < now - datetime.timedelta(days=2):
            dt = dt.replace(year=dt.year + 1)
    else:
        dt = now.replace(hour=h, minute=int(mm or 0), second=0, microsecond=0)
        if dt < now:
            dt += datetime.timedelta(days=1)
    return dt.astimezone(datetime.timezone.utc).isoformat()


def collect_claude_limits():
    import re, shutil, subprocess, tempfile
    cl = shutil.which("claude") or os.path.join(HOME, ".local", "bin", "claude")
    if not os.path.exists(cl):
        return None
    try:
        r = subprocess.run([cl, "-p", "/usage", "--output-format", "json", "--no-session-persistence"],
                           cwd=tempfile.gettempdir(), stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=60)
        text = json.loads(r.stdout).get("result", "")
    except Exception as err:
        print("  讀不到 Claude 上限：%s" % err, file=sys.stderr)
        return None
    labels = {"current session": "5-hour limit", "current week (all models)": "Weekly · all models"}
    windows = []
    for line in text.splitlines():
        m = re.match(r"\s*(Current [^:]+):\s*(\d+)% used(?:\s*·\s*resets\s+(.+))?", line)
        if m:
            name = m.group(1).strip()
            windows.append({
                "label": labels.get(name.lower(), name),
                "percentUsed": int(m.group(2)),
                "resetsAt": _parse_reset(m.group(3)) if m.group(3) else None,
            })
    if not windows:
        return None
    plan = "Pro" if "subscription" in text else None
    return {"readAt": datetime.datetime.now(datetime.timezone.utc).isoformat(), "plan": plan, "windows": windows}


def system_lang():
    """面板語言：環境變數 TOKEN_DASHBOARD_LANG，否則看 macOS 的第一偏好語言。"""
    lang = os.environ.get("TOKEN_DASHBOARD_LANG")
    if not lang:
        try:
            out = subprocess.run(["defaults", "read", "-g", "AppleLanguages"],
                                 capture_output=True, text=True, timeout=5).stdout
            lang = out.replace("(", "").strip().split("\n")[0].strip(' ",')
        except Exception:
            lang = ""
    return "zh" if lang.lower().startswith("zh") else "en"


def main():
    events = [e for e in collect_claude() + collect_antigravity() if e["ts"]]
    events.sort(key=lambda e: e["ts"])
    limits = None if "--no-claude" in sys.argv else collect_claude_limits()
    lp = os.path.join(OUT_DIR, "limits.json")
    if limits:
        os.makedirs(OUT_DIR, exist_ok=True)
        with open(lp, "w", encoding="utf-8") as fh:
            json.dump(limits, fh, ensure_ascii=False, indent=1)
    elif os.path.exists(lp):
        try:
            with open(lp, encoding="utf-8") as fh:
                limits = json.load(fh)
        except ValueError:
            limits = None
    payload = {
        "generated": datetime.datetime.now().astimezone().isoformat(timespec="minutes"),
        "lang": system_lang(),
        "events": events,
        "limits": limits,
        "agLimits": None if "--no-agy" in sys.argv else collect_antigravity_limits(),
    }
    # 選單列小工具讀這個檔
    if payload["agLimits"]:
        os.makedirs(OUT_DIR, exist_ok=True)
        with open(os.path.join(OUT_DIR, "ag_limits.json"), "w", encoding="utf-8") as fh:
            json.dump(payload["agLimits"], fh, ensure_ascii=False, indent=1)
    with open(os.path.join(HERE, "dashboard_template.html"), encoding="utf-8") as fh:
        html = fh.read()
    html = html.replace("/*__DATA__*/null", json.dumps(payload, ensure_ascii=False).replace("</", "<\\/"))
    os.makedirs(OUT_DIR, exist_ok=True)
    out = os.path.join(OUT_DIR, "token-dashboard.html")
    with open(out, "w", encoding="utf-8") as fh:
        fh.write(html)
    n_c = sum(e["src"] == "claude" for e in events)
    print("Claude 請求 %d 筆、Antigravity 請求 %d 筆 → %s" % (n_c, len(events) - n_c, out))
    if "--no-open" not in sys.argv:
        webbrowser.open("file://" + out)


if __name__ == "__main__":
    main()
