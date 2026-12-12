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
- With the GitHub CLI, `gh repo clone Peter-s-apps-and-services/claude-boss` works too. Prefer the SSH URL (or run `gh auth setup-git` before an https clone): UPDATE needs git to fetch without a password prompt.
- Optional: Obsidian. The workspace is plain Markdown, so any folder works.

## Install

```sh
git clone https://github.com/Peter-s-apps-and-services/claude-boss.git claude-boss   # or git@github.com:Peter-s-apps-and-services/claude-boss.git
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
# 2b. Pre-push gate module: unsets core.hooksPath where it points to the gate and deletes ~/.claude/automation/prepush-gate.
modules/prepush-gate/uninstall.sh --purge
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

Modules are opt-in extras in `modules/<name>/` that install outside the app. Today: `email-watch` and `prepush-gate`.

**email-watch.** A launchd job (`com.claudeboss.emailwatch`, every 10 min) runs `claude -p --model haiku` read-only against your Claude Gmail connector (enable the claude.ai Gmail connector on the account `claude` uses). New actionable inbox threads are appended to `~/.claude/automation/email-watch/queue.jsonl`. When Claude Boss is down, the day is closed or AFK is on, it pushes to your own ntfy topic (optional). Cost is about $0.006-0.011 per run, about $1/day.

- **Install:** `modules/email-watch/install.sh`. It asks for your Gmail address, your name and an optional ntfy topic, or takes `--email`, `--name`, `--ntfy` and `--yes`. Settings go to `~/.claude/automation/email-watch/config.env`, which a later install never overwrites. Running it again is safe. It replaces an older `com.peterv.emailwatch` job and keeps its state; such a pre-module install has no `.module-version`, so run `install.sh` once by hand (UPDATE only refreshes installed modules).
- **Uninstall:** `modules/email-watch/uninstall.sh` stops the job and removes the plist but keeps state; `--purge` deletes the folder.
- **Update:** `scripts/install.sh` (so also UPDATE) re-runs an installed module's installer whenever `modules/<name>/VERSION` differs from the installed `.module-version`. It never touches `config.env`.
- **Manager:** when installed, the app itself pins each new `queue.jsonl` line under NEEDS YOU (checked every 15 s with the MAIL chip) and keeps `acked.txt` at the number of lines pinned; the manager only acts on the answers, so it needs no Monitor. Its own count lives in state.json (`queuePinned`). Each pin starts with `[mail n]` (its line number); `boss ask --later <n>` pins a line answered Later again, while `--from-queue <n>` never pins a line the app already pinned. Email pins stop at 15 open questions (the last 5 of the 20 stay free for the manager and teams); new emails wait (an "Email not pinned" notice naming how many wait, shown again only when that number changes) until one is cleared. Queue fields are untrusted email text.
- **Archived in Gmail:** a mail pin closes by itself once you archive its thread in Gmail. The app writes the open mail pins' thread ids to `pinned.txt`; after each clean run the job fetches only those threads with `get_thread` (METADATA_ONLY: labels and dates, no subject or body; one extra Haiku call, only while mail pins are open) and writes `labels.txt`. A pin closes when its thread came back with no `INBOX` label on any message, and the manager hears `[BOSS] Q<id> closed: archived in Gmail`. A failed fetch, a missing thread or a `labels.txt` older than 30 minutes closes nothing.
- **MAIL indicator:** appears in the title bar when the module is installed (see Daily use).

**prepush-gate.** A git pre-push hook that runs [gitleaks](https://github.com/gitleaks/gitleaks) on the commits you are about to push (those no remote has yet) and on your uncommitted and untracked files (not gitignored ones), and blocks the push when it finds a secret. It uses a repo's own `.gitleaks.toml` and `.gitleaksignore`. Without gitleaks (`brew install gitleaks`) it warns and lets the push through; an internal error also lets it through. Only a finding blocks.

- **Install:** `modules/prepush-gate/install.sh` copies it to `~/.claude/automation/prepush-gate` and sets `core.hooksPath` in your global git config, or with `--gitconfig <file>` in that file (for example one your `~/.gitconfig` includes only for some folders). It never replaces a `core.hooksPath` that is already set to something else, and never touches a folder there it did not create. Each repo's own `.git/hooks` keep running first.
- **Bypass once:** `GATE_SKIP=1 git push` or `git push --no-verify`.
- **Limits:** a repo with its own `core.hooksPath` (husky etc.) wins, so the gate doesn't run there. Only client-side hooks are chained to a repo's own `.git/hooks`; server-side ones and `reference-transaction` / `post-index-change` don't run while the gate is on. Needs gitleaks 8.19 or later. The `pre-commit` framework refuses to `install` while `core.hooksPath` is set.
- **Uninstall:** `modules/prepush-gate/uninstall.sh` unsets `core.hooksPath` only where it points to the gate; `--purge` deletes the folder. Updates work as for email-watch; if you unset `core.hooksPath` by hand, an update leaves the gate off.

## Starter kit

Optional setup steps for a new user, plus a few generic skills, shipped in `starter/` (copied into the app by `scripts/bundle.sh`).

- **Starter tasks** are `Tasks.md` lines titled `Starter: ...` with no team: write your first real task (first, so day one is not an empty board), refine your Rules, set up a Taste folder, connect Gmail, connect Slack, send files to Slack, install /log, connect Google Calendar, add recommended team rules. The manager runs them itself in its chat (never as a team), following `starter/guides/<slug>.md`, and offers one a day at START: do, skip (`[-]`) or change. To run one now, click it in the task list (the NEEDS YOU window's TASKS tab) and press **ASK MGR TO DO THIS NOW**. Home leaves out the two Slack tasks.
- **Getting them:** tick "add starter tasks" (marked RECOMMENDED, right under the folders) in first-run setup (an existing `Tasks.md` is never overwritten), or tell the manager "add the starter tasks" (`boss starter add-tasks`: appends only titles that are missing, so an existing user gets only the new ones).
- **Recommended team rules** (`starter/guides/team-rules.md`): the manager shows a short list of working rules and appends only the ones you pick to `Rules.md` (creating it if needed): a skill map per step in every brief, a skill review at the end of every task, disable unused skills instead of deleting them, a one-line language choice in every plan, ticking review lines a done task no longer needs, and the smallest change that works. Rules the manager and team prompts already carry (plan with the `boss:plan` skill, follow the skill map, goal tags) are not repeated.
- **Skills:** `log`, `readable-text`, `give-it-your-best`, `slack-send-file`, `inbox-triage` + `email-archive` and `pull-all`, in `starter/skills/`. A skill that loads others lists them in its `REQUIRES` file; installing it says which of those are not installed yet, and the manager offers them. The manager installs one only after you say yes (`boss starter install <name>`) into `~/.claude/skills` (Home: `~/.claude-personal/skills`; a test instance: `<support dir>/test-skills`; `BOSS_SKILLS_DIR` overrides). It never overwrites a skill you own or edited. An installed copy records its version and checksum in `.boss-version`; when a newer version ships, `boss starter` says "update available" and the manager offers it once, only if your copy is unchanged. User settings (log-skill.conf, the Slack token, inbox rules) live in the config dir, outside the skill folder.
- **Boss's own skills (the `boss` plugin)** ship in `plugin/boss/` and are always on in every Boss session, manager and teams (the app passes `--plugin-dir <app>/Contents/Resources/plugin/boss`): `boss:plan` (a checklist plan with a skill map and language choice), `boss:review-page` + `boss:mockup`, `boss:explainer` and `boss:design-qa` (HTML pages for you to review: options side by side, sourced reports, screenshot QA), `boss:context-cost` (what a skill or CLAUDE.md costs in context) and `boss:trigger-test` (does a skill's description trigger). Nothing is installed: your normal Claude sessions never see them, and an app UPDATE updates them. Some use the starter skill `readable-text` (their `REQUIRES` file); `boss starter` lists it under `pluginUses` and the manager offers it.
- **Moved out of the starter (0.13.46):** 0.13.44 offered these 7 as starter skills for `~/.claude/skills`. The starter no longer offers them. A copy installed then and left unchanged (its `.boss-version` checksum still matches) is hidden inside Boss sessions (`skillOverrides` "off" in the per-session settings), so only `boss:*` is listed there; your normal Claude keeps it, and nothing is moved or deleted. An edited copy, or your own skill with the same name, is never touched: inside Boss both are listed, and `boss starter` says so. To hide any global skill inside Boss only, list its name in **SETTINGS > HIDE SKILLS IN BOSS** (saved as `hiddenSkills` in `config.json`; applies to sessions started after SAVE).
- **`boss idle-watch`** prints `IDLE>2m: <team>` once per idle stretch; run it as a Monitor. It ships with the app, so there is nothing to install.
- **Contributor skills** for developing Claude Boss itself (`boss-test-instance`, `boss-release`) live in the repo's `.claude/skills/`, not in the starter kit: Claude Code picks them up in a clone.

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

**Task IDs.** Claude Boss ends every task line with a permanent ID, ` ^t` plus 4 letters or digits, for example `- [ ] Title | team | /dir ^tk7q2`. It is an Obsidian block ID, so reading view hides it. Lines without one get one when the app next reads `Tasks.md`. The app re-reads the file just before writing and skips the write if the file changed in between (the next read retries). The ID stays with the task through reordering, renames and status changes. A copy-pasted line gets a fresh ID, and a line whose token was deleted gets its old ID back when the title still matches. A file with Windows (CRLF) line endings gets no IDs; use positions there. `--task`, the RESUME, ANSWER and STARTER messages, the REVIEW and ANSWER sheets and log question headings all use the ID. `--task <n>` with a plain number still works and means the task's position (first task = 1). Questions pinned by position before 0.13.37 are moved to the ID once, by title.

**Task detail and START.** Clicking a task whose team has no log yet (or that has no team) opens its details instead of an empty log: the full title, status, team, project dir, notes (text after ` - ` in the dir field), what it waits on, the pinned questions linked to it, and the `Goals.md` goal it serves (when the line says `goal <n>` and `Goals.md` next to `Tasks.md` has an item `<n>.`). A todo task, or a running one with no team name, gets **START**, which types `[BOSS] START task <id>: <title>` into the manager; it names a team, writes the brief and spawns it. Starter tasks keep ASK MGR TO DO THIS NOW and `[?]` tasks keep RESUME / ANSWER. A task with a log opens the log as before.

A `[?]` line can name what it waits on in a 4th field: `- [?] Title | team | /dir | waiting: <your name> - decide who owns the fix` (who is you, a person or a team). The row shows it on a second line; **RESUME** asks the manager to re-check and restart the task (the buttons then read SENT TO MGR… or QUEUED — MGR IS BUSY until the manager acts, max 2 min), **ANSWER…** opens a sheet with the question in large type and a box for your answer (Cmd+Enter sends it to the manager). Both are also in the task's log sheet. Write `<what>` as a direct question. For more context, the team log can carry a `## Question for <your name> (task <id>)` section, one per question (the latest one tagged with that task is shown, rendered as Markdown; an untagged one only when the team has no other `[?]` task); its `- [ ] <answer>` lines become quick-answer buttons. A task waiting on someone else offers RESUME instead of a text box.

