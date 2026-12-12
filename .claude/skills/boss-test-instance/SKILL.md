---
name: boss-test-instance
description: Prove a Claude Boss UI change in a test instance.
---

# boss-test-instance

Proves a Claude Boss UI change in an isolated, background copy of the app. Everything runs from your
worktree (`../claude-boss-<topic>`), never the user's main checkout. Never touch their real app or vault.

## 1. Build
```sh
cd <worktree> && ./scripts/bundle.sh        # -> build/Claude Boss.app
```

## 2. Scratch dir (synthetic content only)
`S` = a dir under your session scratchpad, or `~/Downloads/claude-review/<team>/scratch`. Not a shared `/tmp` path. Pass a new or empty dir: the script marks it as its own, and only then seeds or deletes it.

Test sessions run with the user's real `$HOME`, so a copied rule or task acts on real things (a copied
rule once sent a test manager to the real email-watch queue). Never copy their Tasks.md, Rules.md or logs.
`scripts/test-instance.sh --seed "$S"` (step 3; `--seed` needs a checkout at 0.13.56 or later, before that
write the synthetic config.json, Tasks.md and Rules.md by hand) writes harmless synthetic files: Tasks.md (two tasks, team
`demo` in `$S/projects/demo`), Rules.md, `Logs/test-<tag>-demo.md` with a `## Plan`, and config.json (skips the
SETUP sheet). `--seed-skills "$S"` does that plus, for the SKILLS sheet, synthetic skills `bt-<tag>-*` in every state
(on, off, name-only, slash-only, hidden in Boss, a disabled plugin; synced: `anthropic-skills:pptx` off) in the test account `~/.claude-boss-test`;
`--stop` puts its settings.json and installed_plugins.json back. Work bundle only; one instance at a time (lock file there). Edit those files after seeding for other cases; never hand-write a shell function or `rm -rf` for setup.
Tasks.md line: `- [s] Title | team | dir | waiting: who - what` (status ` `,`/`,`?`,`x`,`-`; team, dir,
waiting optional; waiting only on `[?]`), optional ID ` ^t` + 4 of `[0-9a-z]` (the app adds one if missing).
Source of truth: `parseTasks` in `Sources/BossCore/Tasks.swift`. A team's log is `Logs/<session name>.md` (`test-<tag>-<team>`);
a `## Plan` checklist there drives the tile's plan chip and hover popover.

