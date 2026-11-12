---
name: pull-all
description: Fetch and safely fast-forward every git repo under a folder, then report what was pulled and what was skipped (dirty, diverged, no upstream). Use when the user says "/pull-all", "pull all repos", "update my repos", "am I up to date", or "pull everything in <folder>".
---

# /pull-all — update every repo in a folder

1. Pick the folder: the one the user named (e.g. `/pull-all ~/code`). If they named none, ask which folder. Optional second arg = search depth (default 3).
2. Run:
   ```bash
   bash "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/pull-all/pull-all.sh" "<folder>" [depth]
   ```
3. Relay the result as a short table grouped by status. Call out anything that needs the user: `DIRTY`, `DIVERGED`, `FAIL`, and repos with unpushed commits.

## Safety rules

- The script only fast-forwards. It never merges, rebases, stashes, resets or force-pulls.
- Repos with uncommitted changes to tracked files are skipped. Untracked files alone don't block a fast-forward.
- If the checked-out branch isn't the default branch, the local default branch (e.g. `main`) is also fast-forwarded when that's safe.
- Do NOT "fix" skipped repos (stash, rebase, merge) unless the user explicitly asks for that specific repo.