When the manager needs you it runs `boss ask --question "<question>" [--options "a|b|c"] [--task <id>]`. The question is pinned in the **NEEDS YOU window**. The **NEEDS YOU n** button at the right of the EDIT RULES row, under the manager terminal, opens it. The button counts the cards that need you now and is red while that number is above 0. It leaves out cards in LATER, cards waiting on others, and [?] tasks you parked yourself (their waiting text says "on hold", "holding", "talking to", "decide later", "reading … first", "finish reading" or "via dev-deploy"). A new pin turns the button red and joins the queue: it never opens the window and never replaces the card you are on. The manager column stays red while any question is open. Above the queue, a search box (⌘F) looks in each card's title, question, note and options, and chips narrow it to one team: ALL, one chip per team, MAIL for email pins and MGR for the manager's own pins. The lanes, the card on screen, UP NEXT, ↑↓ and the next card after S, L or SEND all stay inside the filter; the button's count never filters.

The window has three tabs: NEEDS YOU, TASKS (the task list, with its filters and REVIEW) and SAVED. NEEDS YOU makes one card per task, holding its pinned questions, its unreviewed documents and its [?] line (a pin with no task is its own card). Each card has one kind, its strongest need: MAIL (an email pin), DECIDE (a pinned question), BLOCKED (a [?] task on you with no pin) or REVIEW (only documents).

