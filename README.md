# Claude Boss

A native macOS app that runs your day of Claude Code work. A **manager** session (left column) reads your task list and opens up to **15 team sessions** in a matrix that resizes with the tile count (2x2 up to 4, 3x2, 3x3, 4x3, 5x3 at 13-15), each a real `claude` terminal in the right project folder. Teams delegate to subagents, report to the manager and message each other by name. When a team needs you, its tile turns **red**. Usage and spend show in the leaderboard (right column).

![Claude Boss: the manager on the left, team tiles on the right](assets/screenshot.png)

Swift + SwiftUI + [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm). No Electron, no web view.

What leaves your Mac: [PRIVACY.md](PRIVACY.md). Help: [SUPPORT.md](SUPPORT.md). Reporting a vulnerability: [SECURITY.md](SECURITY.md).

## Requirements

- macOS 14 or later.
- Claude Code installed and logged in. `claude` must be on your PATH in a login zsh (`zsh -lc 'which claude'` should print a path). Tested with Claude Code 2.1.317, which is also the minimum: an older `claude` blocks START (CHECKS opens and says to run `claude update`, then RECHECK), and `boss spawn` / `boss import` refuse until it is updated, because without cross-session SendMessage no team can reach the manager. It relies on `--permission-mode auto`, cross-session SendMessage and, for REMOTE only, Remote Control.
- A Swift 6.0 or newer toolchain: Xcode Command Line Tools 16 or later (`xcode-select --install`; check with `swift --version`). Full Xcode is not needed.
- Network access to GitHub on the first build: SwiftPM fetches SwiftTerm and its dependencies. The first build takes a few minutes.
- Access to the repo: it is private, so ask its owner (GitHub user `peterviernik`) for an invite. Accept it on github.com before cloning. With the GitHub CLI, `gh repo clone peterviernik/claude-boss` also works. Prefer the SSH URL (or run `gh auth setup-git` before an https clone): UPDATE needs git to fetch without a password prompt.
- Optional: Obsidian. The workspace is plain Markdown, so any folder works.

## Install

```sh
git clone https://github.com/peterviernik/claude-boss.git claude-boss   # or git@github.com:peterviernik/claude-boss.git
cd claude-boss
./scripts/install.sh
open "/Applications/Claude Boss.app"    # use the path install.sh prints: ~/Applications for non-admin users
```

Use `git clone`, not GitHub's Download ZIP: UPDATE needs the `.git` folder. Keep the clone where it is: `install.sh` records its path in the app's preferences (`BossRepoPath`, never in the app bundle), and UPDATE pulls and rebuilds there (re-run `install.sh` from the new place if you move it). A copy of the app shared as a zip has no clone: its UPDATE sheet says to clone the repo and install from it, and offers no UPDATE button. UPDATE runs git non-interactively, so your clone's credentials (ssh agent or keychain) must work without a prompt.

