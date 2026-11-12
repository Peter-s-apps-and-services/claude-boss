# Support

## Before you ask

1. Read [Troubleshooting](README.md#troubleshooting) in the README. It covers stuck "trust this folder?" prompts, an unreadable `Tasks.md`, the wrong Claude account, `claude` not found and where every file lives.
2. Check that Claude Code itself works: `zsh -lc 'which claude'` prints a path, and `claude` starts and is logged in, in a plain Terminal.
3. Check the version in the title bar (`vX.Y.Z · sha`). If UPDATE shows an update, install it first; the problem may be fixed.

## Export diagnostics

**Help > Export Diagnostics…** writes a zip to `~/Downloads` and shows it in Finder. It contains the app log (`boss.log`, plus one older file), `config.json`, `state.json`, Claude Boss crash reports from `~/Library/Logs/DiagnosticReports`, the version, the macOS version and recent title-bar notices.

Before it is written, the session and manager tokens, your user name, your home path, email addresses and long hex strings are replaced. The token files (`statusline.curlrc`, `bin/boss`, `session-settings.json`) are never included. Nothing is uploaded: you decide whether to attach it. Look inside before sharing; task titles and folder names can still appear.

If the app quit unexpectedly last time, the title bar says so at the next launch and points to this menu item.

## File an issue

Open an issue on the GitHub repository (the one you cloned from). Include:

- the version from the title bar and your macOS version,
- your Claude Code version (`claude --version`),
- what you did, what you expected and what happened,
- the diagnostics zip, if it helps and you are comfortable sharing it.

Do not post tokens, email content, `Tasks.md` contents or anything else private in a public issue.

Security problems: do not open a public issue. See [SECURITY.md](SECURITY.md).
