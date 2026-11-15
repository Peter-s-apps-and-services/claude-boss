#!/usr/bin/env python3
"""Claude Boss FINISH DAY self-review: counts one day's Claude Code sessions into a short summary.

Python 3 stdlib only (zero-install; the manager runs it with `python3 -I`). It prints a compact
markdown digest (counts + short samples, never full transcripts) that the manager reads to write
'## Daily review YYYY-MM-DD' and the 'from daily review' Tasks.md items.

Usage: daily-review.py [--date YYYY-MM-DD] [--logs <Claude Boss Logs dir>] [--projects <dir>]
--projects defaults to $CLAUDE_CONFIG_DIR/projects, else ~/.claude/projects (this account only).
"""
import argparse, collections, datetime, json, os, re, sys
from pathlib import Path

DENIED = re.compile(r"Permission (to use \S+|for this (action|command)) (has been|was) denied[^.\]]*(\. Reason: \[[^\]]+\])?"
                    r"|doesn't want to proceed with this tool use|requested permissions to use \S+|^<tool_use_error>Blocked")
LOGIN = re.compile(r"token (has )?expired|invalid_grant|re-?authenticate|please run /login|not logged in"
                   r"|401 unauthorized|auth(entication)? required", re.I)
# The user's own typed words that push back on what a session did.
CORRECTION = re.compile(r"^(no|nope|wrong|stop|don'?t|undo|revert)\b|\b(not what i|i said|i told you|why did you)\b", re.I)
ANSWER = re.compile(r"^\[BOSS\] ANSWER [^:]*:\s*")   # the user's answers arrive as app messages
SKILLNOTE = re.compile(r"skill review|would have helped|new skill|re-?enable|deserves a skill|missing skill", re.I)


def short(s, n=90):
    s = " ".join(str(s).split())
    return s if len(s) <= n else s[:n - 1] + "…"


def norm_cmd(cmd):
    # First line, no `cd X &&` prefix, quoted strings and numbers blurred: "same command" means same shape.
    first = cmd.strip().splitlines()[0] if cmd.strip() else ""
    first = re.sub(r"(/private)?/tmp/\S+", "<tmp>", first)
    first = re.sub(r"^cd \S+ && ", "", first)
    first = re.sub(r"'[^']*'|\"[^\"]*\"", "'…'", first)
    return short(re.sub(r"\b\d+\b", "N", first), 80)


def human_text(content):
    """The words a person typed (not tool results, app/peer messages or injected skill text)."""
    if isinstance(content, list):
        content = " ".join(x.get("text", "") for x in content if isinstance(x, dict) and x.get("type") == "text")
    t = ANSWER.sub("", (content or "").strip())
    if not t or t.startswith(("<", "[BOSS]", "Base directory for this skill", "Another Claude session",
                              "This session is being continued", "Caveat:")):
        return ""
    return t


def result_text(x):
    c = x.get("content")
    if isinstance(c, list):
        c = " ".join(y.get("text", "") for y in c if isinstance(y, dict))
    return c or ""


def on_day(ts, day):
    """A transcript line belongs to `day` (local time). Sessions run for days: count only that day's lines."""
    try:
        return datetime.datetime.fromisoformat(ts.replace("Z", "+00:00")).astimezone().date() == day
    except (AttributeError, ValueError):
        return False


def default_day(now=None):
    # A FINISH DAY after midnight closes the previous day.
    now = now or datetime.datetime.now()
    return (now - datetime.timedelta(hours=5)).date()


def scan(projects, day):
    s = dict(sessions=[], cmds=collections.Counter(), edits=collections.Counter(), denied=collections.Counter(),
             login=collections.Counter(), corrections=[], skills=collections.Counter(), tools=collections.Counter())
    for f in sorted(Path(projects).rglob("*.jsonl")):
        first, turns, cwd, calls = "", 0, "", {}
        try:   # mtime only skips old files fast; a file can vanish mid-scan
            if datetime.date.fromtimestamp(f.stat().st_mtime) < day:
                continue
            lines = f.open(errors="replace")
        except OSError:
            continue
        for line in lines:
            try:
                d = json.loads(line)
            except ValueError:
                continue
            if not isinstance(d, dict) or not on_day(d.get("timestamp"), day):
                continue
            t, msg = d.get("type"), d.get("message") or {}
            cwd = cwd or d.get("cwd", "")
            content = msg.get("content")
            if t == "assistant" and isinstance(content, list):
                for x in content:
                    if not isinstance(x, dict) or x.get("type") != "tool_use":
                        continue
                    name, inp = x.get("name", ""), x.get("input") or {}
                    calls[x.get("id")] = name + (": " + norm_cmd(inp["command"]) if inp.get("command") else "")
                    s["tools"][name] += 1
                    if name == "Bash" and inp.get("command"):
                        s["cmds"][norm_cmd(inp["command"])] += 1
                    elif name in ("Edit", "Write", "MultiEdit") and inp.get("file_path"):
                        s["edits"][inp["file_path"]] += 1
                    elif name == "Skill" and inp.get("skill"):
                        s["skills"][inp["skill"]] += 1
            elif t == "user":
                if isinstance(content, list):
                    for x in content:
                        # Only failed calls: a successful grep or log read that merely quotes these words is no block.
                        if isinstance(x, dict) and x.get("type") == "tool_result" and x.get("is_error"):
                            r = result_text(x)
                            for rx, key in ((DENIED, "denied"), (LOGIN, "login")):
                                m = rx.search(r)
                                if m:
                                    what = m.group(0) if key == "denied" else r[max(0, m.start() - 40):m.end() + 40]
                                    s[key][short(f"{short(what, 110)} ← {calls.get(x.get('tool_use_id'), '?')}", 160)] += 1
                h = human_text(content)
                if h and not d.get("isSidechain"):
                    turns += 1
                    first = first or h
                    if turns > 1 and CORRECTION.search(h[:300]):
                        s["corrections"].append(short(h, 120))
        lines.close()
        if turns:
            s["sessions"].append((re.sub(r"^(/private)?/tmp/.*", "<tmp scratch dirs>", cwd) or f.parent.name, turns, short(first, 70)))
    return s


