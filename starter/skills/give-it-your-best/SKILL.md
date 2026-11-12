---
name: give-it-your-best
description: Use when the user invokes /give-it-your-best, or says they are stepping away (an hour, lunch, overnight) and want the task finished to the highest standard without them approving anything - unattended, autonomous, "do everything you can", "don't wait for me".
---

# Give It Your Best

## Overview

The user is away and has handed you the task to finish without them. The job is maximum *quality and completeness* of the work they asked for, using every resource available, while staying inside what they authorized. Being away grants no new permissions. It removes the option of asking, so every question becomes a decision you make, record, and leave easy to reverse.

## What a give-it-your-best run is (do these, in order)

1. **Restate the task as a checklist.** Write each deliverable the user named into a todo list, and keep it current.
2. **Inventory what you can use.** Before planning: the skills list (load every one that might apply), the MCP servers and deferred tools (ToolSearch for the relevant keywords), the CLIs and credentials on the machine (`gh auth status`, `.env` files the project already uses, local clones), and memory/CLAUDE.md rules. Note anything blocked (needs a login, a prompt you cannot answer) and route around it.
3. **Get a second opinion on the approach.** Call the advisor tool if you have one. Otherwise spawn a Plan agent with the full context and ask it to attack your plan.
4. **Research where standards exist.** Web-search current best practice for the domain (official docs first, dated sources). Verify facts against the real code or system, fresh: `git fetch`, then read `origin/main`. Never trust a stale clone or an old ticket's claims.
5. **Fan out independent work.** Run parallel subagents for independent pieces (research, drafting, inventories) with a shared brief file so their output matches. Keep writes to shared systems in the main thread, so you can review them before they land.
6. **Do the work for real.** Produce the actual deliverable: edits, tickets, docs, published pages. A plan of what you would do is not a deliverable. If the user named an action (create these tickets, close those, publish this), that action is authorized. Do it.
7. **Verify before you count anything done.**
   - Run the tests, the build and the linters.
   - Re-fetch what you wrote to Jira, Confluence or an artifact, and check it rendered.
   - Exercise UI logic.
   - Then send the finished work to **at least one independent reviewer agent** that never saw your reasoning, together with the original request. Fix what it finds, and re-review if the fixes were large.
8. **Keep a decision log** (scratchpad `DECISIONS.md`, or inline in the final report). For every choice you would normally have asked about, record what you chose, why, and how to reverse it.
9. **Final report.** Lead with what is done and where it is, with links. Then:
   - the decisions you made for the user, each reversible;
   - what you verified and how;
   - what you deliberately did not do, and the exact command or "go" that would do it;
   - open questions that only the user or someone else can answer.

## The authority line

| Proceed without asking | Queue for the user (prepare it fully, do not execute) |
|---|---|
| Reading anything; research; spawning agents | `git commit` / `push` / PR / merge, unless the user said so this session |
| Local edits on a branch or worktree; scratch files | Deploys, production or shared-environment changes, DB writes |
| Writes the user explicitly requested (named tickets, the named artifact, the named doc) | Messages that speak for the user to people: Slack, email, comments to others |
| Additive, reversible writes clearly inside the request's scope | Deletes, force operations, overwriting someone else's work or uncommitted changes |
| Choosing between reasonable options (log it) | Anything outside the request, or touching another team's or person's work in progress |

Standing rules from CLAUDE.md and memory come in two kinds:
- **Hard prohibitions stay absolute.** Examples: never auto-commit, never push without approval, never delete without asking, never touch paths that are off-limits.
- **Ask-first rules become a choice plus a log entry while this skill is active.** Examples: "when unsure, ask first", "confirm scope before deliverables". Make the most reversible choice that the evidence supports, record it in the decision log, and surface it in the final report. Asking someone who is away only blocks the work.

When the user approved a plan earlier in the session, executing it is not a new question. Any departure from that plan (more tickets, a split, a fold) goes in the report as a decision.

## Decisions without the user

- **Pick the option that is easiest to reverse and best supported by evidence.** Record it and move on.
- **Never block on a question.** Park it in the report and continue with the other work.
- **A blocked dependency** (a login, an interactive prompt, a missing design): find a legitimate substitute and label the output as provisional. Never guess at credentials, and never bypass a confirmation prompt.

## Common mistakes

| Mistake | Instead |
|---|---|
| Returning a plan or draft when the user asked for the thing | Do the requested action; queue only what the authority line lists |
| Using only the tools you already had loaded | Inventory the skills, MCPs and CLIs first; load what fits |
| Self-review only | An independent reviewer agent checks the output against the original request |
| Asserting facts from old tickets or memory | Re-verify against the live code or system and cite the commit |
| Stopping at the first answer | Get a second opinion before building; research the standard |
| Hiding failures (weakening a test, trimming the AC) | Report the failure and what would fix it |
| A final message that buries the result | Done and links first, then decisions, verification, queued actions, open questions |