## 3. Launch
```sh
PID=$(BOSS_TEST_ID=<team> scripts/test-instance.sh --seed "$S")   # own test bundle id (see the script), CFFIXED_USER_HOME=$S/home,
                                       # BOSS_VAULT, haiku manager, BOSS_BACKGROUND=1; log in $S/app.log
```
It never takes focus. Never use System Events keystrokes, `click`, `activate` or `frontmost` on it:
they hit whatever app is in front (the user's).

The script prints to stderr the manager `mgr-test-<id>` (`<id>` = `$BOSS_TEST_ID`, lowercased, keeps [a-z0-9-],
24 chars; default a checksum of the scratch path), the tiles `test-<tag>-<team>` (`<tag>` = 4 chars from the id) and
the preview URL (its own free port, not 47556). Launch with `BOSS_TEST_ID=<team>` for a readable manager name.
Parallel instances share none of these. Team names in a tagged instance fit in **14 chars** (24 with the prefix):
a longer `boss spawn --name` fails with "invalid team name ... at most 14 chars for the team name".
With a bare `BOSS_VAULT=` launch (no script) the manager is plain `mgr-test`, tiles `test-<team>`, preview port 47556 (Home test instance: `homemgr-test`, `home-test-<team>`, 47558).

## 4. Drive
`swift scripts/test-drive.swift act <S> <action> [key=value ...]` writes a JSON request into
`<S>/home/Library/Application Support/ClaudeBoss-test/drive/` and prints the app's JSON reply; exit 1 on
`{"error":...}`. Test instances only (BOSS_VAULT). Shorter, and safe in zsh (which does not word-split a
`D="swift ... act $S"` variable): `export S=<S>`, then `scripts/act <action> [key=value ...]`; quote a value with spaces
(`"card=Blue, a long label"`). Keep proof shots outside `$S`: `--stop` deletes it.

| action | does |
|---|---|
| `log task=<t0001 \| position \| title>` | opens the task's LOG sheet (TASK detail sheet when it has no team log) |
| `review task=<...>` / `review-pick line=<n>` / `review-skip` / `review-unskip line=<n>` | REVIEW sheet: open it, toggle a row's select square (n = 1-based log line), SKIP n, UNSKIP |
| `ask-pin question=<q> [options=a\|b] [team=<name>] [task=<id>] [followup=<id> note=<text>]` / `ask id=<n> [text=<answer> [send=1]]` | pins a Q&A question as `boss ask` would (answers its id); opens its sheet, fills the answer, send=1 presses SEND (typed to the test manager; 409 when not sent) |
| `task-start task=<...>` | presses the TASK sheet's START (the test manager then spawns a real team: keep tasks harmless); 409 while the task's tile runs |
| `hover tile=<session name>` (test sessions carry a test prefix) | shows the tile title's plan popover (needs a `## Plan` in its log) |
| `click tile=<name>` | clicks the tile's title: pins the plan popover (or expands a tile without a plan) |
| `click tile=<name> card=<label>` | presses that button on the tile's first permission card, as a click: `APPROVE` / `ALWAYS` (Bash card), `IN TERMINAL` / `SEND` / an option label (ask card; one-choice option sends at once), `DENY`, `READ` (the READ sheet; the tile must be on screen, not behind an expanded one). Case-insensitive; an option named like a button ("Deny") wins; answers `{cards}` left; 404 for no card or no such button, 409 for SEND while a question has no pick |
| `click target=done` | folds / unfolds "✓ N done" in the open checklist (wait ~5 s before `shot`: the popover resizes late) |
| `key key=esc` | the main window's Esc (closes a pinned popover, collapses a tile) |
| `spawn team=<name> [dir=] [task=] [brief=] [model=]` | a test tile `test-<tag>-<name>` as `boss spawn` would make it, without the manager: dir defaults to `<projects>/<name>` (must exist and sit inside the scratch dir, else 400: pass `dir=`; `--seed` makes `projects/demo`), model haiku, brief "Only reply ok and wait.". Answers at once; 409 when it exists or the grid is full (15) |
| `expand tile=<name>` / `collapse` | expands / collapses a tile |
| `saved [open=1] [query=] [clear=1] [chip=all\|pinned\|task:<ref>] [pick=<id>] [check=<ids>\|all\|none] [pin=1] [dismiss=1] [undo=1] [list=<px>]` | the SAVED tab (open=1 as the SAVED button / ⇧⌘K); answers total, listed, checked, reader, undo, pinned. Shoot it with `shot window=needs`; seed answers by editing `answers` in state.json between a `kill -TERM` and a relaunch |
| `needs-filter [query=] [clear=1] [team=all\|<team>] [focus=1]` | the NEEDS YOU tab's search box and team chips (team = a chip label as `chips` lists it: a team, MAIL or MGR); answers chips, team, listed, total, hero, lanes, searchFocused |
| `sheet viewer=SKILLS\|RULES\|MCPS\|CHANGELOG [filter=all\|on\|off]` | opens that manager-column sheet (filter: SKILLS only) |
| `settings` | opens the SETTINGS sheet (then `shot`, `close`) |
| `diag` | Help > Send Diagnostics: writes the zip to `$S/home/Downloads` (then unzip it and check) |
| `close` | closes any open sheet |
| `shot path=<out.png>` | PNG of the window, including an open sheet and popover |
| `window width=<px>` | the main window's width (clamped to its 1100 minimum and the screen; not saved), e.g. to show a layout the minimum hides |
| `scroll [to=top\|bottom]` | scrolls every overflowing scroll view, nested ones too, in the open popover or sheet (else in the main window, incl. ask-card options) to its top or bottom; answers how many moved |
| `width manager=<px>` | sets the manager column width live (tiles take the rest); answers the clamped width and the window width. Saved clamped, in the test bundle's defaults (shared by parallel instances) |
| `permission tile=<name>` | a real Bash permission card: shift+tabs the tile until its footer reads "manual mode on" (auto mode never asks; stops on a bypass mode), then asks it to curl; a tile not expanded is expanded while the footer is read (a narrow tile cuts it), then put back. Card in ~30 s; Esc in the terminal (`type ... text=$'\e'`) clears it. The tile stays in manual mode. 409 while the tile has a card or any Bash permission call is still running (one at a time). The 200 comes before the card: no card after ~30 s means look at `peek` and `$S/app.log` ("drive permission: ..."); a user allow rule for curl also skips the card |
| `permission tile=<name> tool=ask` | an AskUserQuestion card (1 question, 4 options) at once: posts the PermissionRequest hook as that tile, since team briefs forbid the tool. Real card and answer path, no Claude Code selector behind it; after the answer the tile returns to its earlier state |
| `text size=<9...18>` | TEXT size, as the title bar's -/+ (saved in the test bundle's defaults) |
| `afk` | toggles AFK; answers `{afk, runs}` (runs = queued `boss ask-run` popups) |
| `peek name=<session>` | terminal text (shots show terminals blank) |
| `type name=<session> text=<text>` | types into a terminal; `\r` = Return, `$'\e[B'` = arrow down |
| `update` / `update-click` / `update-apply` / `update-state` | UPDATE sheet / title-bar click / sheet's UPDATE-RETRY / phase + log JSON |

