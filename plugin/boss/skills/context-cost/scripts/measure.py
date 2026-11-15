#!/usr/bin/env python3
"""Measure Claude Code's fixed context cost (tokens + skill listing) and diff snapshots.

Python 3 stdlib only: zero-install, runs anywhere the claude CLI does.
  measure.py snap <label> [--runs 3] [--cwd DIR] [--model haiku]
  measure.py diff <before> <after>
  measure.py --selftest
"""
import argparse, glob, json, os, statistics, subprocess, sys

# The boss plugin this script ships in (plugin/boss/skills/<skill>/scripts/): loaded so its skills count too.
_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
PLUGIN = ["--plugin-dir", _ROOT] if os.path.exists(os.path.join(_ROOT, ".claude-plugin", "plugin.json")) else []

HERE = os.path.dirname(os.path.abspath(__file__))
SNAPS = os.environ.get("CONTEXT_COST_DIR") or os.path.expanduser("~/.cache/context-cost")  # not next to scripts/: in the app bundle that folder is read-only
DISALLOW = ["SendMessage", "AskUserQuestion", "Artifact"]


def parse_listing(text):
    """'- name: desc' lines -> (with_desc, bare). A line with no ': ' is a bare name."""
    with_desc, bare = [], []
    for line in text.splitlines():
        if not line.startswith("- "):
            continue  # ponytail: continuation lines of multi-line descriptions are ignored
        body = line[2:]
        if ": " in body:
            with_desc.append(body.split(": ", 1)[0].strip())
        else:
            bare.append(body.strip())
    return with_desc, bare


def parse_transcript(lines):
    """Extract listing/deferred/mcp metrics from transcript JSONL lines."""
    listing, deferred, mcp_names, mcp_blocks = "", [], [], []
    for line in lines:
        try:
            a = json.loads(line).get("attachment") or {}
        except (json.JSONDecodeError, AttributeError):
            continue
        t = a.get("type")
        if t == "skill_listing":
            listing += a.get("content", "")  # ponytail: concatenates if several listings appear
        elif t == "deferred_tools_delta":
            deferred += a.get("addedNames") or []
        elif t == "mcp_instructions_delta":
            mcp_names += a.get("addedNames") or []
            mcp_blocks += a.get("addedBlocks") or []
    with_desc, bare = parse_listing(listing)
    return {
        "listing_chars": len(listing),
        "skills_with_desc": sorted(with_desc),
        "skills_bare": sorted(bare),
        "deferred_names": sorted(deferred),
        "deferred_chars": sum(len(n) for n in deferred),
        "mcp_names": sorted(mcp_names),
        "mcp_chars": sum(len(b) for b in mcp_blocks),
    }


def one_run(cwd, model):
    """One fresh session; None (with a warning) if the run failed, so other runs still count."""
    try:
        out = subprocess.run(
            ["claude", "-p", "say ok", "--model", model, "--output-format", "json",
             *PLUGIN, "--disallowedTools", *DISALLOW],
            cwd=cwd, capture_output=True, text=True, timeout=300)
        d = json.loads(out.stdout)
        u = d["usage"]
        if d.get("is_error"):
            raise ValueError(d.get("result") or "is_error")
    except (subprocess.TimeoutExpired, json.JSONDecodeError, KeyError, TypeError, ValueError) as e:
        print(f"run failed, skipped: {type(e).__name__}: {str(e)[:200]}", file=sys.stderr)
        return None
    tokens = u["input_tokens"] + u["cache_creation_input_tokens"] + u["cache_read_input_tokens"]
    home = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
    paths = glob.glob(os.path.join(home, "projects", "*", f"{d['session_id']}.jsonl"))
    if not paths:
        sys.exit(f"transcript not found for {d['session_id']}")
    with open(paths[0]) as f:
        r = parse_transcript(f)
    if not r["listing_chars"]:
        sys.exit(f"no skill_listing in transcript {paths[0]}: refusing to save a 0-skill snapshot")
    r.update(session_id=d["session_id"], tokens=tokens)
    return r


def stat(runs, key):
    v = [r[key] for r in runs]
    return f"mean {statistics.mean(v):,.0f}  min {min(v):,}  max {max(v):,}"