The first `install.sh` in Terminal also runs `make-signing-cert.sh`, which adds a self-signed "Claude Boss Dev" code-signing certificate to your login keychain (for your user only, no admin; macOS shows a "Certificate Trust Settings" dialog that asks for your Mac password once). Builds then keep one code identity, so macOS keeps your Screen Recording, microphone and folder grants across every UPDATE. Without it the build is signed ad-hoc and macOS asks again after each update. UPDATE never creates the certificate (it can't ask for a password), it only warns. Skip it with `BOSS_NO_SIGNING_CERT=1`; run `./scripts/make-signing-cert.sh` yourself to create or repair it later (safe to re-run: it re-trusts an untrusted one and leaves a valid one alone).

With Command Line Tools (no Xcode) the build prints a few `ld: warning: search path '/Library/Developer/CommandLineTools/Developer/...' not found` lines. They come from SwiftPM itself, not from Claude Boss, and are harmless.

`install.sh` builds the app and copies `Claude Boss.app` to `/Applications`, replacing any older copy. No sudo: when `/Applications` isn't writable for you (not an admin user) it installs into `~/Applications` instead and says so. Run it again after pulling to update. UPDATE, its green dot and the relaunch use whichever of `/Applications` and `~/Applications` holds the app; with both, the one installed last. Upgrading from an older version that installed into `~/Applications`: the old copy stays there; delete it yourself once the `/Applications` one runs.

**Upgrade:** `git pull && ./scripts/install.sh` (same destination rule as above), then relaunch, or press **UPDATE** in the app. The running version (`vX.Y.Z · sha`, `-dirty` for uncommitted builds) is in the title bar next to CLAUDE BOSS; click it for the changelog. The version lives in `VERSION`; keep `CHANGELOG.md` in step.

Optional extras (email watch) install separately: see [Optional modules](#optional-modules).

### Opening the app (Gatekeeper)

- **Built from source** (`git clone`, then `./scripts/install.sh`, the recommended route): the files are not quarantined, wherever it installs (`/Applications` or `~/Applications`), so the app opens with no Gatekeeper prompt.
- **Downloaded copy** (zip or dmg via browser, Slack, AirDrop or email): macOS quarantines it and, on first open, says it can't verify the app is free of malware, offering only **Done** or **Move to Trash**. Click **Done**, open **System Settings > Privacy & Security**, scroll to **Security**, click **Open Anyway** next to Claude Boss, and confirm with your Mac password. It opens normally after that. (Right-click > Open no longer works on macOS 15 Sequoia and later.)

The local "Claude Boss Dev" certificate is only trusted on the Mac that made it, so it doesn't help other Macs. A smooth download needs Developer ID signing plus Apple notarization, which isn't set up.

## Uninstall

Quit Claude Boss (and Claude Boss Home), then paste the lines for what you installed. Nothing needs sudo. A "not found" error just means that piece was never there. Work and Home bundle ids are `com.peterv.claudeboss` and `com.peterv.claudeboss.home`.

```sh
# 1. Privacy grants (Screen Recording, microphone, folders...). Do this before deleting the apps: tccutil needs them.
tccutil reset All com.peterv.claudeboss; tccutil reset All com.peterv.claudeboss.home
# 2. Email-watch module: stops launchd jobs com.claudeboss.emailwatch and legacy com.peterv.emailwatch,
#    removes their plists from ~/Library/LaunchAgents and deletes ~/.claude/automation/email-watch.
modules/email-watch/uninstall.sh --purge     # from the clone; without it:
for L in com.claudeboss.emailwatch com.peterv.emailwatch; do launchctl bootout gui/$(id -u)/$L; rm -f ~/Library/LaunchAgents/$L.plist; done; rm -rf ~/.claude/automation/email-watch
# 3. The apps, from whichever folder install.sh used
rm -rf "/Applications/Claude Boss.app" "/Applications/Claude Boss Home.app" ~/Applications/"Claude Boss.app" ~/Applications/"Claude Boss Home.app"
# 4. App data (config, state, logs, session-settings.json, bin/boss), caches (incl. a staged UPDATE in staged-update/), preferences
rm -rf ~/Library/"Application Support"/{ClaudeBoss,ClaudeBoss-home,ClaudeBoss-test,ClaudeBoss-home-test} ~/Library/{Caches,HTTPStorages}/{com.peterv.claudeboss,com.peterv.claudeboss.home}
defaults delete com.peterv.claudeboss; defaults delete com.peterv.claudeboss.home
# 5. The "Claude Boss Dev" signing certificate, its private key and its code-signing trust setting
security delete-identity -t -c "Claude Boss Dev" ~/Library/Keychains/login.keychain-db
#    (a leftover certificate without its key: security delete-certificate -t -c "Claude Boss Dev" ~/Library/Keychains/login.keychain-db)
# 6. Starter skills Boss installed: only folders with a .boss-version marker (an edited copy keeps it, so check the list), then rm -rf each
find ~/.claude/skills ~/.claude-personal/skills -maxdepth 2 -name .boss-version 2>/dev/null | sed 's#/.boss-version$##'
```

Also, if you used them (Home: same names under `~/.claude-personal`):
- **Starter skill settings**, written by the skills or the manager, not the app. `~/.claude/automation/slack-send-file/.env` holds your Slack token: delete the folder and revoke the token in Slack. `~/.claude/log-skill.conf`, `inbox-triage-rules.md` and `email-archive-log.md` hold your own rules and log.
- **Test instances:** `rm -rf ~/.claude-boss-test` (their Claude Code login).
- **Review copies:** `~/Downloads/claude-review`.
- **The clone:** delete the folder (its `.build` holds the build output).

Claude Boss never edits `~/.claude/settings.json`. Its hooks (HTTP to 127.0.0.1), status line and memory excludes live in `session-settings.json` in its Application Support folder and are passed to each session with `--settings`, so step 4 removes them. Not removed, because they are yours or Claude Code's: your workspace (`Tasks.md`, `Rules.md`, `Logs/`), Claude Code itself and its `~/.claude` (login, transcripts in `projects/`), and `~/.claude-personal`.

## Optional: Home Edition (second app for a personal account)

Most people need only Claude Boss, and a plain `./scripts/install.sh` installs only that app. If you also want a second app for a personal Claude account, opt in once:

```sh
./scripts/install.sh --home
```

This also installs **Claude Boss Home**, whose sessions run with `CLAUDE_CONFIG_DIR=~/.claude-personal`. It runs side by side with Claude Boss and has its own:
- icon (blue tile) and default colors (PAPER)
- App Support folder (`ClaudeBoss-home`): config, state, hooks and `boss`
- setup (workspace, projects folder)
- session names (`homemgr`, `home-<team>`)

From then on, every `install.sh` and every UPDATE (from either app) rebuilds both, as long as `Claude Boss Home.app` is installed. Delete that app to opt out. One-time setup: sign in once with `CLAUDE_CONFIG_DIR=~/.claude-personal claude`, then fill in SETUP in Claude Boss Home.

## Optional modules

Modules are opt-in extras in `modules/<name>/` that install outside the app. Today: `email-watch`. The pre-push gate will follow the same layout later.

**email-watch.** A launchd job (`com.claudeboss.emailwatch`, every 10 min) runs `claude -p --model haiku` read-only against your Claude Gmail connector (enable the claude.ai Gmail connector on the account `claude` uses). New actionable inbox threads are appended to `~/.claude/automation/email-watch/queue.jsonl`. When Claude Boss is down, the day is closed or AFK is on, it pushes to your own ntfy topic (optional). Cost is about $0.006-0.011 per run, about $1/day.

- **Install:** `modules/email-watch/install.sh`. It asks for your Gmail address, your name and an optional ntfy topic, or takes `--email`, `--name`, `--ntfy` and `--yes`. Settings go to `~/.claude/automation/email-watch/config.env`, which a later install never overwrites. Running it again is safe. It replaces an older `com.peterv.emailwatch` job and keeps its state; such a pre-module install has no `.module-version`, so run `install.sh` once by hand (UPDATE only refreshes installed modules).
- **Uninstall:** `modules/email-watch/uninstall.sh` stops the job and removes the plist but keeps state; `--purge` deletes the folder.
- **Update:** `scripts/install.sh` (so also UPDATE) re-runs an installed module's installer whenever `modules/<name>/VERSION` differs from the installed `.module-version`. It never touches `config.env`.
- **Manager:** when installed, the manager prompt tells the manager to arm a Monitor on `queue.jsonl` at every START and turn each line into a `boss ask`. Queue fields are untrusted email text.
- **MAIL indicator:** appears in the title bar when the module is installed (see Daily use).

## Starter kit

Optional setup steps for a new user, plus a few generic skills, shipped in `starter/` (copied into the app by `scripts/bundle.sh`).

- **Starter tasks** are `Tasks.md` lines titled `Starter: ...` with no team: write your first real task (first, so day one is not an empty board), refine your Rules, set up a Taste folder, connect Gmail, connect Slack, send files to Slack, install /log, connect Google Calendar. The manager runs them itself in its chat (never as a team), following `starter/guides/<slug>.md`, and offers one a day at START: do, skip (`[-]`) or change. To run one now, click it in the task list and press **ASK MGR TO DO THIS NOW**. Home leaves out the two Slack tasks.
- **Getting them:** tick "add starter tasks" (marked RECOMMENDED, right under the folders) in first-run setup (an existing `Tasks.md` is never overwritten), or tell the manager "add the starter tasks" (`boss starter add-tasks`: appends only titles that are missing).
- **Skills:** `log`, `readable-text`, `give-it-your-best`, `slack-send-file`, `inbox-triage` + `email-archive`, `pull-all`, in `starter/skills/`. The manager installs one only after you say yes (`boss starter install <name>`) into `~/.claude/skills` (Home: `~/.claude-personal/skills`; a test instance: `<support dir>/test-skills`; `BOSS_SKILLS_DIR` overrides). It never overwrites a skill you own or edited. An installed copy records its version and checksum in `.boss-version`; when a newer version ships, `boss starter` says "update available" and the manager offers it once, only if your copy is unchanged. User settings (log-skill.conf, the Slack token, inbox rules) live in the config dir, outside the skill folder.
- **`boss idle-watch`** prints `IDLE>2m: <team>` once per idle stretch; run it as a Monitor.

## First-run setup

With no config, the app opens a **FIRST-RUN SETUP** sheet:

| Field | What it is |
|---|---|
| Your name | Used in prompts, for example "waiting on <name>". |
| Workspace folder | Holds `Tasks.md`, `Rules.md` and `Logs/`. Any folder; it can live inside an Obsidian vault. Default `~/Documents/Claude Boss`. |
| Projects folder | Where the manager runs and looks for projects. Default `~/Developer` if it exists, else `~/Projects` if it exists, else your home folder. |
| Trust folders automatically | Off by default. On: the app answers Claude Code's "trust this folder?" prompt for the manager and every team folder (`autoTrust`). Off: you answer it in the red tile. |
| Show GCLOUD AUTH | Off by default. On: the GCLOUD AUTH button appears and gcloud credentials are checked every 10 minutes (`gcloud`). |
| Add starter tasks | Off by default, offered first and marked RECOMMENDED. On: the new `Tasks.md` gets the optional starter tasks, first-task first (see Starter kit). Off: `Tasks.md` holds only the legend. |
| Standing rules (optional) | Your personal rules, appended to `Rules.md` when it is first created. |

START launches the manager on your Claude plan; an empty Tasks.md is safe.

The answers are saved to `~/Library/Application Support/ClaudeBoss/config.json`. A config.json saved before those two options existed keeps both on. Two optional keys there have no field in the sheet: `blockedDirs` (folders the manager may never spawn a team in, for example `["/Users/you/Documents/Private"]`) and `notesRoot` (an Obsidian vault around the workspace, where `[[links]]` in logs and `Projects/*.md` hub notes are looked up). **SETTINGS** in the top bar (next to THEME) reopens the same sheet. Changes apply to sessions started afterwards, so press START or relaunch to pick them up.

### Tasks.md

One task per line, in priority order:

```
- [ ] Title | team-name | /abs/project/dir
```

| Status | Meaning |
|---|---|
| `[ ]` | todo |
| `[/]` | running |
| `[?]` | waiting on you |
| `[x]` | done |
| `[-]` | cancelled |

A `[?]` line can name what it waits on in a 4th field: `- [?] Title | team | /dir | waiting: <your name> - decide who owns the fix` (who is you, a person or a team). The row shows it on a second line; **RESUME** asks the manager to re-check and restart the task (the buttons then read SENT TO MGR… or QUEUED — MGR IS BUSY until the manager acts, max 2 min), **ANSWER…** opens a sheet with the question in large type and a box for your answer (Cmd+Enter sends it to the manager). Both are also in the task's log sheet. Write `<what>` as a direct question. For more context, the team log can carry a `## Question for <your name> (task <n>)` section, one per question (the latest one tagged with that task is shown, rendered as Markdown; an untagged one only when the team has no other `[?]` task); its `- [ ] <answer>` lines become quick-answer buttons. A task waiting on someone else offers RESUME instead of a text box.

When the manager needs you it runs `boss ask --question "<question>" [--options "a|b|c"] [--task <n>]`. The question is pinned under **QUESTIONS** in the **Q&A** tab (next to TASKS, under the manager terminal). Q&A has two sub-tabs, QUESTIONS (red) and ANSWERS (green), each with its count, styled like the task filters; it shows QUESTIONS while any are open, otherwise ANSWERS. The tab turns red and opens by itself, and the manager column stays red while any question is open. Each option is a large card; `--options "Ship now::tests pass, release today|Wait"` adds a short explanation under a card's label (only the label goes into the answer box). Log questions take the same `- [ ] <answer>::<why>` form. Click a question to open the same answer sheet; SEND types `[BOSS] ANSWER Q<id> ("<question>", task n): <text>` to the manager (the question rides along, since a question can outlive the manager that asked it) and unpins it. Open questions are kept in state.json, so they survive a relaunch. With the email-watch module, `boss ask --from-queue <n>` pins line n of its queue.jsonl: the app reads the email fields itself, so no email text passes through a shell. `boss ask --done <id>` lets the manager clear one, and answering a [?] task also clears the questions linked to it with `--task`.

**Answers.** When you ask the manager something factual in chat ("what is the live demo URL?"), it also runs `boss answer --question "<your question>" --text "<markdown answer>" [--task <n>]`. The answer is saved as a card in the Q&A tab's **ANSWERS** sub-tab and kept (in state.json, across relaunches) until you click its ×. Cards show markdown; every web link gets a row that opens on click with a COPY button. Click a card's title to fold it. Asking the same question again replaces the old card. The manager can run `boss answer --list` to see what is saved and `boss answer --done <id>` to retire a stale one.

**Documents to review.** A team lists what you should look at under `## For <your name> to review` in its log, one `- [ ] /absolute/path — short note` per item (files or folders; several such sections are fine). The row shows a red **REVIEW n** chip, and the **REVIEW** tab lists every task with unreviewed items. The chip (or REVIEW in the log sheet) opens a list with thumbnails; click an item to open it: Markdown and text files (`.md`, `.markdown`, `.txt`) render inside the app (GFM pipe tables included, mermaid shows as a code box) with OPEN IN APP and MARK REVIEWED, anything else opens in its default app (folders open in Finder), **OPEN ALL** opens the unreviewed ones, and the checkbox marks one `[x]` in the log. Only items that open count and are listed: existing paths inside your home folder (symlinks are resolved first) that are not scripts, apps or other executables. Anything else (missing, /private/tmp, executables) sits in a collapsed NOT REVIEWABLE footer, and executables there are revealed in Finder instead of run. Teams list only what you must see or decide (a final report, proof screenshots, a document you will send, a choice): at most 3 items, never scripts, sources, drafts or raw output, and a line is ticked `[x]` once acted on. Once a task is `[x]` or `[-]` its items stop counting in the chip and tab, unless the line says "(needs <your name>)" (teams use that only for the final deliverable).

Team and folder are optional for a todo; the manager fills them in, or marks the task `[?]` and asks you rather than inventing a project. Malformed lines show in red, never silently dropped. `Rules.md` holds standing rules the manager reads at every START.

## Daily use

**Controls (bottom of the right column)**

- **START**: starts the day with a **fresh** manager session every time, so its context window (and cost) stays small. A running manager is ended first (asks only if it is mid-reply); teams keep running. The new manager reads the tail of its own log, `Tasks.md` and `Rules.md`, picks up the teams via `boss list` and spawns teams for the top tasks.
- **FINISH**: every team writes a handoff to its log and reports to the manager, which closes the day. The next launch starts fresh. Without FINISH (crash or plain quit), the next launch resumes every tile where it was.
- **RESTART**: FINISH, wait until everyone is idle (up to 15 minutes), then START.
- **AFK**: a state, not a message. The manager runs `boss state` before it asks you anything: with AFK on it decides the most reversible option itself, logs why and still pins the question for your return. Turning AFK on also types one status line into the manager so one idling on a pinned question settles it. Teams never hear AFK: they ask the manager, which is the single gate to you.
- **REMOTE**: turns on Claude Code Remote Control for the manager only, so you can drive the day from your phone. It relaunches the manager on the same session once it is idle (shows `…` until then). While it is on, the manager also sends a phone push for anything that needs you.
- **RELOAD**: types `/reload-skills` and `/reload-plugins` into the manager and every live team, so newly installed skills and plugins show up without a restart. Each session waits until it is idle with no dialog or permission open (`RELOAD 2/5` meanwhile); one still busy after 2 minutes is skipped and named in the title bar.
- **GCLOUD AUTH**: runs `gcloud auth login` then `gcloud auth application-default login` as plain processes (browser flow, 3 min timeout per step; the result or a short error shows in the title bar). The dot shows whether both credentials still work (● valid, ○ expired), checked at launch and every 10 minutes. Off until you tick it in setup or SETTINGS; hidden when gcloud is not installed. While off, gcloud is never run.
- **UPDATE**: the green dot blinks when origin has a newer version. That check (at launch, then every 30 min) only fetches and compares versions; it never pulls or builds. When it fails 3 times in a row (about an hour) the button reads **UPDATE CHECK FAILED**; click for why (usually an https clone without a credential helper: use the SSH URL or `gh auth setup-git`). A click on UPDATE, then UPDATE in the sheet, closes the sheet and pulls (fast-forward only) and builds the new version in the background into `~/Library/Caches/<bundle id>/staged-update` while you keep working; the installed app is not touched. Meanwhile the button shows Clawd hammering the version; click it to see the build output. When the build is ready it reads **RELAUNCH TO vX.Y.Z**: click, then **Relaunch Now** copies the build into place and relaunches (sessions resume), or **Later** keeps it ready. A dirty or diverged checkout, or a failed build, shows **UPDATE FAILED**; click for the log (`staged-update.log`), Update… (⇧⌘U) tries again. A commit that is already staged is not built twice. `install.sh --stage DIR` / `--staged DIR` are the two halves.
- **MAIL** (title bar, next to UPDATE): read-only status of the `com.claudeboss.emailwatch` launchd job (falling back to the legacy `com.peterv.emailwatch`). Dot: green = loaded and last run ok, amber = last run failed or overdue, grey = not loaded; then a countdown to the next run (last run + 10 min). Hover for the last pull, its result and cost, and today's runs and cost; click opens `run.log`. Polled every 15 s (`launchctl list` + run.log mtime). Hidden unless the [email-watch module](#optional-modules) is installed (`~/.claude/automation/email-watch/watch.sh` exists).

**Top bar**

- **AWAKE**: keeps the Mac and display awake, like `caffeinate -i -d` (native power assertions, no root, released by macOS if the app crashes). Click toggles OFF / on; right-click picks ON, ON for 1, 2 or 4 hours (the label counts down, `AWAKE 1:42`), or AUTO: awake while any tile is WORKING or AFK is on (`AWAKE AUTO·ON` while holding). The mode survives a relaunch and UPDATE. It cannot keep a closed MacBook awake on battery (that needs root `pmset disablesleep`). `pmset -g assertions` lists it as "Claude Boss: keep awake".
- **THEME**: presets (Ivory, Paper, Sepia, Dark) and per-color pickers, READING FONT for questions, answers and documents (Off = mono, SF Pro or IBM Plex Sans) and MONO FONT for everything else, terminals included (SF Mono, the bundled JetBrains Mono and IBM Plex Mono, or any installed monospaced font). Applies live.
  - **FROM A PICTURE**: drop or choose an image. Claude (haiku, via your local `claude` on the app's account) suggests a light and a dark palette. Contrast is checked in code and fixed where needed: 7:1 for text, 4.5:1 for hues, 3:1 for borders and the accent. The whole app previews the suggestion live, with APPLY, TRY AGAIN and CANCEL. SAVE AS PRESET adds a named preset to the row (right-click a preset to delete it). Tick SAVE TO TASTE to also copy the picture and the palette into `Taste/` on APPLY. Only a downscaled PNG copy without metadata is sent.
- **SETTINGS**: the setup sheet above.
- **TEXT - / +**: terminal text size. Also Cmd+= (bigger), Cmd+- (smaller), Cmd+0 (reset).
- Errors appear in red next to the title.

**Tiles**

- The title bar is one line (`name · model · n agents … STATE`); when the full team name does not fit, it becomes two lines (number and name, then model, state and buttons).
- A tile turns **red** only when you are actually needed:
  - A permission request, with **APPROVE**, **DENY** and **ALWAYS** buttons (ALWAYS adds Claude Code's suggested rule).
    **READ** opens the whole request at reading size, with the same buttons. An AskUserQuestion shows its options as buttons: a click answers it (no terminal selector), and the manager's is also pinned under Q&A.
  - A team ending its turn with `NEEDS-HUMAN: <question>`. The tile shows **NEEDS YOU** with **YES**, **NO** and **REPLY...**; your answer is typed into that team's terminal.
  - A session stuck at startup, or crashed (click resume).
- **approve all** (per tile) answers every permission request from that team with allow. Use with care. It switches itself off after 60 minutes (APPROVE ALL MINUTES in SETTINGS) and is never restored after a relaunch.
- Click into a tile to type in its terminal directly; Esc leaves focus.
- **IMPORT SESSION** (on the first free slot): resume an existing Claude Code session into a tile. It lists recent sessions from `~/.claude/projects`, newest first. Pick one, give it a team name and task. A session written to in the last 2 minutes is flagged "may be open elsewhere" and needs a confirm tick, since two processes resuming one session fork its transcript.

**Manager column strip**: EDIT RULES and TASKS.MD edit those files in-app (Save refuses if the file changed on disk meanwhile). RULES, SKILLS and MCPS show, read-only, what is in effect.

## How teams work

The manager drives the matrix with the `boss` CLI:

```
boss list
boss state
boss spawn --name <team> --dir <abs dir> --task "<title>" [--brief "<text>"] [--model <m>]
boss import <sessionID> --name <team> [--task "<title>"] [--force]
boss stop <team>
boss peek <team>
boss ask-run --cmd "<command>" --why "<one line reason>" [--interactive]
```

`boss` is the app binary itself and works only inside the manager session. Teams talk to the manager and to each other with Claude Code's SendMessage. `boss ask-run` is how the manager gets you to run a shell command: a popup centered over the window shows the reason and the exact command (full, scrollable) with RUN / COPY / CANCEL, and nothing runs without a click. RUN executes it with `/bin/zsh -lc` in your own environment (no Claude, 5 minute timeout); `--interactive` opens a plain Terminal window instead (browser logins, prompts; opened from a private `.command` file, no AppleScript) and reports only the exit code; the window stays open afterwards. A popup that arrives while another sheet is open waits until that sheet closes; the window comes to front and the Dock icon bounces. The result is typed into the manager's terminal as one line, `[BOSS] RUN RESULT <id>: exit N — <output>` (tail of the last ~4 KB, lines joined with ⏎, secret-looking strings masked), or `[BOSS] RUN CANCELLED <id>`. Teams cannot call it: the app accepts `boss` commands only from processes under the manager session.

Each team keeps a work log and end-of-day handoff in `<workspace>/Logs/<team>.md`.

**Live design preview.** While the app runs, `~/Downloads/claude-review` is served read-only at `http://127.0.0.1:47555/<team>/` (127.0.0.1 only; a page can read only its own team's folder). Teams save HTML designs there and send the URL once. Open it once in your browser: every time the team saves, that same tab reloads itself in place, so no new tab opens. A folder without `index.html` shows a list of its files. If port 47555 is taken, the preview stays off and retries every 10 seconds; the rest of the app works as usual. A test instance uses port 47556.

Under the hood:

- Sessions run `claude --permission-mode auto` in your login zsh, so they get your PATH, direnv, CLAUDE.md and memory.
- Red tiles are driven by Claude Code hooks posting to a server on 127.0.0.1 only, on a random port. Each session has its own per-launch token, passed through an environment variable (and, for the status line, its own 0600 file), and can report events only for itself.
- Spawn, stop, peek, ask and the buttons are accepted only from processes under the manager session (the app checks which process opened the connection). A team, or a script it runs, cannot open sessions or approve anything, even with a copied token. See SECURITY.md.
- App state (which session runs in which tile, for resume) is in `~/Library/Application Support/ClaudeBoss/state.json`. If it cannot be read as is, a `.bak` copy is kept next to it and the title bar says so. Hold Option while the app opens to start without resuming (safe mode).

## Costs

Everything runs on your own Claude Code login and plan. The leaderboard shows:

- The 5-hour and weekly limits with reset countdowns (from Claude Code's status line; your own status line still renders).
- Spend: Claude Code's per-session cost estimate (list price), for sessions Claude Boss launched today.
- Tokens per model and per team, from transcripts. Cache reads are excluded.
- **TREND** tab: estimated spend per day (30 or 90 days) or per hour (7 days), filterable by team, project and model, with weekly limit resets marked. Estimated from API list prices, so it can differ from SPEND. Built from your local transcripts into `usage-history.json` (nothing is sent anywhere).

Many teams plus a manager can use a plan's limits quickly. Pick cheaper models per team or run fewer.

## Troubleshooting

- **A tile sits on "trust this folder?"**: Claude Code asks this the first time it opens a folder. The tile turns red: click into it and answer, and the app re-sends the brief if Claude Code dropped it. Tick "Trust folders automatically" in SETTINGS to have the app answer yes for the manager and every team folder (never for blocked folders).
- **"Cannot read Tasks.md: ..." in the top bar**: the workspace `Tasks.md` is missing or unreadable, for example an iCloud folder not downloaded yet, or the folder was moved. Check the path in SETTINGS, and make sure the file is downloaded locally.
- **Wrong Claude account**: Claude Boss sessions always use the login in `~/.claude`, and Claude Boss Home sessions always use `~/.claude-personal`. An inherited `CLAUDE_CONFIG_DIR` (direnv, .zshrc) is overridden on purpose.
- **`claude` not found**: sessions start in a login zsh. Make sure `zsh -lc 'which claude'` works.
- **Test instances**: `BOSS_VAULT=<folder>` starts a separate test instance (see Developing). Its sessions are named `mgr-test` and `test-<team>`, so they don't clash with your real ones.
- **Where things live**:
  - Config: `~/Library/Application Support/ClaudeBoss/config.json`
  - App state: `~/Library/Application Support/ClaudeBoss/state.json` (test instance: `ClaudeBoss-test/`)
  - Tasks, rules, logs: your workspace folder
  - Colors and text size: the app's UserDefaults

## Developing

```sh
./scripts/bundle.sh   # builds "build/Claude Boss.app" (Command Line Tools are enough)
./scripts/test.sh     # BossCore unit tests only (swift-testing); does not compile the app
swift build           # debug build of the whole app, to check UI code compiles
./scripts/check-courier.sh  # opt-in: real claude (haiku) check that app messages never merge with a draft
```

- `Sources/BossCore`: pure logic, with tests in `Tests/BossCoreTests`.
- `Sources/ClaudeBoss`: AppKit, SwiftUI and SwiftTerm code.
- App messages reach a session through `Courier` (BossCore): an empty prompt box gets the line typed; a draft is put aside with Claude Code's own Ctrl+S stash and comes back after the line is sent; keys typed meanwhile are replayed. Rerun `check-courier.sh` after a Claude Code upgrade (it relies on ctrl+s = `chat:stash`); it uses a scratch dir and deletes its transcript.
- No Xcode means no SwiftUI macros (`@State`, `@Entry`, `#Preview`); use `@Observable` stores.
- Signing: `install.sh` sets up the "Claude Boss Dev" certificate on its first Terminal run (see Install); `./scripts/make-signing-cert.sh` does it by hand, or repairs it. `bundle.sh` signs with it. Without it, `bundle.sh` signs ad-hoc, every rebuild is a new app to macOS, and it asks for Screen Recording and microphone access again. After the first signed build, approve those once more (remove the old Claude Boss entries in System Settings > Privacy & Security if they linger); then they stick.

Environment overrides:

- `BOSS_VAULT=<folder>`: test instance. Workspace becomes `<folder>/AI/Claude Boss`, app state goes to `~/Library/Application Support/ClaudeBoss-test`, session names get a test prefix. A work test instance runs its sessions on its own account dir, `~/.claude-boss-test`, so it never writes your real `~/.claude`. Log in there once: `CLAUDE_CONFIG_DIR=~/.claude-boss-test claude`, then `/login`. Until then preflight stops with "not logged in".
- `BOSS_MANAGER_MODEL=<model>`: the manager's model (for example `haiku`). Default is your Claude Code default.

Never test against your real workspace. A fresh launch makes the manager spawn real teams, so point a scratch `Tasks.md` at harmless tasks only. For full isolation also set `CFFIXED_USER_HOME` (not `HOME`: Foundation ignores `HOME` for Application Support), so a test never reads your real `state.json`:

```sh
env -u BOSS_PORT -u BOSS_TOKEN -u BOSS_SESSION CFFIXED_USER_HOME=<scratch>/home BOSS_VAULT=<scratch>/vault BOSS_MANAGER_MODEL=haiku BOSS_BACKGROUND=1 \
  .build/debug/ClaudeBoss
```

Seed a scratch vault with synthetic Tasks.md and Rules.md only, never copies of your real ones or your logs: test sessions run with your real `$HOME`. A test instance also drops the email-watch module (no MAIL chip, no queue in the prompt), tells its sessions to leave your real automation, mail and connectors alone, and denies `~/.claude/automation` and every claude.ai connector in their session settings.

To test a bundled build, run `scripts/test-instance.sh <scratch dir>` (after `scripts/bundle.sh`). It copies the bundle under its own bundle id and starts it with a scratch home and vault and a haiku manager. `CFFIXED_USER_HOME` does not move UserDefaults, so under the real id a test instance would share your palette, window frame and widths, and a quit sent to Claude Boss would reach it. The app refuses BOSS_VAULT under the shipping ids.

**Test instances run in the background.** `test-instance.sh` sets `BOSS_BACKGROUND=1`: the app never activates, opens its window behind every other app, and never comes forward (not for ask-run, a second copy or an update relaunch). Every team drives it without focus, so your front app keeps the keyboard:
- Screenshots: `swift scripts/test-drive.swift shot <pid> out.png` (`screencapture -l <window id>`, works behind other windows). SwiftTerm stops drawing while the window is occluded or the screen is locked, so **terminal areas can come out blank**: always read terminal text with `/api/peek`. Chrome, tiles and sheets render correctly. Anything keyed to `occlusionState` (terminal drawing, the mascots) acts as if the window were hidden.
- Typing into a terminal: `POST /api/action {"action":"type","name":"<session>","text":"..."}` writes to that session's pty (test instances only; add `\r` for Return). Check it with `/api/peek`.
- The API answers only processes in the test manager's tree. One way: an async `SessionStart` hook in `<scratch>/projects/.claude/settings.json` (the manager's folder) that runs a loop executing scripts you drop in a queue folder; scripts see `BOSS_PORT` and `BOSS_CURLRC` (`curl -s -K "$BOSS_CURLRC" http://127.0.0.1:$BOSS_PORT/api/peek -d '{"name":"mgr-test"}'`).
- Keys into a non-terminal field: `swift scripts/test-drive.swift type|key <pid> ...` posts events to the pid only. **Unverified**: never seen arriving (tried with the screen locked, which drops them; a never-activated app may also have no key window). Prefer the pty route; confirm with a screenshot.
- Mouse: `swift scripts/test-drive.swift frame|click|drag <pid> ...` prints the window bounds, clicks (`n` for a double-click) or drags at points from the window's top-left. Needs Accessibility for the terminal (event posting). Test the title-bar double-click with `defaults write com.peterv.claudeboss.test AppleActionOnDoubleClick Minimize|None` (the test bundle's own domain, never `-g`).
- Focus check: `swift scripts/test-drive.swift check <pid>` prints `isActive` (must be false) and the window's place in the on-screen order (must be behind other apps). A background instance has no Dock icon (accessory app) and keeps its windows one level below normal, so opening sheets cannot raise it above your windows.
- Never use System Events keystrokes, `click`, `frontmost` or `activate` on a test instance: they act on whatever app is in front.

The app refuses to start with BOSS_PORT / BOSS_TOKEN in its environment (a boss CLI call is `ClaudeBoss cli <command>`; from inside a Claude Boss session, unset them as above), and from `.build/` without both BOSS_VAULT and CFFIXED_USER_HOME. Never run a test instance from `build/` while your real app runs from there. A fresh scratch home shows the first-run SETUP sheet. To skip it, put a `config.json` in `<scratch>/home/Library/Application Support/ClaudeBoss-test/`, e.g. `{"name":"Test","workspace":"<scratch>/vault","projectsDir":"<scratch>/projects","autoTrust":false,"gcloud":false}` (a `state.json` alone no longer skips it).

Child `claude` sessions write transcripts into `~/.claude-boss-test/projects`, never your real `~/.claude`; delete them there after testing if you like.

Design decisions and their reasons are in [DECISIONS.md](DECISIONS.md).
