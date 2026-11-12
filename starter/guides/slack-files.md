# Starter: Send files to Slack

Purpose: let Claude upload files to Slack as the user. The Slack connector is text-only, so this uses the slack-send-file skill and the user's own Slack app.

## What the user gets
Claude can send a report, PDF or screenshot to a person or channel, as the user, after a dry run and their yes for each send.

## Steps
1. mgr: explain the setup (about 3 minutes, a Slack app of their own) and ask if they want it. Continue only after a yes.
2. mgr: `boss starter install slack-send-file`.
3. mgr: open the installed skill's `SETUP.md` and walk the user through it one step at a time.
4. user: create a Slack app from the manifest in SETUP.md (api.slack.com/apps > Create New App > From a manifest), install it to their workspace and copy the User OAuth Token (`xoxp-`). If Slack says "Request to Install", an admin must approve it first.
5. mgr: run the token-saving command from SETUP.md through `boss ask-run --interactive --cmd "<command>" --why "Save your Slack token without showing it"`. It reads the token with a hidden prompt. Never ask the user to paste the token into chat, and never print, cat or echo it.
6. user: paste the token into the hidden prompt, then tell mgr "token added".
7. mgr: create a tiny test file (for example a one-line .txt) and run the skill without `--yes`, addressed to the user's own DM. Show them the dry-run lines.
8. mgr: only after the user says yes, send it with `--yes` and show the permalink.

## Verify
The test file appears in the user's own DM.

## Done when
The test send to their own DM worked. Mark the task `[x]`.

## If they skip or want it changed
Skip: mark `[-]`. It is optional. To revoke, the user opens the app's page on api.slack.com, Install App > Revoke tokens, or deletes the app. Channel ids come from the Slack connector (Starter: Connect Slack); without it, sends work by person name or email only.

## Edition note
Home installs the skill to ~/.claude-personal/skills; follow the paths in that copy's SETUP.md.