UPDATE proof: launch with `BOSS_TEST_UPDATE_REPO=<S>/upd/repo`, a clone of
`git clone --bare <worktree> <S>/upd/claude-boss.git` (the remote must end in claude-boss.git). UPDATE only builds when `origin/main` has a newer
VERSION than the test build: before `update-apply`, commit a VERSION bump on the bare repo's `main` and have
`<S>/upd/repo` on `main` (its HEAD an ancestor of `origin/main`), or it ends "Already on the latest version."
or "Skipped the pull: the branch has diverged".

Older routes still work: `swift scripts/test-drive.swift shot <pid> out.png` (terminal areas can come out
blank: read text with `/api/peek`), and `/api/action {"action":"type",...}` + `/api/peek` for terminal text
(answer only processes in the test manager's tree; see README, Developing). Check focus with
`swift scripts/test-drive.swift check <pid>` (isActive must be false).

Look at every PNG you take (Read it) before calling it proof. For measured layout (heights, wrapping, fit), render at TEXT 12 and 18 (`text size=`), and at a narrow and a wide tile.

Folder trust: `test-instance.sh` pre-trusts `$S` in `~/.claude-boss-test/.claude.json`, so the manager and
teams under `$S` start without Claude Code's folder-trust prompt (`--no-pretrust` skips that, to test
the trust dialog itself). If one still shows it (dir outside `$S`, or no
account file yet), answer it: `act <S> type name=mgr-test-<id> text=$'\e[B'`, then `act <S> type name=mgr-test-<id> text='\r'`; check with `peek`.
A live tile to test on: `scripts/act spawn team=demo` (idle in ~30 s; more tiles: `spawn team=t1 dir=$S/projects/demo`, ...).

### Narrowest tile (~6 columns)
15 tiles (`for i in {1..14}; do scripts/act spawn team=t$i dir=$S/projects/demo; done` plus demo), the window as it opens
(already its 1100x640 minimum), `act <S> width manager=460`, `act <S> text size=12`. Both save into the test bundle's
shared defaults: note the old values and set them back at cleanup. A small tile's live screen is then ~6 rows: `peek` returns the
scrollback too, so text in `peek` may be gone from the live screen.
autoTrust on: `--seed` writes `autoTrust:false`, so `kill <pid>` (keeps `$S`), set `"autoTrust":true` in
`$S/home/Library/Application Support/ClaudeBoss-test/config.json`, rerun `scripts/test-instance.sh "$S"` without
`--seed`. App log lines (`auto-trusting ...`) are in `.../ClaudeBoss-test/logs/boss.log`, not `$S/app.log`.