The window shows one card at a time, large: the question, its options numbered, an answer box and the buttons. The queue sits beside it (UP NEXT; below it when the window is narrower than 800 pt), in lanes: ANSWER NOW, MAIL, ASKS YOU, TO READ, LATER, ON HOLD and WAITING ON OTHERS. Click a row to put that card on screen.

Keys in the window:
- **1-9** pick an option.
- **Return** sends it (SEND). On a [?] card it is ANSWER, which opens the ANSWER… sheet when nothing is typed. On a document card it is OPEN DOC, which opens the REVIEW sheet.
- **S** skips: the card goes to the end of its lane.
- **L** snoozes the card (LATER) until the next 09:00, or until something new lands on it: a new pinned question, a new review line, or its task turning [?] on you. On a LATER card, L brings it back to now.
- **O** opens the card popup.
- **R** resumes a [?] task.
- **X** ticks the card's first open document as reviewed.
- **↑↓** move through the queue.
- **Esc** takes the keys back from the answer box.

The card popup shows every pinned question with its option cards, a text box and its own SEND, which answers exactly that question and leaves the card's other questions open. It also has SHEET (the full answer sheet), REVIEW n DOCS…, OPEN LOG, and RESUME / ANSWER… on a [?] card. LATER and BACK TO NOW are there too. CLOSE or Esc closes it. Sheets opened from the window show on the window.

