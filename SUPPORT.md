# Support

## Before you ask

1. Read [Troubleshooting](README.md#troubleshooting) in the README. It covers stuck "trust this folder?" prompts, an unreadable `Tasks.md`, the wrong Claude account, `claude` not found and where every file lives.
2. Check that Claude Code itself works: `zsh -lc 'which claude'` prints a path, and `claude` starts and is logged in, in a plain Terminal.
3. Check the version in the title bar (`vX.Y.Z · sha`). If UPDATE shows an update, install it first; the problem may be fixed.

## Send diagnostics

**Help > Send Diagnostics…** writes one zip to `~/Downloads` and shows it in Finder. From Terminal (any window, no session needed): `"/Applications/Claude Boss.app/Contents/MacOS/ClaudeBoss" cli diag export [--out <folder>]` prints the zip's path.

What is inside: `info.txt` (Claude Boss, Claude Code and macOS versions, the Mac model, team count), `boss.log` rebuilt from known line formats only (team names become team-1, team-2...; folders, quoted text and messages are removed; lines it does not know become `<unrecognized>`; repeated lines are collapsed), `config.txt` (settings as flags: on/off and numbers, text settings only as set/empty) and Claude Boss crash reports from `~/Library/Logs/DiagnosticReports` with your home path, user name and device ids removed.

Never inside: task titles, `Tasks.md`, team logs, terminal or peek text, `state.json`, notices, environment values, the token files (`curlrc/`, `bin/boss`, `session-settings.json`).

Before the zip is written, a secret scan (built-in patterns, plus `gitleaks` when it is installed) checks every file; on any hit nothing is written and the app says why. Nothing is uploaded: you decide whether to send it.

If the app quit unexpectedly last time, the title bar says so at the next launch and points to this menu item.

## File an issue

Open an issue on the GitHub repository (the one you cloned from). Include:

- the version from the title bar and your macOS version,
- your Claude Code version (`claude --version`),
- what you did, what you expected and what happened,
- the diagnostics zip, if it helps and you are comfortable sharing it.

Do not post tokens, email content, `Tasks.md` contents or anything else private in a public issue.

Security problems: do not open a public issue. See [SECURITY.md](SECURITY.md).
