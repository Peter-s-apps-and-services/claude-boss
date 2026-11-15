#!/usr/bin/env python3
"""Measure which skill (if any) fires for each prompt, via real headless claude runs.

Python 3 stdlib only: zero-install, runs anywhere the claude CLI does.
  trigger.py cases.json [--runs 3] [--workers 4] [--cwd DIR] [--timeout 180] [--out results.json]
  trigger.py --selftest

cases.json is either
  {"cases": [{"prompt": "...", "expect": "plan"}, {"prompt": "...", "expect": null}]}
or the one-skill shorthand
  {"skill": "plan", "should": ["..."], "should_not": ["..."]}
"""
import argparse, json, os, re, subprocess, sys, threading
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor

# The boss plugin this script ships in (plugin/boss/skills/<skill>/scripts/): loaded so its skills count too.
_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
PLUGIN = ["--plugin-dir", _ROOT] if os.path.exists(os.path.join(_ROOT, ".claude-plugin", "plugin.json")) else []

# No MCP servers at all (--strict-mcp-config with none given), no Bash/web/writes: prompts really run.
SANDBOX = ["--strict-mcp-config", "--disallowedTools", "SendMessage", "AskUserQuestion", "Artifact", "Write",
           "Edit", "NotebookEdit", "Bash", "Monitor", "Agent", "WebFetch", "WebSearch"]
SKILL_MD = re.compile(r"/skills/([^/]+)/SKILL\.md$")


def load_cases(d):
    if "cases" in d:
        return d["cases"]
    return ([{"prompt": p, "expect": d["skill"]} for p in d.get("should", [])] +
            [{"prompt": p, "expect": None} for p in d.get("should_not", [])])


def fired(event):
    """Skill name if this stream-json event is a Skill call or a Read of a SKILL.md, else None."""
    if event.get("type") != "assistant":
        return None
    for c in event.get("message", {}).get("content", []):
        if c.get("type") != "tool_use":
            continue
        inp = c.get("input") or {}
        if c.get("name") == "Skill":
            return inp.get("skill") or inp.get("command") or "?"
        if c.get("name") == "Read":
            m = SKILL_MD.search(inp.get("file_path", ""))
            if m:
                return m.group(1)
    return None


def norm(name):
    return name.split(":")[-1] if name else None  # ponytail: "plugin:skill" compared by bare skill name


def one_run(prompt, a):
    cmd = ["claude", "-p", prompt, "--model", a.model, "--output-format", "stream-json", "--verbose",
           "--max-turns", "2", *SANDBOX, *PLUGIN]
    p = subprocess.Popen(cmd, cwd=a.cwd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    timer = threading.Timer(a.timeout, p.kill)
    timer.start()
    hit, error, done = None, None, False
    try:
        for line in p.stdout:
            try:
                ev = json.loads(line)
            except json.JSONDecodeError:
                continue
            if not isinstance(ev, dict):
                continue
            if ev.get("type") == "result":
                done = True
                if ev.get("is_error") and ev.get("subtype") != "error_max_turns":
                    error = ev.get("subtype") or "is_error"
            hit = fired(ev)
            if hit:
                break  # first skill wins; no need to pay for the rest of the run
    finally:
        timed_out = not timer.is_alive() and hit is None
        timer.cancel()
        p.kill()
        p.wait()
    if hit is None and not done and not error:
        error = "timeout" if timed_out else "no result (crash/auth?)"
    return {"prompt": prompt, "fired": hit, "timeout": timed_out, "error": None if hit else error}


def summarize(cases, results):
    by_prompt = defaultdict(list)
    errors = [r for r in results if r.get("error")]
    if errors:  # errored runs are excluded, not counted as "nothing fired"
        print(f"WARNING: {len(errors)} run(s) errored and were excluded: {Counter(r['error'] for r in errors)}")
    for r in results:
        if not r.get("error"):
            by_prompt[r["prompt"]].append(r)
    rows, confusion = [], Counter()
    recall, fp = defaultdict(lambda: [0, 0]), Counter()
    for c in cases:
        rs, exp = by_prompt[c["prompt"]], norm(c.get("expect"))
        got = [norm(r["fired"]) for r in rs]
        hits = sum(g == exp for g in got)
        rows.append({"prompt": c["prompt"], "expect": exp, "hits": hits, "runs": len(rs), "fired": got})
        for g in got:
            confusion[(exp, g)] += 1
            if g and g != exp:
                fp[g] += 1
        if exp:
            recall[exp][0] += hits
            recall[exp][1] += len(rs)
    return rows, dict(recall), dict(fp), confusion


def report(rows, recall, fp, confusion):
    for r in rows:
        print(f"{r['hits']}/{r['runs']}  expect={r['expect'] or '-':16} fired={r['fired']}  {r['prompt'][:70]}")
    print()
    for s in sorted(set(recall) | set(fp)):
        h, n = recall.get(s, (0, 0))
        print(f"{s:20} recall {h}/{n}  false positives {fp.get(s, 0)}")
    print("\nconfusion (expected -> fired: count)")
    for (e, g), n in sorted(confusion.items(), key=lambda x: (str(x[0][0]), str(x[0][1]))):
        print(f"  {e or '-':20} -> {g or '-':20} {n}")


def selftest():
    ev = {"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Skill", "input": {"skill": "plan"}}]}}
    assert fired(ev) == "plan"
    rd = {"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Read",
          "input": {"file_path": "/home/x/.claude/skills/log/SKILL.md"}}]}}
    assert fired(rd) == "log" and fired({"type": "user"}) is None
    cases = load_cases({"skill": "plan", "should": ["a"], "should_not": ["b"]})
    assert cases == [{"prompt": "a", "expect": "plan"}, {"prompt": "b", "expect": None}]
    res = [{"prompt": "a", "fired": "plan"}, {"prompt": "a", "fired": None},
           {"prompt": "b", "fired": "superpowers:plan"}, {"prompt": "b", "fired": None}]
    rows, recall, fp, conf = summarize(cases, res)
    assert recall == {"plan": [1, 2]} and fp == {"plan": 1} and conf[(None, None)] == 1, (recall, fp, conf)
    print("selftest ok")


def main():
    if "--selftest" in sys.argv:
        return selftest()
    p = argparse.ArgumentParser()
    p.add_argument("cases")
    p.add_argument("--runs", type=int, default=3)
    p.add_argument("--workers", type=int, default=4)
    p.add_argument("--cwd", default=os.getcwd())
    p.add_argument("--model", default="haiku")
    p.add_argument("--timeout", type=int, default=180)
    p.add_argument("--out")
    a = p.parse_args()
    with open(a.cases) as f:
        cases = load_cases(json.load(f))
    jobs = [c["prompt"] for c in cases for _ in range(a.runs)]
    with ThreadPoolExecutor(a.workers) as ex:
        results = list(ex.map(lambda pr: one_run(pr, a), jobs))
    rows, recall, fp, conf = summarize(cases, results)
    report(rows, recall, fp, conf)
    if n := sum(r["timeout"] for r in results):
        print(f"\n{n} run(s) timed out")
    out = a.out or os.path.splitext(a.cases)[0] + ".results.json"
    with open(out, "w") as f:
        json.dump({"rows": rows, "recall": recall, "false_positives": fp, "raw": results}, f, indent=1)
    print(f"saved {out}")


if __name__ == "__main__":
    main()
