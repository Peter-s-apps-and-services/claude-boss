# Privacy

What Claude Boss reads, what leaves your Mac, where it goes and when. This describes the code in this repository; if the two ever disagree, the code wins and this file is a bug.

## Summary

- Claude Boss has no server, account, telemetry, analytics, crash reporting or update service of its own. It sends nothing to its authors.
- Your work goes to Anthropic through your own `claude` CLI, under your own Claude account, exactly as when you run Claude Code yourself.
- Everything else that touches the network is either your own tool doing its normal job (`git`, `gcloud`, `claude`) or an optional feature you turn on.

## What leaves the machine

| What | To whom | When | Off by default? |
|---|---|---|---|
| Prompts, file contents, tool output of every session (manager and teams) | Anthropic, via your `claude` CLI and your Claude account | Whenever a session runs | No: this is the app's purpose |
| `git fetch` of the repo's remote (no data of yours is sent beyond what git sends to fetch) | Your git remote (GitHub for the official repo) | At launch and every 30 minutes, only to show whether an update exists (it never pulls or builds) | No (only if the build recorded its source repo) |
| `git pull --ff-only` and a rebuild (SwiftPM may fetch dependencies from GitHub) | Your git remote, GitHub | Only when you click UPDATE and confirm | Yes: click only |
| `gcloud auth print-access-token` and `gcloud auth application-default print-access-token` | Google, as gcloud normally does to refresh a token | At launch and every 10 minutes | Yes: GCLOUD AUTH setting |
| `gcloud auth login` / `application-default login` (browser) | Google | Only when you click GCLOUD AUTH | Yes: click only |
| Remote Control session for the manager, and phone pushes it sends | Anthropic (Claude Code Remote Control), your Claude apps | Only while REMOTE is on | Yes |
| FROM A PICTURE (Theme): a downscaled PNG copy of the picture, without metadata, and a prompt | Anthropic, via your `claude` CLI (haiku) | Only when you drop or choose a picture | Yes: click only |
| `claude mcp list` (lists and health-checks your MCP servers and claude.ai connectors) | Each configured MCP server, Anthropic | When you open the MCPS tab | Yes: click only |
| START DAY login check (`login-check.py`): `gcloud auth print-access-token`, the application-default one, and `claude mcp list` | Google (only if gcloud is installed), each configured MCP server, Anthropic | Once at every START DAY, before teams spawn (the manager runs it, as its prompt says) | No: part of START (read-only, never prints a token) |
| Email-watch module: Gmail search through the claude.ai Gmail connector | Anthropic and Google, under your Claude account | Every 10 minutes via launchd | Yes: separate install |
| Email-watch module: ntfy push, in plaintext | ntfy.sh (public server) | When Claude Boss is down, the day is closed or AFK is on, and an actionable email arrives; also after 3 failed runs in a row | Yes: only if you set a topic |

Apart from the rows above, `Sources/`, `modules/` and `scripts/` make no network calls. The only HTTP client in the app (`boss` CLI, `URLSession`) talks to `127.0.0.1`.

### Sessions

Each session is your own `claude --permission-mode auto` in a login zsh, with your PATH, CLAUDE.md, memory, settings, MCP servers and plugins. Whatever those send (prompts, files Claude reads, command output, MCP tool calls) is sent by Claude Code under Anthropic's terms for your account. Claude Boss adds its own text to these sessions: the manager's system prompt, task titles, `Tasks.md`, `Rules.md`, log tails and your answers to questions. All of it goes to Anthropic as part of the conversation.

Transcripts are written by Claude Code to `~/.claude/projects` (or `~/.claude-personal/projects` for Claude Boss Home), as usual.

### Local hook server

Claude Code hooks, the status line and the `boss` CLI reach the app through an HTTP server that binds to `127.0.0.1` only (loopback, local connections only), on a random port chosen at launch. Every request must carry a per-session token derived from a random per-launch key. It is not reachable from other machines. A second loopback server on `127.0.0.1:47555` (Claude Boss Home: 47557) serves `~/Downloads/claude-review` for live previews, without a token. See [SECURITY.md](SECURITY.md).

### Optional features

All of these are off unless you turn them on.

