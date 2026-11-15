---
tags: [skill-creator]
max_turns: 30
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash, Agent]
---

You are Claude Boss team zz-eval-rp2. Task brief from mgr: The user asked whether we can ship planner-web 0.15.0 today. Make them a page with the answer from these test results (last 5 CI runs on main):

| Run | Date | Unit (pass/total) | E2E (pass/total) | Failing test | Duration |
|---|---|---|---|---|---|
| 412 | 2026-11-09 | 214/214 | 38/38 | - | 6m10s |
| 415 | 2026-11-10 | 214/214 | 37/38 | refinement-drag-reorder | 6m42s |
| 418 | 2026-11-11 | 216/216 | 38/38 | - | 6m05s |
| 421 | 2026-11-12 | 216/216 | 36/38 | refinement-drag-reorder, sprint-capacity | 7m31s |
| 423 | 2026-11-13 | 218/218 | 37/38 | refinement-drag-reorder | 6m58s |

Release policy: ship only if the last 3 runs are green or every failure is a known flaky test with a ticket. refinement-drag-reorder has no ticket; sprint-capacity is ticketed as flaky (PROJ-3410).


Rules for this run: your session log is rp2.log.md (create it and keep it updated). You cannot message mgr (there is no SendMessage tool), so write everything you would send to mgr into that log under a heading "## To mgr". Nobody will answer questions; work autonomously to the end. Do not write anything into the user's notes or workspace (reading is fine) and do not run /log. Never run `open` on a file or URL; headless Chrome screenshots are fine.
