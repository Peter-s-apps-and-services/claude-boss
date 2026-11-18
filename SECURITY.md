# Security

## Reporting a vulnerability

Report privately. Do not open a public issue.

Use a private security advisory on the GitHub repository (Security tab > Report a vulnerability).

Include the version (title bar, `vX.Y.Z · sha`), your macOS and Claude Code versions, steps to reproduce and the impact you see. You will get an acknowledgement, and a fix or an explanation once the report is understood. Please give a reasonable time to fix before disclosing publicly.

## Supported versions

Only the latest release (the `VERSION` on the main branch) gets fixes. Update with UPDATE in the app, or `git pull && ./scripts/install.sh`.

## Security model

Claude Boss runs on your Mac, as you, and starts your own `claude` CLI. It protects against accidents and against a team session overreaching. It does not protect against malicious software already running as your user.

- **Loopback server.** Hooks, the status line and the `boss` CLI talk to the app over HTTP bound to `127.0.0.1` only, local connections only, on a random port per launch. Requests without a whole HTTP request within 10 seconds are dropped.
- **One token per session, per launch.** Every request carries `X-Boss-Token` and `X-Boss-Session`. The token is an HMAC of the session id under a random per-launch key, compared in constant time, and it is checked as soon as the headers arrive, before any body is read. A session's token speaks only for that session: hook and status events claiming another session are ignored.
- **Manager by process tree.** Every route except `/hook` and `/status` (spawn, stop, peek, import, ask, ask-run, button presses) is accepted only when the connecting process is the manager session or one of its descendants. The app finds the process that holds the client end of the connection in the kernel's file table. A team, or anything outside the manager's tree, gets an immediate 403 even with a valid token.
- **Clean environment.** Sessions start with your environment minus `CLAUDECODE`, `CLAUDE_CONFIG_DIR`, `CLAUDE_CODE_*` and every inherited `BOSS_*` variable; the app then sets its own. `boss ask-run` commands run without `BOSS_*`, `CLAUDE*` and `CLAUDE_CONFIG_DIR`. The app refuses to start if `BOSS_PORT` or `BOSS_TOKEN` is already set.
- **Account isolation.** Claude Boss always unsets `CLAUDE_CONFIG_DIR`, so its sessions use `~/.claude`. Claude Boss Home sets it to its own folder (`~/.claude-personal`). An inherited value is never passed through.
- **Commands for you to run.** The manager can ask you to run a shell command (`boss ask-run`). Nothing runs until you click RUN on a sheet that shows the full command. Secret-looking strings are masked in the result typed back to the manager.
- **Review items.** REVIEW opens only existing paths inside your home folder after resolving symlinks, and only documents, images and media on an allow-list (HTML included). Everything else is revealed in Finder, never opened.
- **Design preview.** A second listener serves `~/Downloads/claude-review` read-only on `127.0.0.1:47555` (Claude Boss Home: 47557), without a token, so a browser tab can load it. It accepts only GET with a `Host` of `127.0.0.1` or `localhost` on that port, which blocks DNS rebinding. A request is served only if its path, with symlinks resolved, stays inside that team's folder. `..` and hidden files are refused. Any local process can read that folder anyway.
- **Folders.** The manager may not spawn a team in a folder listed in `blockedDirs`.
- **Email-watch module.** Runs `claude -p` with only Gmail search/read allowed and every Gmail write tool, Bash, file and web tool denied, ignoring user settings. Email text is treated as untrusted data in prompts.

## Known limitations

- **Sessions run with `--permission-mode auto`.** Claude Code decides which tool calls need approval; teams can edit files and run commands in their folders without asking you. Review what you put in `Tasks.md` and `Rules.md`.
- **Prompt injection.** Anything a session reads (web pages, repository files, email via the email-watch queue) can try to steer it. Claude Boss's prompts tell the manager to treat such text as data, but that is not a guarantee.
- **Same-user processes.** Any process running as you can read a session's token from its 0600 status-line file or its environment and report hook events as that session. It still cannot drive the app: that needs the manager's process tree. A process the manager itself starts (for example, a command a team talks it into running) has that right.
- **"approve all" and ALWAYS** grant permissions without further prompts for that team. Use with care. APPROVE ALL switches itself off after 60 minutes (SETTINGS) and is never restored after a relaunch.
- **Folder auto-trust**, when enabled, answers Claude Code's trust prompt with yes for every team folder, which lets project-level settings, hooks and MCP servers in that folder load. Leave it off for folders you have not vetted.
- **REMOTE** lets the manager session be driven from your Claude apps while it is on.
- **ntfy push** (email-watch, optional) sends email sender, subject and a short summary in plaintext to the public ntfy.sh server. See [PRIVACY.md](PRIVACY.md).
- **Not notarized.** Builds are signed with a local self-signed certificate or ad-hoc. Install from a `git clone` you trust; do not run copies from unknown sources.
- **UPDATE** pulls and builds whatever the configured git remote serves. Its security is your git remote's security.
