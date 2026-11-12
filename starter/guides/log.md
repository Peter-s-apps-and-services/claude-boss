# Starter: Install /log session notes

Purpose: give every session a `/log` command that writes a short note of what was done and why.

## What the user gets
Typing `/log` in any session saves a session note to a folder they choose. Teams that run /log also append "Session note: [[...]]" to their log, linking the note.

## Steps
1. mgr: explain /log in one sentence and ask if they want it. Continue only after a yes.
2. mgr: `boss starter install log`.
3. mgr: ask where notes should go. Default: `<workspace>/Notes/`. Option: a folder inside an Obsidian vault (ask for the folder path and the vault's name).
4. mgr: create the folder if it doesn't exist.
5. mgr: write `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/log-skill.conf`:
   ```
   notes_dir=<absolute path to the folder>
   obsidian_vault=<vault name>
   ```
   Leave out `obsidian_vault` if they don't use Obsidian. If the file already exists, show it and ask before changing it.

## Verify
The conf file exists with an absolute `notes_dir`, and that folder exists. Optionally, run `/log` once with the user and check the note appears there.

## Done when
The skill is installed, the conf is written and the folder exists. Mark the task `[x]`.

## If they skip or want it changed
Skip: mark `[-]`. To change the folder later, edit `notes_dir` in log-skill.conf (mgr can do it on request).

## Edition note
Home: CLAUDE_CONFIG_DIR is ~/.claude-personal, so the skill goes to ~/.claude-personal/skills and the conf to ~/.claude-personal/log-skill.conf.
