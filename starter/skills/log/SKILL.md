---
name: log
description: Log the current Claude Code session as a markdown session-log note — summary, what was learned, what it was related to, and why. Use when the user says "/log", "log this session", "write up what we did", or wants a durable record of a session for later reference. Works in any project.
---

# /log — Session Log note

Write a durable record of the current session as a markdown note, then stop.
This is a retrospective/knowledge-capture skill, not a memory-system update — it
produces a human-readable note, not `~/.claude/projects/*/memory/*` entries (though
if something in the session is also memory-worthy per the auto-memory rules, save
that separately as usual — the two are complementary, not the same output).

## Steps

1. **Find where notes go.** Read `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/log-skill.conf`.
   It has a line `notes_dir=/abs/path` and optionally `obsidian_vault=<vault name>`.
   If the file is missing, ask the user once where session notes should go, then
   write the conf (create the folder too). When running inside Claude Boss, the
   system prompt names a Logs path like `<workspace>/Logs/<team>.md`; suggest
   `<workspace>/Notes/` (the parent of that Logs folder, plus `Notes`). In a
   non-interactive run with no conf, use that suggestion, or skip writing and say so.

2. **Pick the writer.** If `obsidian_vault` is set AND the `obsidian-cli` skill is
   available, invoke it (`Skill` tool, `skill: "obsidian-cli"`) and use it with
   that vault for search, create and append. Otherwise write plain markdown files
   in `notes_dir` with your normal file tools, and search with grep.

3. **Get the session ID.** Look for a UUID in the scratchpad directory path given
   in your system prompt (`.../<workspace>/<SESSION-ID>/scratchpad`) — that UUID
   is the session ID. If genuinely not available, ask the user or omit the field
   rather than fabricate one.

4. **Match existing conventions.** Glance at the existing notes in `notes_dir`
   (if any) and match their format. Otherwise use the "Default template" below.

5. **Decide: new note, or append to an existing one.** Check in this order,
   and stop at the first match:
   - **Exact session ID match.** `grep -rl "<session-id>" "<notes_dir>"`. If a
     note already contains it — this session was already logged once (resumed
     session, or `/log` called twice) — append a new dated entry to that note
     rather than duplicating it.
   - **Same project/topic match.** Otherwise, grep titles and `related:` lines
     for a note that's clearly about the same ongoing undertaking (the same
     feature, ticket, automation or repo). If one exists, append a new dated
     entry there instead of creating a one-off note. Only merge on a genuine
     match, not superficial wording similarity — when unsure, prefer a new note
     (a wrong merge pollutes another log; a duplicate is easy to consolidate).
   - **Otherwise, create a new note.**

   When appending, add the new material as its own dated sub-section (see
   "Append template") rather than blending prose from different sessions. For a
   note you expect to keep growing, prefer a topic-only title with no date in it.

6. **Compose the note** from the actual session, not generic filler:
   - **What was done** — the concrete work, decisions, and deliverables.
   - **What was learned** — mistakes made and the lesson extracted from each
     (root cause, not just "it broke"), plus any reusable pattern worth naming.
   - **What it was related to** — tickets, projects or features this session
     touched, as `[[Note Name]]` links where matching notes exist.
   - **Why it matters** — the actual motivation/stakes, not a restatement.
   Skip sections that have nothing real to say.

7. **Write the note.** File name = note title + `.md`, in `notes_dir`. Then print
   the note title on its own line as `Session note: [[<note title>]]`, plus the
   file path. A Claude Boss team copies that line into its log. Don't print the
   full content unless asked.

## Default template

```markdown
---
date: <YYYY-MM-DD>
session: <uuid>
related: [<project/ticket>, ...]
tags: [claude-code, session-log]
---

# Claude Code Session <date> — <short topic>

**Related:** [[<project or ticket note>]], ...

## What We Did

<numbered or bulleted concrete summary>

## What We Learned

### <mistake or insight, short title>

<what happened, root cause>

**Lesson:** <the generalizable takeaway>

## Why It Matters

<the actual stakes/motivation, one or two sentences>
```

## Append template

```markdown

---

## Session <date> (<short session-id>)

Session ID: <uuid>
**Related:** [[<project or ticket note>]], ...

### What We Did

<...>

### What We Learned

<...>
```

Keep the full session ID in each appended entry so the next exact-match grep finds it.

## Notes

- Lightweight: don't ask the user a battery of questions. Reconstruct the summary
  from the conversation; only ask what you genuinely cannot determine.
- If the user gives an explicit summary or framing with `/log`, use it as the backbone.
- Never fabricate tickets, links, or outcomes that didn't happen in this session.
- Non-interactive runs (e.g. an automation or a Claude Boss team): never block on a
  question. Fall back to "create a new note" rather than guessing at a merge, and
  note any ambiguity in the note itself.
