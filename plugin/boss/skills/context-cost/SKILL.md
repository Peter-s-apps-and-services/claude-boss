---
name: context-cost
description: Measures what Claude Code loads into every session (input tokens, skill listing size, skills whose description was cut by the listing budget, deferred tool names, MCP instructions) and diffs before/after snapshots. Use before and after any change to settings, skills, plugins, MCP servers, hooks or CLAUDE.md, or when asked "how much context does this cost", "did my skills get truncated", "measure the baseline", "context budget".
---

# context-cost

Fresh headless `claude -p "say ok"` runs; reads usage from the JSON result and the
`skill_listing` / `deferred_tools_delta` / `mcp_instructions_delta` attachments from the transcript.

## Steps
1. Snapshot before the change (same cwd every time, it decides which project skills/CLAUDE.md load):
   `python3 "${CLAUDE_SKILL_DIR}/scripts/measure.py" snap before --runs 3 --cwd "$PWD"`
2. Make the change (skill, plugin, MCP, hook, settings).
3. Snapshot after: `... measure.py snap after --runs 3 --cwd "$PWD"`
4. Diff: `... measure.py diff before after`
5. Report: token delta, listing char delta, skills added/removed, and above all
   `lost_desc` (skills now listed as a bare name, so they almost never trigger).

## Notes
- Snapshots go to `~/.cache/context-cost/`; override with env `CONTEXT_COST_DIR`.
- Listing chars are the exact metric. MCP servers connect async, so deferred tool / MCP
  counts can vary between runs; trust them only when min == max.
- A line with no `: description` in the listing is a bare name: cut by the budget, or no description.
- Each run costs one small haiku call (~44k cached input tokens).
- Self-check: `measure.py --selftest`.
