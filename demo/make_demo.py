#!/usr/bin/env python3
"""用假資料產生示範面板 demo/demo.html（README 截圖用，不含任何真實用量）。

用法：python3 demo/make_demo.py
"""
import datetime, json, os, random

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
random.seed(7)
now = datetime.datetime.now(datetime.timezone.utc)

SESSIONS = [
    ("claude", "claude-opus-5-5", "Refactor the API client", "~/code/api"),
    ("claude", "claude-opus-5-5", "Landing page redesign", "~/code/site"),
    ("claude", "claude-sonnet-5-5", "Fix flaky tests", "~/code/api"),
    ("claude", "claude-haiku-5-5", "Rename photos script", "~/scripts"),
    ("antigravity", "Gemini 4 Neon (Medium)", "Build a habit tracker app", "Antigravity"),
    ("antigravity", "Gemini 4 Neon (Medium)", "Notes vault cleanup", "Antigravity"),
    ("antigravity", "Gemini 4 Hydrogen (High)", "Plan a newsletter workflow", "Antigravity"),
]
weights = [9, 5, 3, 1, 5, 3, 2]

events = []
for day in range(29, -1, -1):
    base = now - datetime.timedelta(days=day)
    busy = random.random() < 0.8
    for _ in range(random.randint(8, 40) if busy else random.randint(0, 4)):
        i = random.choices(range(len(SESSIONS)), weights)[0]
        src, model, title, project = SESSIONS[i]
        ts = base.replace(hour=random.randint(8, 22), minute=random.randint(0, 59))
        ctx = random.randint(20_000, 160_000)
        out = random.randint(200, 4000)
        events.append({
            "src": src, "model": model, "ts": ts.isoformat(), "project": project,
            "session": "demo-%d" % i, "title": title,
            "input": random.randint(1, 5000) if src == "claude" else random.randint(1000, 20000),
            "cache_write": random.randint(0, 8000) if src == "claude" else 0,
            "cache_read": ctx, "output": out, "thinking": out // 3,
        })
events.sort(key=lambda e: e["ts"])


def iso(dt):
    return dt.isoformat()


payload = {
    "generated": now.astimezone().isoformat(timespec="minutes"),
    "events": events,
    "limits": {
        "readAt": iso(now), "plan": "Pro",
        "windows": [
            {"label": "5-hour limit", "percentUsed": 34, "resetsAt": iso(now + datetime.timedelta(hours=3, minutes=12))},
            {"label": "Weekly · all models", "percentUsed": 58, "resetsAt": iso(now + datetime.timedelta(days=2, hours=5))},
        ],
    },
    "agLimits": {
        "readAt": iso(now),
        "groups": [
            {"name": "Gemini Models", "buckets": [
                {"window": "weekly", "percentUsed": 22, "resetsAt": iso(now + datetime.timedelta(days=5, hours=2))},
                {"window": "5h", "percentUsed": 47, "resetsAt": iso(now + datetime.timedelta(hours=1, minutes=40))},
            ]},
            {"name": "Claude and GPT models", "buckets": [
                {"window": "weekly", "percentUsed": 0, "resetsAt": None},
                {"window": "5h", "percentUsed": 0, "resetsAt": None},
            ]},
        ],
    },
}

with open(os.path.join(ROOT, "dashboard_template.html"), encoding="utf-8") as fh:
    html = fh.read()
html = html.replace("/*__DATA__*/null", json.dumps(payload, ensure_ascii=False).replace("</", "<\\/"))
out = os.path.join(HERE, "demo.html")
with open(out, "w", encoding="utf-8") as fh:
    fh.write(html)
print(out)