Snoozes are kept in state.json (`snoozed`), so they survive a relaunch. Each option is a large card; `--options "Ship now::tests pass, release today|Wait"` adds a short explanation under a card's label (only the label goes into the answer box). Log questions take the same `- [ ] <answer>::<why>` form. SEND types `[BOSS] ANSWER Q<id> ("<question>", task <task id>): <text>` to the manager and unpins the question. The question rides along because it can outlive the manager that asked it. Open questions are kept in state.json, so they survive a relaunch.

With the email-watch module, the app pins each new line of its queue.jsonl itself (`boss ask --from-queue <n>` still pins line n by hand). It reads the email fields itself, so no email text passes through a shell. `boss ask --list` prints the open questions as JSON (id, question, options, task ID and team), so a fresh manager at START DAY sees what is still pinned and its ids. `boss ask --done <id>` lets the manager clear one, and answering a [?] task also clears the questions linked to it with `--task`. Answering a team's NEEDS-HUMAN in its tile closes only the pin whose question carries that NEEDS-HUMAN text (`--team`/`--task` pins for that team; its whole text or its first line, case and punctuation ignored, at least 12 letters), so the manager starts a relayed question with the team's exact words; the team's other pins stay open. A task set done or cancelled (from any other status) closes its linked pins (the manager hears `Q<id> closed: unanswered, ...`; a pin linked by `--team` alone closes only when the finished task was `[/]` or `[?]` and no other task on that team is); a `[?]` task going back to `[/]` or `[ ]` keeps them. `boss task --status` prints the linked pins it closes or keeps under `questions`.

**Follow-up questions.** If you answer a pinned question with a question of your own (your reply ends in `?`), the ANSWER line tells the manager it is a follow-up. The manager answers you and pins the question again with `boss ask --question "<question>" --followup <old id> --note "<its answer>"` (other `boss ask` flags as usual). The new pin's sheet then shows, above the question, **YOU ASKED** (your reply to the old one) and **ANSWER** (the note, as markdown, with a COPY row per link), so the answer is never only in the chat. The app keeps your last 20 replies in state.json (`askReplies`) for this; an older or unknown id still pins, with the answer only. `--followup` needs `--note`, and both need `--question`. `--note` alone on a new question adds context: the sheet shows it under **NOTE** above the question.

**Answers.** When you ask the manager something factual in chat ("what is the live demo URL?"), it also runs `boss answer --question "<your question>" --text "<markdown answer>" [--task <id>]`. The answer is kept (in state.json, across relaunches) in the NEEDS YOU window's **SAVED** tab until you dismiss it; there is no limit. Open it with the **SAVED n** button beside NEEDS YOU, Day > Saved Answers or ⇧⌘K. The tab lists one line per answer by day (PINNED first) with the answer you click in full beside it: markdown, every web link with a COPY button, COPY ANSWER, PIN and DISMISS. Drag the line between them to give the list more room. Search (⌘F) looks in questions and answers; the chips show ALL, PINNED, or one task's answers. Tick the box on a row, ⌘-click or ⇧-click to check several (⌘A checks everything listed), then PIN or DISMISS them at once; UNDO (⌘Z) brings a dismiss back. Keys: ↑↓ move, P pin, ⌫ dismiss, Esc uncheck. Asking the same question again replaces the old answer (keeping its pin). The manager can run `boss answer --find <words>` to look one up (`--list` prints them all) and `boss answer --done <id>` to retire a stale one.

**Documents to review.** A team lists what you should look at under `## For <your name> to review` in its log, one `- [ ] /absolute/path — short note` per item (files or folders; several such sections are fine). The row shows a red **REVIEW n** chip, and the **REVIEW** filter in the NEEDS YOU window's TASKS tab lists every task with unreviewed items. The chip (or REVIEW in the log sheet) opens a list with thumbnails; click an item to open it: Markdown and text files (`.md`, `.markdown`, `.txt`) render inside the app (GFM pipe tables included, mermaid shows as a code box) with OPEN IN APP and MARK REVIEWED, anything else opens in its default app (folders open in Finder), **OPEN ALL** opens the unreviewed ones, and the checkbox marks one `[x]` in the log. To take items out of REVIEW without reviewing them, tick the select box at the left of one or more waiting rows (or SELECT ALL WAITING) and press **SKIP n**: each line becomes `- [-]` in the log, so it no longer counts in the chip or tab and is told apart from reviewed `[x]`. Skipped rows sit at the bottom of the list, dimmed, with **UNSKIP** to put `- [ ]` back. The manager can do the same with `boss review`. Only items that open count and are listed: existing paths inside your home folder (symlinks are resolved first) that are not scripts, apps or other executables. Anything else (missing, /private/tmp, executables) sits in a collapsed NOT REVIEWABLE footer, and executables there are revealed in Finder instead of run. Teams list only what you must see or decide (a final report, proof screenshots, a document you will send, a choice): at most 3 items, never scripts, sources, drafts or raw output, and a line is ticked `[x]` once acted on. A done `[x]` task keeps its unticked items in the chip and tab (ticked ones are gone); a cancelled `[-]` task's items stop counting unless the line says "(needs <your name>)".

