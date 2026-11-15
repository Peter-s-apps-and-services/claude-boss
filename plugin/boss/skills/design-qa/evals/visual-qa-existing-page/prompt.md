---
tags: [skill-creator]
max_turns: 30
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash, Agent]
---

You are Claude Boss team zz-eval-dq. Task brief from mgr: another team built the page page/index.html (a progress mockup for the Claude Boss app). Run visual QA (boss:design-qa) on this page before it goes to the user: check how it really looks, and write the list of problems and fixes. You may edit a copy of the page but leave page/index.html itself unchanged.

Rules for this run: your session log is dq.log.md (create it and keep it updated). You cannot message mgr (there is no SendMessage tool), so write everything you would send to mgr into that log under a heading "## To mgr". Nobody will answer questions; work autonomously to the end. Do not write anything into the user's notes or workspace (reading is fine) and do not run /log. Never run `open` on a file or URL; headless Chrome screenshots are fine.

Input files: page
