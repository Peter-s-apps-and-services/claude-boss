# Starter: Add recommended team rules

Purpose: offer a few working rules that make teams plan, use skills and clean up the same way every time.

## What the user gets
Rules.md gains the rules they pick from the list below. mgr passes Rules.md to every team, so each one plans with a skill map, says which language it picked, reviews its skills at the end and keeps REVIEW tidy.

## Steps
1. mgr: read `<workspace>/Rules.md` and skip every rule below it already covers. If the file doesn't exist yet, you will create it in step 4 with a `# Rules` heading.
2. mgr: show the remaining rules as a numbered list, one line each, and ask which to add: all, some (by number), or none. Offer to reword any of them.
3. mgr: for any rule about skills, check which skills are installed (`boss starter` shows the bundled ones). `boss:plan` and the other `boss:*` skills are always on in Boss sessions (the bundled plugin); nothing to install.
4. mgr: after a yes, append the chosen lines to the end of Rules.md. Never remove or rewrite existing lines. If one conflicts with an existing rule, ask which one wins and change only what the user says.

## The rules
- Skill map in every brief: each team brief names the skill to use for each step, in order: plan (the `boss:plan` skill) -> build (the repo's build skill if one exists) -> QA/review (a code-review or checklist skill) -> deliverable skill -> `log`. If no skill fits a step, the brief says so. Teams follow the map and report which skills they used.
- Skill review at the end of every task: before DONE, each team checks the full skill list (disabled ones too) and tells mgr which skill would have made the work easier, which one should be re-enabled, or which repeated manual step deserves a new skill. mgr turns the useful ones into Tasks.md items.
- Disable, don't delete: unused skills, plugins and MCP servers are disabled, never deleted, unless the user says delete.
- Language choice is intentional: before writing new code or a script, a team states in its plan which language and why, in one line (match the repo; zero-install for helpers; speed or concurrency; type safety for apps). mgr rejects plans without it.
- Review lines: when a task goes [x], mgr ticks every review line the user no longer needs to open (handled, decided, informational) in the same step, and leaves unticked only what the user must still look at. Never list scripts, sources or setup docs.
- Smallest change that works: teams that write code make the smallest change that solves the task (no refactors, renames or extra features unless asked). Bigger ideas go to mgr as a proposal.

## Verify
Re-read Rules.md. The chosen lines are there once each, and every line that was there before is unchanged.

## Done when
The user picked their rules and they are appended (or they picked none). Mark the task `[x]`.

## If they skip or want it changed
Skip: mark `[-]`. They can ask mgr to add, change or remove any rule later, or edit Rules.md by hand.

## Edition note
Same in both editions. Rules.md lives in the edition's own workspace.