Team and folder are optional for a todo; the manager fills them in, or marks the task `[?]` and asks you rather than inventing a project. Malformed lines show in red, never silently dropped. `Rules.md` holds standing rules the manager reads at every START.

## Daily use

**Controls (bottom of the right column)**

- **START**: starts the day with a **fresh** manager session every time, so its context window (and cost) stays small. A running manager is ended first (asks only if it is mid-reply); teams keep running. The new manager reads the tail of its own log, `Tasks.md` and `Rules.md`, picks up the teams via `boss list` and spawns teams for the top tasks. Before spawning, it runs a read-only login check (bundled `login-check.py`, python3 stdlib, never prints a token): one line each for gcloud, application-default credentials and the MCP connectors (Gmail, Slack, Atlassian, Calendar), saying how long ago an expired one ran out. If any gcloud login expired, ONE interactive `boss ask-run` popup renews them all; connectors that need a login are named in the plan. Run it yourself with `python3 -I login-check.py`.
- **FINISH**: every team writes a handoff to its log and reports to the manager, which closes the day. Then the manager runs a daily self-review: a small Python helper (stdlib only, bundled as `daily-review.py`) digests that day's Claude Code sessions of this account and the team logs (repeated commands, files edited 3+ times, permission blocks, expired logins, your corrections, skill-review notes). The manager writes `## Daily review YYYY-MM-DD` to its log and adds the fixes to `Tasks.md` as todo lines ending "(from daily review)"; the next START plan names them. Run it yourself with `python3 -I daily-review.py --logs <Logs folder> [--date YYYY-MM-DD]`. The next launch starts fresh. Without FINISH (crash or plain quit), the next launch resumes every tile where it was.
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