- **GCLOUD AUTH** (setting in SETUP). When on, the app runs `gcloud auth print-access-token` and `gcloud auth application-default print-access-token` at launch and every 10 minutes to show whether your credentials still work. Only the exit code is used; the printed token is discarded and never stored, logged or sent anywhere by Claude Boss. gcloud itself may contact Google to refresh the token. The button runs gcloud's own browser login. Hidden when gcloud is not installed. A `config.json` written before this setting existed keeps the old behavior (on); turn it off in SETTINGS.
- **Folder auto-trust** (setting in SETUP). When on, the app answers Claude Code's "Do you trust the files in this folder?" prompt with yes for every team folder. Nothing is sent; it changes what Claude Code is allowed to load from that folder (project settings, hooks, MCP servers). Off means you answer it in the tile. As above, an older `config.json` without the key keeps it on.
- **REMOTE**. Starts the manager with Claude Code's `--remote-control`, so the manager session can be viewed and driven from your Claude apps, and tells the manager to send phone pushes through Claude Code. Manager only; teams never get it.
- **UPDATE**. Checking for updates runs `git fetch` in the clone you built from (see table). Installing runs `git pull --ff-only` and `scripts/install.sh`. It never prompts for credentials, stashes, resets or rebases.
- **Email-watch module** (`modules/email-watch`, installed separately with its own `install.sh`). A launchd job (`com.claudeboss.emailwatch`) runs `claude -p --model haiku` every 10 minutes, read-only, with only the Gmail search and read tools allowed (every Gmail write tool, Bash, file tools and web tools are denied). It reads your inbox through the claude.ai Gmail connector on the account `claude` uses, so the email content goes to Anthropic. New actionable threads (sender name, subject, a 12-word "ask", thread id) are appended to `~/.claude/automation/email-watch/queue.jsonl`, and the manager turns them into questions. Not available in Claude Boss Home.
  - **ntfy push (optional).** If you set a topic, the job sends `sender: subject - ask` in plaintext to `https://ntfy.sh/<topic>` when Claude Boss is not running, the day is closed or AFK is on. ntfy.sh is a public server: anyone who knows or guesses the topic can subscribe and read these messages, and ntfy.sh can read them too. Use a long random topic (for example `openssl rand -hex 16`), or leave it empty to send nothing.

## What the app reads locally

- **Workspace folder** (default `~/Documents/Claude Boss`): `Tasks.md`, `Rules.md`, `Logs/*.md`. The app writes starter files only when they are missing.
- **Projects folder**: the manager runs there; teams run in the folders the manager picks (never in `blockedDirs`).
- **`~/.claude`** (Claude Boss) or **`~/.claude-personal`** (Claude Boss Home): session transcripts under `projects/` for the token counts in the leaderboard and for IMPORT SESSION; `skills/` and `plugins/installed_plugins.json` for the SKILLS tab; `statusline.sh` if you have one, which the app's status line passes through to.
- **`~/Downloads/claude-review/`** and any other path a team lists for review, inside your home folder only, when you open REVIEW.
- **`~/.claude/automation/email-watch/`**: status of the email-watch job and its queue, only when the module is installed.
- **`~/Library/Logs/DiagnosticReports`**: Claude Boss crash reports, only when you send diagnostics.

## What the app stores

Under `~/Library/Application Support/ClaudeBoss/` (`ClaudeBoss-home/` for Claude Boss Home, `-test` suffix for test instances):

- `config.json`: your name, workspace and projects folders, settings.
- `state.json`: which session runs in which tile, open questions, AFK/REMOTE/day state.
- `usage-history.json`: daily spend rollup (day, hour, team, project, model, token counts) built locally from your Claude Code transcripts for the TREND tab.
- `logs/boss.log` (and one older rotation): the app's own log.
- `session-settings.json`, `bin/boss`, `bin/boss-statusline`, `curlrc/` (folder 0700, one 0600 file per session holding only that session's token; cleared each launch).
- `drops/`: images dragged into a tile as raw data (from a browser, Preview or a screenshot thumbnail), deleted at the next launch once older than a day.

Colors and text size are in the app's UserDefaults. Help > Send Diagnostics (or `ClaudeBoss cli diag export`) writes a zip to `~/Downloads` with versions, a rebuilt app log (team names aliased, no paths or message text), settings as flags only and crash reports, and refuses to write it if a secret scan finds anything (see SUPPORT.md). It is not sent anywhere; you choose whether to share it.

## Deleting everything

[Uninstall in the README](README.md#uninstall) lists everything Claude Boss puts on your Mac, with the commands to remove it.

Your workspace folder (tasks, rules, logs) and Claude Code's own transcripts in `~/.claude` are yours and are not removed by those steps. Delete them yourself if you want them gone. Data already sent to Anthropic, Google or ntfy.sh is governed by those services.