def scan_logs(logs, day):
    notes = []
    if not logs or not Path(logs).is_dir():
        return notes
    for f in sorted(Path(logs).glob("*.md")):
        try:
            if datetime.date.fromtimestamp(f.stat().st_mtime) < day:
                continue
            text = f.read_text(errors="replace")
        except OSError:
            continue
        found, skip = [], False
        for line in text.splitlines():
            if line.startswith("#"):   # earlier nights' reviews would feed themselves back
                skip = line.lower().startswith("## daily review")
            elif not skip and not line.lstrip().startswith("- [") and SKILLNOTE.search(line):   # plan checkboxes are not notes
                found.append(f"{f.stem}: {short(line.strip('-* '), 140)}")
        notes += found[-6:]   # ponytail: newest 6 per log; logs grow per day, today's entries are at the end
    return notes


def report(s, notes, day, top=12):
    out = [f"# Daily review digest {day}", ""]
    out.append(f"Sessions with typed prompts: {len(s['sessions'])} · tool calls: {sum(s['tools'].values())}")
    by_dir = collections.Counter(d for d, _, _ in s["sessions"])
    out += [f"- {n}× {short(d, 70)}" for d, n in by_dir.most_common(top)]

    def block(title, counter, minimum=1):
        rows = [(k, n) for k, n in counter.most_common(top) if n >= minimum]
        out.extend(["", f"## {title} ({len(rows)})"] + ([f"- {n}× `{k}`" for k, n in rows] or ["- none"]))

    block("Repeated commands (3+)", s["cmds"], 3)
    block("Files edited 3+ times", s["edits"], 3)
    block("Permission blocks", s["denied"])
    block("Expired logins / auth errors", s["login"])
    block("Skills used", s["skills"])
    out += ["", f"## Possible corrections from the user ({len(s['corrections'])})"]
    out += [f"- {c}" for c in s["corrections"][-top:]] or ["- none"]
    out += ["", f"## Skill-review notes in today's logs ({len(notes)})"]
    out += [f"- {n}" for n in notes[:top * 2]] or ["- none"]
    return "\n".join(out)


def selftest():
    import tempfile
    day = datetime.date.today()
    now = datetime.datetime.now(datetime.timezone.utc).isoformat()
    assert default_day(datetime.datetime(2026, 11, 14, 0, 30)) == datetime.date(2026, 11, 13)
    with tempfile.TemporaryDirectory() as tmp:
        p = Path(tmp, "projects", "-x"); p.mkdir(parents=True)
        rows = [{"type": "user", "cwd": "/w", "message": {"content": "fix the build"}}]
        rows += [{"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Bash",
                  "input": {"command": f"cd /w && git status {i}"}}]}} for i in range(3)]
        rows += [{"type": "user", "message": {"content": [{"type": "tool_result",
                  "content": "Permission to use Bash has been denied.", "is_error": True}]}},
                 {"type": "user", "message": {"content": [{"type": "tool_result", "content": "grep: token expired"}]}},
                 {"type": "user", "message": {"content": [{"type": "tool_result", "content": "OAuth token has expired", "is_error": True}]}},
                 {"type": "user", "message": {"content": "no, I said use the worktree"}},
                 {"type": "user", "message": {"content": "[BOSS] FINISH DAY"}}]
        rows.append({"type": "user", "message": {"content": "[BOSS] ANSWER Q7 (\"ship?\", task t1): no, wait for QA"}})
        for r in rows:
            r["timestamp"] = now
        rows.append({"type": "assistant", "timestamp": "2020-01-01T00:00:00Z", "message": {"content": [
            {"type": "tool_use", "name": "Bash", "input": {"command": "git status 9"}}]}})   # another day
        (p / "a.jsonl").write_text("\n".join(json.dumps(r) for r in rows) + "\nnot json\n[1]\n")
        logs = Path(tmp, "Logs"); logs.mkdir()
        (logs / "team.md").write_text("- Skill review: a release skill would have helped\n- other\n"
                                      "## Daily review 2026-01-01\n- a new skill for old stuff\n")
        r = report(scan(Path(tmp, "projects"), day), scan_logs(logs, day), day)
    assert "3× `git status N`" in r, r
    assert "Permission blocks (1)" in r and "Expired logins / auth errors (1)" in r, r
    assert "no, I said use the worktree" in r and "FINISH DAY" not in r, r
    assert "no, wait for QA" in r and "old stuff" not in r, r
    assert "team: Skill review: a release skill would have helped" in r, r
    print("selftest ok")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--date", default=default_day().isoformat())
    ap.add_argument("--logs")
    cfg = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
    ap.add_argument("--projects", default=os.path.join(cfg, "projects"))
    ap.add_argument("--selftest", action="store_true")
    a = ap.parse_args()
    if a.selftest:
        return selftest()
    day = datetime.date.fromisoformat(a.date)
    print(report(scan(a.projects, day), scan_logs(a.logs, day), day))


if __name__ == "__main__":
    sys.exit(main())