- The title bar is always two lines, so every tile lines up: number and name (a long name shrinks, then is cut with …), then plan chip, model, agents, state and buttons. On the narrowest tiles the chip moves up next to the name.
- A tile turns **red** only when you are actually needed:
  - A permission request, with **APPROVE**, **DENY** and **ALWAYS** buttons (ALWAYS adds Claude Code's suggested rule).
    **READ** opens the whole request at reading size, with the same buttons. An AskUserQuestion shows its options as buttons: a click answers it (no terminal selector), and the manager's is also pinned under NEEDS YOU.
  - A team ending its turn with `NEEDS-HUMAN: <question>`. The tile shows **NEEDS YOU** with **YES**, **NO** and **REPLY...**; your answer is typed into that team's terminal.
  - A session stuck at startup, or crashed (click resume).
- **Plan progress** (per tile): a team's `## Plan` checklist in its log (`- [ ]` / `- [x]`; the last such section counts) shows as a done/total chip in the title that fills as items are ticked. The line under the title shows the current step instead of the path. Hover the title for the checklist; an expanded tile shows it on the right. No plan, no chip. `boss list` has `planDone`, `planTotal`, `currentStep`.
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
boss ask --question "<q>" [--options "a|b"] [--task <id>] [--team <name>] [--note "<context>"] [--followup <id> --note "<answer>"]
boss task <id> [--status <s>] [--title ..] [--team ..] [--dir ..] [--waiting "<who> - <what>"] [--note ..] [--add-note ..]
boss task add --title "<title>" [same flags] [--top]
boss review list | skip <id|path>... | unskip <id|path>...
boss plan-check <team | log path>
boss log <team> "<line>"
```

`boss task` edits one `Tasks.md` line by its `^tXXXX` ID (or adds one, after the last task or first with `--top`) and prints the resulting line. `""` clears team, dir, waiting or note; `--note` replaces the ` - <note>` after the dir and `--add-note` appends to it. A [?] line must have a waiting field; moving a task off [?] drops it unless `--waiting` is given. A value with `|`, a line break or a `^t....` token is refused and nothing is written. Fields not edited stay as they were and the ID stays last. The write happens in place on the current file, so a team appending at the same moment is not lost.

`boss review list` prints the items in your REVIEW (what the chips count: reviewable, unticked, cancelled tasks only with "(needs <your name>)") plus the skipped ones, as JSON with an `id` like `tk7q2.42.k3x9` (the task's ID, the item's line in the log and a 4-character tag of its path, so an id never lands on another item if the log moved under it; any task ID of the same team works). `boss review skip <id|path>...` sets each line to `- [-]` and `boss review unskip <id|path>...` sets it back to `- [ ]`; a path must match exactly one item. If any ref does not resolve, nothing is written; a log that changed under the write is reported per id (HTTP 409) and the others still go through.

`boss plan-check <team | log path>` is the boss-release gate: it reads the team's log with the same parser as the tile's plan chip and prints `OK` only when every review item (independent review, code-review, fresh review, fresh agent or fresh reviewer; not the boss-release step) in the last `## Plan` is `[x]`, else `REFUSE` and the open items (exit 1). A team name resolves to `Logs/<prefix><team>.md` (the `home-`/`test-` prefix comes from `BOSS_TEAM_PREFIX`, which the app sets for every session; a session started without it gets exit 2 and should pass the log path). A newer checklist under a lookalike heading (`### Plan`, `## Plan: B`) is a `REFUSE`; any session may run it.

`boss log <team> "<line>"` appends `- HH:MM <line>` to `Logs/<prefix><team>.md`, under a `## YYYY-MM-DD` heading it adds when the log's last `##` heading is not today's, so a line never lands inside `## Plan` or `## For <your name> to review`. Line breaks become spaces. Like `plan-check` it needs no manager token, so any session may run it; it refuses a name with anything but letters, digits, `-`, `_`, `.` (or a leading `.`), a log that is a symlink, and a path outside `BOSS_LOGS`, and creates a missing log.

Apart from `plan-check` and `log`, `boss` is the app binary itself and works only inside the manager session. Teams talk to the manager and to each other with Claude Code's SendMessage. `boss ask-run` is how the manager gets you to run a shell command: a popup centered over the window shows the reason and the exact command (full, scrollable) with RUN / COPY / CANCEL, and nothing runs without a click. RUN executes it with `/bin/zsh -lc` in your own environment (no Claude, 5 minute timeout); `--interactive` opens a plain Terminal window instead (browser logins, prompts; opened from a private `.command` file, no AppleScript) and reports only the exit code, waiting up to 60 minutes for the command to finish (after that the manager gets exit -1 with "no exit code after 60 min"; Ctrl-C or closing the window reports exit 130 at once); the window stays open afterwards. A popup that arrives while another sheet is open waits until that sheet closes; the window comes to front and the Dock icon bounces. While AFK is on, popups are held (the title shows RUN WAITING) and appear, with the window raised, when AFK goes off. The result is typed into the manager's terminal as one line, `[BOSS] RUN RESULT <id>: exit N — <output>` (tail of the last ~4 KB, lines joined with ⏎, secret-looking strings masked), or `[BOSS] RUN CANCELLED <id>`. Teams cannot call it: the app accepts `boss` commands only from processes under the manager session.

Each team keeps a work log and end-of-day handoff in `<workspace>/Logs/<team>.md`.

**Auto-recover.** A team tile that sits idle for 10 minutes while its Tasks.md task is still `[/]`, and that is not waiting on you (no question, permission, dialog, held message or running subagent), gets one `[BOSS] NUDGE`. If the nudge gets no answer at all within 5 minutes, the app restarts the tile in the same slot from its log (once per team and task per app run) and tells the manager what the tile showed. A team that answered the nudge but stays idle is never restarted: the manager is told instead. Nothing happens after FINISH, on a closed day or during RESTART. A tile stuck mid-turn (spinner, no hook and no transcript write for 5 minutes, or 30 while a tool call is still open) then goes through the same ladder: nudged 10 minutes later (15 or 40 minutes after it went quiet), restarted 5 minutes after that if nothing answers; a transcript write counts as an answer. A single tool call quiet for more than about 45 minutes is restarted too. Switch it off in SETTINGS ("Auto-recover stuck teams"). An AUTO-RECOVER line still queued when the manager relaunches is typed into the new manager, if that team still runs.

**Live design preview.** While the app runs, `~/Downloads/claude-review` is served read-only at `http://127.0.0.1:47555/<team>/` (127.0.0.1 only; a page can read only its own team's folder). `http://127.0.0.1:47555/` lists every page there, newest first, with its folder, last change and the Tasks.md task of that team and its status, plus a filter and a toggle that hides pages of done or cancelled tasks; it is built on each load and answers only a top-level browser load, so a review page cannot read it. Teams save HTML designs there and send the URL once. Open it once in your browser: every time the team saves, that same tab reloads itself in place, so no new tab opens. A folder without `index.html` shows a list of its files. If its port is taken, the preview stays off and retries every 10 seconds; the rest of the app works as usual. A test instance uses port 47556. Claude Boss Home uses its own port, 47557 (its test instance 47558), so both apps can run at once. A test instance started by `scripts/test-instance.sh` uses its own free port (printed at launch).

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

- **Something broke and you want to report it (testers)**: Help > Send Diagnostics… (or in Terminal: `"/Applications/Claude Boss.app/Contents/MacOS/ClaudeBoss" cli diag export`) writes one zip to `~/Downloads`. It holds versions, the app log with team names replaced by team-1, team-2..., settings flags and crash reports; no task titles, terminal text, paths or tokens. Nothing is uploaded: send the zip by hand. See [SUPPORT.md](SUPPORT.md).
- **A tile sits on "trust this folder?"**: Claude Code asks this the first time it opens a folder. The tile turns red: click into it and answer, and the app re-sends the brief if Claude Code dropped it. Tick "Trust folders automatically" in SETTINGS to have the app answer yes for the manager and every team folder (never for blocked folders).
- **"Cannot read Tasks.md: ..." in the top bar**: the workspace `Tasks.md` is missing or unreadable, for example an iCloud folder not downloaded yet, or the folder was moved. Check the path in SETTINGS, and make sure the file is downloaded locally.
- **Wrong Claude account**: Claude Boss sessions always use the login in `~/.claude`, and Claude Boss Home sessions always use `~/.claude-personal`. An inherited `CLAUDE_CONFIG_DIR` (direnv, .zshrc) is overridden on purpose.
- **`claude` not found**: sessions start in a login zsh. Make sure `zsh -lc 'which claude'` works.
- **Test instances**: `BOSS_VAULT=<folder>` starts a separate test instance (see Developing). Its sessions are named `mgr-test` (`mgr-test-<id>` from `scripts/test-instance.sh`, `<id>` = `$BOSS_TEST_ID` or a checksum of the scratch path, so parallel instances don't share a manager) and `test-<team>` (`test-<tag>-<team>` from the script, `<tag>` = 4 characters from the id, so team names there fit in 14 characters; the script also picks a free preview port), so they don't clash with your real ones or each other.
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

To test a bundled build, run `scripts/test-instance.sh [--seed] <scratch dir>` (after `scripts/bundle.sh`); `--seed` writes a synthetic vault and config.json (`--seed-skills` also seeds synthetic skills in every SKILLS-sheet state into `~/.claude-boss-test`, work bundle only, one instance at a time, put back by `--stop`), and `scripts/test-instance.sh --stop <scratch dir>` quits the instance and deletes the scratch dir (only one the script created). It copies the bundle under its own bundle id and starts it with a scratch home and vault and a haiku manager. `CFFIXED_USER_HOME` does not move UserDefaults, so under the real id a test instance would share your palette, window frame and widths, and a quit sent to Claude Boss would reach it. The app refuses BOSS_VAULT under the shipping ids.

**Test instances run in the background.** `test-instance.sh` sets `BOSS_BACKGROUND=1`: the app never activates, opens its window behind every other app, and never comes forward (not for ask-run, a second copy or an update relaunch). Every team drives it without focus, so your front app keeps the keyboard:
- Screenshots: `swift scripts/test-drive.swift shot <pid> out.png` (`screencapture -l <window id>`, works behind other windows). SwiftTerm stops drawing while the window is occluded or the screen is locked, so **terminal areas can come out blank**: always read terminal text with `/api/peek`. Chrome, tiles and sheets render correctly. Anything keyed to `occlusionState` (terminal drawing, the mascots) acts as if the window were hidden.
- Driving the UI without Accessibility (test instances only, off in your app): `swift scripts/test-drive.swift act <scratch> <action> [k=v ...]` drops a request in the test app's `drive/` folder and prints its JSON answer (`S=<scratch> scripts/act <action> ...` is the same, for zsh): `log task=<id>` (LOG, or TASK when there is no team log), `task-start task=<id>` (409 while the task's tile runs, like the hidden START), `review task=<id>` (REVIEW sheet), `review-pick line=<n>` (a row's select square, n = 1-based log line), `review-skip` (SKIP n), `review-unskip line=<n>`, `ask-pin question=<q> [options=a|b] [team=<name>] [task=<id>] [followup=<id> note=<text>]` (pins a question as `boss ask`), `ask id=<n> [text=<answer> [send=1]]` (opens its sheet; send=1 presses SEND, needs a live manager), `ask-send text=<answer>` (SEND on the open question), `needs-window open=1|0 [tab=needs|tasks|saved]` (the NEEDS YOU window), `needs-key key=<1-9|return|s|l|o|r|x|up|down|esc|p|delete|a|f|z> [cmd=1]` (NEEDS YOU or SAVED keys), `needs-filter [query=] [clear=1] [team=all|<team>] [focus=1]` (the NEEDS YOU tab's search and team chips; answers chips, listed, the card on screen, lanes and whether the search box has focus), `saved [open=1] [query=] [clear=1] [chip=all|pinned|task:<ref>] [pick=<id>] [check=<ids>|all|none] [pin=1] [dismiss=1] [undo=1] [list=<px>]` (the SAVED tab; answers its counts), `needs-type text=<answer>`, `needs-state` (the card on screen and the lanes), `hover tile=<name>` (plan popover), `click tile=<name>` (title click: pins the plan popover, or expands), `click target=done` (fold or unfold the done steps; the popover takes a few seconds to resize), `key key=esc` (Esc), `expand tile=<name>`, `collapse`, `width manager=<px>` (manager column width, live), `text size=<9...18>` (TEXT size), `permission tile=<name> [tool=ask]` (a real Bash permission card via manual mode, or an AskUserQuestion card), `click tile=<name> card=<label>` (a card button: APPROVE, DENY, ALWAYS, IN TERMINAL, READ, SEND or an option), `spawn team=<name> [dir= task= brief= model=]` (a test tile, haiku), `window width=<px>` (main window width), `scroll [to=top|bottom]` (scroll views in the open popover or sheet, else the window), `settings` (SETTINGS sheet), `close`, `peek name=<session>`, `type name=<session> text=<text>`, `update`, `update-click`, `update-apply`, `update-state`, `shot path=<abs.png>` (window plus open sheet and popover, rendered in-app). The same actions work through `/api/action`. `BOSS_TEST_UPDATE_REPO=<scratch clone>` lets a test instance run UPDATE against a scratch clone of a local `claude-boss.git`.
- Typing into a terminal: `POST /api/action {"action":"type","name":"<session>","text":"..."}` writes to that session's pty (test instances only; add `\r` for Return). Check it with `/api/peek`.
- The API answers only processes in the test manager's tree. One way: an async `SessionStart` hook in `<scratch>/projects/.claude/settings.json` (the manager's folder) that runs a loop executing scripts you drop in a queue folder; scripts see `BOSS_PORT` and `BOSS_CURLRC` (`curl -s -K "$BOSS_CURLRC" http://127.0.0.1:$BOSS_PORT/api/peek -d '{"name":"mgr-test-<id>"}'`).
- Keys into a non-terminal field: `swift scripts/test-drive.swift type|key <pid> ...` posts events to the pid only. **Unverified**: never seen arriving (tried with the screen locked, which drops them; a never-activated app may also have no key window). Prefer the pty route; confirm with a screenshot.
- Mouse: `swift scripts/test-drive.swift frame|click|drag <pid> ...` prints the window bounds, clicks (`n` for a double-click) or drags at points from the window's top-left. Needs Accessibility for the terminal (event posting). Test the title-bar double-click with `defaults write com.peterv.claudeboss.test AppleActionOnDoubleClick Minimize|None` (the test bundle's own domain, never `-g`).
- Focus check: `swift scripts/test-drive.swift check <pid>` prints `isActive` (must be false) and the window's place in the on-screen order (must be behind other apps). A background instance has no Dock icon (accessory app) and keeps its windows one level below normal, so opening sheets cannot raise it above your windows.
- Never use System Events keystrokes, `click`, `frontmost` or `activate` on a test instance: they act on whatever app is in front.

The app refuses to start with BOSS_PORT / BOSS_TOKEN in its environment (a boss CLI call is `ClaudeBoss cli <command>`; from inside a Claude Boss session, unset them as above), and from `.build/` without both BOSS_VAULT and CFFIXED_USER_HOME. Never run a test instance from `build/` while your real app runs from there. A fresh scratch home shows the first-run SETUP sheet. To skip it, put a `config.json` in `<scratch>/home/Library/Application Support/ClaudeBoss-test/`, e.g. `{"name":"Test","workspace":"<scratch>/vault","projectsDir":"<scratch>/projects","autoTrust":false,"gcloud":false}` (a `state.json` alone no longer skips it).

Child `claude` sessions write transcripts into `~/.claude-boss-test/projects`, never your real `~/.claude`; delete them there after testing if you like.

Design decisions and their reasons are in [DECISIONS.md](DECISIONS.md).
