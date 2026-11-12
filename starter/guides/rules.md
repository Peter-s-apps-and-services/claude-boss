# Starter: Refine your Rules

Purpose: turn a few quick answers into clear rules that mgr and every team follow.

## What the user gets
Rules.md says, in their own words, what Claude may and may not do: pushing, messaging, off-limits folders, how to ask, and when they are around.

## Steps
1. mgr: read `<workspace>/Rules.md` so you don't ask about something already covered.
2. mgr: ask these five questions, one or two at a time. Skip any the file already answers.
   - Pushing and deploying: may teams push, open PRs or deploy, or must they ask first?
   - Messaging other people: may Claude ever send email, Slack or other messages for them? (Default: never.)
   - Folders it must never touch: any paths that are off-limits?
   - How to ask: one question at a time, a short list, or a popup? Short or detailed?
   - Working hours and AFK: when are they usually around, and what should happen while they are away?
3. mgr: turn each answer into one plain line, for example `- Never push or deploy without asking first.`
4. mgr: show the new lines to the user and ask "Add these to Rules.md?"
5. mgr: after a yes, append the lines at the end of Rules.md. Never remove or rewrite existing lines. If a new rule conflicts with an old one, ask the user which one wins and change only what they say.

## Verify
Re-read Rules.md. The new lines are there and every line that was there before is unchanged.

## Done when
The user approved the lines and they are appended. Mark the task `[x]`.

## If they skip or want it changed
Skip: mark the line `[-]`. They can edit Rules.md by hand at any time, or ask mgr to add, change or remove a rule later.

## Edition note
Same in both editions. Rules.md lives in the edition's own workspace.
