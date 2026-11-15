---
name: plan
description: Use FIRST, before searching files, whenever a request asks to plan, scope or break down work, even a small change - "plan X", "plan adding a flag", "plan the migration", "make a plan for", "how should we approach", "break this down", "write the plan", the plan step of a Claude Boss team brief, or to grill / stress-test a plan. Also use when resuming a task whose log has a '## Plan' checklist.
---

# plan

A plan is the set of decisions the builder cannot make alone: which premises are true, which skill does each step, which files change, and how each step is checked. Nothing else.

**Where it goes:** a `## Plan` section in the team's log (Claude Boss: `Logs/<team>.md` under today's date), else the plan file the user names, else the reply. Items are `- [ ]`. Tick them `- [x]` as they finish, in the file, not in memory. Add items when scope grows; never silently drop one.

## Before writing

1. If the codebase, a command or a file can answer a question, look it up. Ask only for **decisions** that change scope, behavior or risk. Ask one at a time, each with your recommended answer. In a Boss team, questions go to mgr ("Question for <user>: ...", <user> = the name your brief uses for the user) and you keep working on the rest.
2. A resource the user names (file, CLI, MCP, URL) is required input. Check it exists; never quietly swap in something else.
3. Several independent pieces of work: one plan each.

## The plan, in this order

```markdown
## Plan
Goal: <one sentence>. Out of scope: <adjacent cleanups, nice-to-haves -> Deferred>.
Language: <language> - <one-line reason: match the repo / zero-install helper / speed / type safety>.
Smallest change: no refactors, renames or "while I'm here" edits; bigger ideas go to Deferred.

Assumptions
| Premise | Status |
|---|---|
| <every factual premise the plan rests on> | verified (<how: file:line, command output, measurement>) / unverified -> checked in step 1, before any step that depends on it |

Skill map: <step> = <skill> -> ... (say "no skill fits" where none does)

Steps
- [ ] 1. <action> - files: <paths> - check: <command> -> <output that means pass>
- [ ] ...
- [ ] N. Tests and quality checks: <test command, lint/build, real-world inputs: messy data, empty, large, errors>
- [ ] Independent review: fresh agent (code-review skill, or a reviewer given the diff, not your reasoning)
- [ ] Skill review: which skill would have helped, should be re-enabled, or which repeated manual step deserves a new skill
- [ ] /log
- [ ] DONE report

Deferred: <items>
```

The last four items (review, skill review, /log, DONE) are copied as-is into every plan, however small the work.

**After writing the plan:** if the request was only to plan ("plan X", "make a plan"), stop and wait for a go before building. In a Claude Boss team, follow the brief: report the plan to mgr and carry on unless the brief says to wait.

## Rules for each part

**Assumptions.** List every premise, including the ones the request states as fact. Verify unverified ones *before building on them*, usually as step 1. A premise that turns out false changes the plan: update it before continuing.

**Steps.**
- A step is done when the builder can do exactly one reasonable thing from it. "Handle edge cases", "add validation", "TBD", "write tests" decide nothing: replace them with the case, the rule, the test name.
- Each step names its files (or symbol/pattern to copy) and its check: the command to run and the output that means pass. "Should work" is not a check.
- Fold setup, config and docs into the step that needs them. Split only where one step could be rejected while the next is approved.
- Size: 2-4 steps for small work, 3-6 normally, up to 8 for cross-cutting work. A plan longer than the code it describes has written the code: give file, symbol and behavior; write a signature only when a later step depends on it.
- Keep names identical across steps.

**Tests.** For each behavior change: input -> expected result, covering happy path, empty/edge, error. No behavior change: `Test: none - <reason>`. List the ~3-5 inputs a real user will hit that no test covers yet, and add each test to the step whose code handles it.

## While executing

- Re-read the step before doing it; the plan has the exact values.
- Don't stop between steps to check in. Resolve ambiguity yourself and log it: `Ruling: <decision> - <why> - <cost if wrong>`. A change from the plan without a Ruling line is a hidden decision.
- Stop and ask only for: irreversible or destructive actions, security-sensitive actions, outside side effects (push, merge, publish, messaging people), or a plan so broken every path is a guess.
- A failing check: decide whether the code or the plan is wrong. Never bend the code just to match the expected output.

## Review and DONE

- The reviewer gets the diff, the uncovered-input list and the Ruling lines, not your reasoning. Fix critical/important findings (each proven by a check); log minor ones as Deferred for the user.
- DONE report: what changed, check results (pasted, not paraphrased), every Ruling with its cost if wrong, Deferred items, skill-review findings.

## Grilling a plan

When asked to grill or stress-test a plan: walk each branch of the decision tree, one question at a time, each with your recommended answer; look up facts instead of asking; don't build until the user confirms shared understanding.