### CLI checks (`bin/boss` from the manager tree)
`boss` only answers sessions in the manager's process tree. To check CLI output without Accessibility, set
`"autoTrust":true` in the scratch config.json and add an async SessionStart hook in
`$S/projects/.claude/settings.json` that runs the commands and writes their output to files:
```sh
mkdir -p "$S/projects/.claude"
cat > "$S/projects/.claude/settings.json" <<J
{"hooks":{"SessionStart":[{"hooks":[{"type":"command","async":true,
  "command":"boss starter > $S/out-starter.txt 2>&1; boss state > $S/out-state.txt 2>&1"}]}]}}
J
```
The test manager starts in `$S/projects`, so the hook runs once at launch; then read the `out-*.txt` files.
To queue a `boss ask-run` popup the same way, use the hook command `sleep 25; boss ask-run --cmd 'echo hi' --why test > $S/out-askrun.txt 2>&1` (the sleep lets the window come up first); check it with `act <S> afk` (`runs` counts queued popups; send `afk` twice to restore) or `shot`. Nothing drives RUN/CANCEL, and an `--interactive` RUN opens Terminal in front, so this proves only that the popup appears.

### Stuck tile (auto-recover)
Launch with `BOSS_RECOVER_SECONDS=<n>` before `scripts/test-instance.sh` (test instances only). It
shortens both auto-recover waits to n seconds: idle before the nudge, and the time to answer it. A silent
mid-turn tile counts as hung after n s (6n while a tool call is open), then runs the same ladder. With 30:
the `[BOSS] NUDGE` appears on the team tile after ~30 s idle, ~60 s silent mid-turn or ~210 s with a tool call
open; the manager's `[BOSS] AUTO-RECOVER` line (restart or tell-manager) comes another ~30 s later.
To make a tile stuck mid-turn:
- Long tool call: brief the demo team to run `python3 -c 'import time; time.sleep(590)'` in the foreground
  with an explicit Bash timeout of 600000 ms. Claude Code refuses a foreground `sleep N`, and a Bash call
  without a timeout is killed after 2 min, before 6n (180 s at n=30) is reached.
- Hard hang: `kill -STOP <pid>` on the team's `claude` process, `kill -CONT <pid>` to release it; always
  `-CONT` before cleanup. Find the pid by its working dir, never with a bare `pgrep claude` (that also lists
  the user's real sessions): `lsof -a -d cwd -c claude | grep "$S/projects/<team>"`. Never stop a claude
  process outside `$S`.
Watch the team tile and the manager with `peek`. See `checkRecover` in `Sources/ClaudeBoss/Store+Actions.swift`
and the README's Auto-recover paragraph for the real timings.

### Quit and relaunch (persistence)
For anything saved in state.json across a quit or UPDATE:
1. `kill -TERM <pid>`: the app catches it and takes the quit path (applicationWillTerminate -> persist()), so
   the teams stay saved; `$S` is kept. Wait until `pgrep -fl test.app/Contents/MacOS/ClaudeBoss` is empty.
2. Edit `$S/home/Library/Application Support/ClaudeBoss-test/state.json` (e.g. lines in `carried`, using the
   real tile name `test-<tag>-<team>`). Keep it valid JSON (`python3 -m json.tool` it).
3. Relaunch with `scripts/test-instance.sh "$S"` (same `BOSS_TEST_ID`), **without `--seed`**: `--seed` rewrites
   the scratch files. The same-day manager resumes; read what it got with `peek`.

## 5. Proof
Copy the screenshots to `~/Downloads/claude-review/<team>/` and list each path under
`## For <user> to review` in the team log. Never commit proof to git.

## 6. Cleanup (always, also on failure)
```sh
scripts/test-instance.sh --stop "$S"   # quits the instance, then deletes $S (only a dir the script created)
# Never `defaults delete` the test bundle id: parallel instances share it. Undo only keys you wrote.
```
Leave no test instance running (`pgrep -fl test.app/Contents/MacOS/ClaudeBoss`).
