---
name: trigger-test
description: Measures how reliably a skill's description makes it fire, using real headless claude runs per prompt, and reports hit rate, recall, false positives and a confusion table. Use after writing or changing a skill description, after adding a skill (to re-check its neighbours), or when asked "does my skill trigger", "test the triggering", "why didn't the skill fire", "trigger rate".
---

# trigger-test

Runs each prompt N times with `claude -p --model haiku --output-format stream-json` from a real
cwd, and records the first `Skill` tool call (a `Read` of `.../skills/<name>/SKILL.md` also counts).
Direct runs on purpose: skill-creator's run_loop installs the description as a temp command beside
the real competing skill, which distorts the rates.

## Cases file (JSON)
- One skill: `{"skill": "plan", "should": ["..."], "should_not": ["..."]}`
- Several skills (confusion matrix): `{"cases": [{"prompt": "...", "expect": "plan"}, {"prompt": "...", "expect": null}]}`

Should-not prompts: the sibling skills' prompts (closest competitors) plus near-misses that share
words but not intent (e.g. "fix the typo" for a plan skill), plus one or two unrelated prompts.

## Run
`python3 "${CLAUDE_SKILL_DIR}/scripts/trigger.py" cases.json --runs 3 [--workers 4] [--cwd DIR] [--timeout 180]`
Prints per-prompt hits, per-skill recall + false positives, the confusion table, and writes
`cases.results.json` (override with `--out`).

## Notes
- The sandbox flags (no MCP servers, no Bash/Write/Edit/NotebookEdit/WebFetch/WebSearch/SendMessage/
  AskUserQuestion/Artifact) are hard-coded and mandatory: prompts are executed for real.
- Runs that error (auth, rate limit, crash, timeout) are excluded and reported, never counted as "nothing fired". Keep `--max-turns 2`.
- First skill wins: a meta skill firing first (e.g. using-superpowers) masks the real one; check `fired`.
- Plugin skills are compared by bare name (`superpowers:plan` == `plan`).
- Cost: prompts x runs haiku sessions (~44k cached input each); a run stops once a skill fires.
- Self-check: `trigger.py --selftest`.