def snap(a):
    runs = []
    for i in range(max(1, a.runs)):
        r = one_run(a.cwd, a.model)
        if r is None:
            continue
        runs.append(r)
        print(f"run {i+1}: tokens {r['tokens']:,}  listing {r['listing_chars']:,} chars  "
              f"skills {len(r['skills_with_desc']) + len(r['skills_bare'])} ({len(r['skills_bare'])} bare)")
    if not runs:
        sys.exit("all runs failed; nothing saved")
    os.makedirs(SNAPS, exist_ok=True)
    path = os.path.join(SNAPS, f"{a.label}.json")
    with open(path, "w") as f:
        json.dump({"label": a.label, "cwd": a.cwd, "model": a.model, "runs": runs}, f, indent=1)
    for k in ("tokens", "listing_chars", "deferred_chars", "mcp_chars"):
        print(f"{k:15} {stat(runs, k)}")
    print(f"saved {path}")


def load(label):
    p = label if label.endswith(".json") else os.path.join(SNAPS, f"{label}.json")
    with open(p) as f:
        return json.load(f)


def compare(b, a):
    """Diff two snapshots (uses means for numbers, the last run for name sets)."""
    def mean(s, k):
        return statistics.mean(r[k] for r in s["runs"])
    rb, ra = b["runs"][-1], a["runs"][-1]  # ponytail: name sets from last run; listing is deterministic
    names = lambda r: set(r["skills_with_desc"]) | set(r["skills_bare"])
    return {
        "tokens": mean(a, "tokens") - mean(b, "tokens"),
        "listing_chars": mean(a, "listing_chars") - mean(b, "listing_chars"),
        "deferred_chars": mean(a, "deferred_chars") - mean(b, "deferred_chars"),
        "mcp_chars": mean(a, "mcp_chars") - mean(b, "mcp_chars"),
        "skills_added": sorted(names(ra) - names(rb)),
        "skills_removed": sorted(names(rb) - names(ra)),
        "lost_desc": sorted(set(rb["skills_with_desc"]) & set(ra["skills_bare"])),
        "gained_desc": sorted(set(rb["skills_bare"]) & set(ra["skills_with_desc"])),
        "deferred_added": sorted(set(ra["deferred_names"]) - set(rb["deferred_names"])),
        "deferred_removed": sorted(set(rb["deferred_names"]) - set(ra["deferred_names"])),
        "mcp_added": sorted(set(ra["mcp_names"]) - set(rb["mcp_names"])),
        "mcp_removed": sorted(set(rb["mcp_names"]) - set(ra["mcp_names"])),
    }


def diff(a):
    b, af = load(a.before), load(a.after)
    if b.get("cwd") != af.get("cwd"):
        print(f"WARNING: different cwd ({b.get('cwd')} vs {af.get('cwd')})")
    d = compare(b, af)
    for k, v in d.items():
        if isinstance(v, list):
            print(f"{k:17} {len(v):3}  {', '.join(v)}")
        else:
            print(f"{k:17} {v:+,.0f}")
    if d["lost_desc"]:
        print("RISK: skills lost their description (budget cut) -> they will rarely trigger")


def selftest():
    w, b = parse_listing("- a: does x\n- b\n- c: y: z\nnot a skill\n")
    assert w == ["a", "c"] and b == ["b"], (w, b)
    lines = [json.dumps({"attachment": {"type": "skill_listing", "content": "- a: x\n- b"}}),
             json.dumps({"attachment": {"type": "deferred_tools_delta", "addedNames": ["Foo", "Ba"]}}),
             json.dumps({"attachment": {"type": "mcp_instructions_delta", "addedNames": ["m"], "addedBlocks": ["abc"]}}),
             "not json", json.dumps({"type": "user"})]
    r = parse_transcript(lines)
    assert r["listing_chars"] == 10 and r["skills_bare"] == ["b"] and r["deferred_chars"] == 5 and r["mcp_chars"] == 3, r
    s1 = {"runs": [dict(r, tokens=100)]}
    s2 = {"runs": [dict(r, tokens=150, skills_with_desc=["a", "b"], skills_bare=[])]}
    d = compare(s1, s2)
    assert d["tokens"] == 50 and d["gained_desc"] == ["b"] and not d["lost_desc"], d
    assert compare(s1, s1)["tokens"] == 0
    print("selftest ok")


def main():
    if "--selftest" in sys.argv:
        return selftest()
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("snap")
    s.add_argument("label")
    s.add_argument("--runs", type=int, default=3)
    s.add_argument("--cwd", default=os.getcwd())
    s.add_argument("--model", default="haiku")
    d = sub.add_parser("diff")
    d.add_argument("before")
    d.add_argument("after")
    a = p.parse_args()
    snap(a) if a.cmd == "snap" else diff(a)


if __name__ == "__main__":
    main()
