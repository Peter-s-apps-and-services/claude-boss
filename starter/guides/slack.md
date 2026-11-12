# Starter: Connect Slack

Purpose: let Claude read the user's Slack through the claude.ai Slack connector.

## What the user gets
mgr and teams can search Slack, read channels and threads, and look up people. Nothing is ever posted unless the user asks for that specific message.

## Steps
1. mgr: use ToolSearch for "slack". If the tools are already there, go to Verify.
2. mgr: tell the user: open claude.ai, go to Settings > Connectors, find Slack, click Connect and pick their workspace.
3. user: connect it, then press RESTART or RELOAD on the manager tile in Claude Boss (or tell mgr "done").
4. mgr: after the restart, use ToolSearch for "slack" again. If the tools are still missing, ask the user to check the connector shows as connected and reload once more.

## Verify
Make one read-only call: look up the user's own Slack profile and show them their name and title. Send nothing: no messages, drafts, reactions or canvases.

## Done when
The profile lookup returns the user. Mark the task `[x]`.

## If they skip or want it changed
Skip: mark `[-]`. To switch workspace or disconnect, the user does it in claude.ai > Settings > Connectors, then reloads the manager.

## Edition note
Home uses its own claude.ai account (CLAUDE_CONFIG_DIR=~/.claude-personal), so connect Slack in that account.
