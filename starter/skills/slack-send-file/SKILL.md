---
name: slack-send-file
description: Use when the user asks to send, share, post or DM a local file (report, PDF, HTML, screenshot, log, zip) to someone or a channel on Slack. The claude.ai Slack connector is text-only, so use this for any file.
---

# slack-send-file

Uploads one local file to Slack **as the user** (user token, not a bot) and posts it to a person's DM or a channel, with an optional comment. Dry run unless `--yes`.

```bash
python3 "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/slack-send-file/send.py" FILE --to "Alex" [--comment "text"] [--thread TS] [--yes]
```

`--to` takes a name (first, full, display or handle), an email, a user id (`U...`), or a channel/DM id (`C...`, `G...`, `D...`). The script doesn't look up `#channel` names, so pass the id for a channel (the Slack connector's `slack_search_channels` gives it).

## Procedure

1. Run without `--yes`. Show the user the `FILE`, `AS`, `TO` and `TEXT` lines.
2. A `REFUSE` line stops the run. Don't rename, copy or strip the file to get around it. Tell the user why. If the name matched several people, ask which one, then re-run with their user id.
3. Send with `--yes` only after the user approves this send to this recipient (or the task explicitly authorizes it). Report the `SENT <permalink>` line.
4. `NO TOKEN`: the user hasn't done the setup yet. Point them to `SETUP.md` in this folder.

## Checks

- Allowed types png, jpg, jpeg, gif, webp, pdf, txt, log, csv, json, md, html, zip; magic bytes must match; non-empty and 10 MB or less; refuses secret-looking names and contents (zip members too). The comment is scanned too.
- Refuses any token that isn't `xoxp-`, so files are never posted by a bot.
- The token lives in `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/automation/slack-send-file/.env` (chmod 600). Never print, cat or echo it.

## How it works

Uses Slack's current upload flow (`files.upload` was retired on 2025-11-12): `files.getUploadURLExternal` (filename, length) > POST raw bytes to `upload_url` > `files.completeUploadExternal` (files, channel_id, initial_comment, thread_ts). A DM is opened with `conversations.open`. The permalink comes from the completion response, or from `files.info`.

Offline self-check: `python3 send.py test`.
