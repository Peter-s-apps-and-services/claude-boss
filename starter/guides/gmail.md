# Starter: Connect your email (Gmail)

Purpose: let Claude read and triage the user's Gmail through the claude.ai Gmail connector.

## What the user gets
mgr and teams can search and read their email, and with the optional skills, triage the inbox and archive threads they approve.

## Steps
1. mgr: use ToolSearch for "gmail". If the tools are already there, go to Verify.
2. mgr: tell the user: open claude.ai, go to Settings > Connectors, find Gmail, click Connect and sign in with the Google account they want.
3. user: connect it, then press RESTART or RELOAD on the manager tile in Claude Boss (or tell mgr "done").
4. mgr: after the restart, use ToolSearch for "gmail" again. If the tools are still missing, ask the user to check the connector shows as connected and reload once more.

## Verify
Make one read-only call: search the inbox for the newest thread. Show the user only its subject line and ask if it looks right. Never send, reply, draft, label or archive anything.

## Done when
The search returns the user's own newest thread. Mark the task `[x]`.

## Afterwards (optional)
Offer two skills and install each only if the user says yes to it:
- `boss starter install inbox-triage`: sorts the inbox into needs reply, needs a look, and can archive.
- `boss starter install email-archive`: archives threads, only the ones the user approves.

## If they skip or want it changed
Skip: mark `[-]`. To switch accounts or disconnect, the user does it in claude.ai > Settings > Connectors, then reloads the manager.

## Edition note
Home uses its own claude.ai account (CLAUDE_CONFIG_DIR=~/.claude-personal), so connect Gmail in that account. Skills install to ~/.claude-personal/skills.
