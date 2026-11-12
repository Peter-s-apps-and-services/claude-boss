# Starter: Connect Google Calendar

Purpose: let Claude read the user's Google Calendar through the claude.ai connector.

## What the user gets
mgr can see their day and, if they want, mention today's events at START DAY.

## Steps
1. mgr: use ToolSearch for "calendar". If the tools are already there, go to Verify.
2. mgr: tell the user: open claude.ai, go to Settings > Connectors, find Google Calendar, click Connect and sign in with the Google account they want.
3. user: connect it, then press RESTART or RELOAD on the manager tile in Claude Boss (or tell mgr "done").
4. mgr: after the restart, use ToolSearch for "calendar" again. If the tools are still missing, ask the user to check the connector shows as connected and reload once more.
5. mgr: after Verify, ask: "Want me to mention today's events at START DAY?" If yes, append one line to Rules.md, for example `- At START DAY, list today's calendar events (titles and times).`

## Verify
Make one read-only call: list today's events and show the user only the titles. Never create, change, delete or respond to events.

## Done when
Today's events come back (an empty day counts if the call works). Mark the task `[x]`.

## If they skip or want it changed
Skip: mark `[-]`. To stop the START DAY summary, remove that line from Rules.md. To disconnect, the user does it in claude.ai > Settings > Connectors.

## Edition note
Home uses its own claude.ai account (CLAUDE_CONFIG_DIR=~/.claude-personal), so connect the calendar in that account.
