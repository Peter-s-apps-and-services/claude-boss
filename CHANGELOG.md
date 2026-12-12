# Changelog

All notable changes to Claude Boss. Newest first.

## [Unreleased]

## [0.14.43] - 2026-12-07

### Added
- The NEEDS YOU tab gets the SAVED tab's search box (⌘F) and filter chips: search looks in each card's title, questions, notes and options; chips show ALL, one team, MAIL (email pins) or MGR (the manager's own pins). The lanes, the card on screen, UP NEXT, ↑↓ and S / L / SEND stay inside the filter.

## [0.14.42] - 2026-12-03

### Added
- A **SAVED n** button beside NEEDS YOU, and Day > Saved Answers (⇧⌘K), open the NEEDS YOU window straight on its SAVED tab. When the manager column is too narrow for both buttons beside the links, they get a line of their own, so NEEDS YOU stays readable.
- The SAVED tab is now a list and a reader: one line per answer, grouped by day (PINNED first), with the answer you click shown in full beside it (links with COPY, COPY ANSWER, PIN, DISMISS). Drag the line between them to give the list more room.
- Search (⌘F) looks in questions and answers; chips show ALL, PINNED or one task's answers.
- Check several answers (the box, ⌘-click, ⇧-click, ⌘A for all listed) and PIN or DISMISS them at once. UNDO (⌘Z) brings a dismiss back. Keys: ↑↓ move, P pin, ⌫ dismiss, Esc uncheck.
- `boss answer --find <words>` lets the manager look up a saved answer without reading them all.

### Changed
- Saved answers no longer stop at 50: they stay until you dismiss them, and the list stays quick with a thousand of them.

## [0.14.41] - 2026-12-03

### Changed
- The bottom TASKS / NEEDS YOU / SAVED panel is gone, so the manager terminal gets its height back. The NEEDS YOU button is always in the EDIT RULES row and opens the NEEDS YOU window, with the tabs NEEDS YOU, TASKS and SAVED. The SETTINGS toggle for the window is gone.
- In a narrow manager column the button shrinks to its number, and then the links take two lines, split between links.

### Removed
- WALK ALL (⇧⏎) and ANSWER ALL. The NEEDS YOU window's one-card-at-a-time queue replaces them.

### Fixed
- Sheets opened from the NEEDS YOU window (the card popup, ANSWER, LOG, REVIEW) fit inside it, even at its 640 pt minimum.
- A click in the NEEDS YOU window, or in the manager column's links, no longer closes a sheet that is open in the other window.

## [0.14.40] - 2026-12-03

### Added
- Email pins now leave NEEDS YOU by themselves once you archive their thread in Gmail. While mail pins are open, each email-watch run checks only those threads' labels (no subject or body is read) and the app closes a pin whose thread is no longer in the inbox; the manager is told "closed: archived in Gmail". Anything unclear (a failed check, a missing thread, an old result) leaves the pin open. Snoozing a thread in Gmail also takes it out of the inbox, so it closes the pin too.

### Changed
- The email-watch module in the repo now matches the installed copy (module 1.0.2): the thread-id check against Gmail's own results and the from+subject backstop are part of it, so an update no longer rolls them back.

## [0.14.39] - 2026-12-03

### Added
- `boss log <team> "<line>"` appends a timestamped line (`- HH:MM <line>`) to a team's log, under today's `## YYYY-MM-DD` heading (added when the last heading is not today's, so a line never lands inside the plan or the review list). Any session can run it; it writes only inside the Logs folder and refuses symlinks and hard links.
- `boss ask --note '<markdown>'` now works on a new question too, not only with `--followup`: the answer sheet and NEEDS YOU card show it under NOTE above the question.

## [0.14.38] - 2026-12-03

### Fixed
- Answering a team's NEEDS-HUMAN in its tile no longer closes the team's other pinned questions. Only the pin whose question carries that NEEDS-HUMAN text (its whole text or its first line, at least 12 letters) closes; every other pin for the team or its tasks stays open, including a [?] task's pin made with `--task` only.
- A task status change closes only the pins linked to that task, and only when the task is set done or cancelled (from any status). A [?] task going back to [/] or [ ] keeps them. A pin linked by `--team` alone closes only when the finished task was [/] or [?] and no other task on that team is; cancelling a backlog line never closes it.
- `boss task --status` now prints which linked questions the change closes and which it keeps.

## [0.14.37] - 2026-12-03

### Fixed
- SETTINGS no longer cuts off at a large TEXT size. The title stays at the top, CANCEL and SAVE stay at the bottom, and the options in between scroll, so every option and the buttons can always be reached. A SAVE error now shows right above the buttons.
- The Auto-recover and NEEDS YOU window toggles now say "applies when you press SAVE, no restart" instead of "applies at once": ticking them changes nothing until you press SAVE.

## [0.14.36] - 2026-12-03

### Added
- boss:design-qa has a new mandatory polish review. Before a page goes to you, a brand-new agent sees only crops of each component plus one line on what the component is for, and answers PASS or FAIL to "does this look finished, like a shipped product?". It checks that elements connect to what they belong to (marks to their axis, labels to their items), that alignment is consistent, that there are no stagger or second-row hacks, and that nothing dangles or floats. A FAIL blocks done the same way the geometry gate does: the team fixes and re-runs until PASS, and after 3 runs it asks mgr. Reports show `POLISH: PASS (...)` next to the gate's RESULT line. boss:mockup, boss:explainer and boss:review-page require it too.

## [0.14.35] - 2026-12-03

### Added
- NEEDS YOU window (trial, off by default): switch on SETTINGS > "NEEDS YOU window" and a **NEEDS YOU n** button appears at the right of the EDIT RULES row. It counts what needs you now (not LATER, not [?] tasks you parked "on hold", not cards waiting on others) and is red while anything waits. It opens a separate window with one card at a time: the question large, its options numbered, an answer box, and the queue beside it in lanes (ANSWER NOW, MAIL, ASKS YOU, TO READ, LATER, ON HOLD, WAITING ON OTHERS). Keys: 1-9 pick, Return sends (or answers a [?] task, or opens the documents), S skip, L later, O open the card, R resume, X tick the first document reviewed, ↑↓ move, Esc leaves the answer box. Tabs TASKS and SAVED show the task list and saved answers there too. A new question turns the button red and joins the queue; it never pops the window up or swaps the card you are on. The bottom panel stays as it is.
## [0.14.34] - 2026-12-01

### Fixed
- Community copy (maintainer tooling only, not in the app): the release gate now also refuses a work brand name that a new test fixture used, and the scrub replaces it with a neutral one. The release steps keep the full install-test log.

## [0.14.33] - 2026-11-30

### Changed
- NEEDS YOU: a click on a card opens it in a popup (760 wide, narrower in a narrow window) instead of unfolding it inside its narrow bucket. The popup shows each pinned question with its options and their explanations, its own answer box and SEND, the [?] line with RESUME / ANSWER…, and REVIEW n DOCS…, OPEN LOG and LATER. CLOSE or Esc goes back to the list, where cards stay compact rows and the last one opened is marked (L snoozes it).
- WALK ALL ⇧⏎ now goes card by card in that same popup, with SKIP and NEXT (⌘↩). A review or answer sheet opened from a card in the walk goes back to the card on CLOSE, CANCEL or Esc.
- NOW, LATER and WAITING ON OTHERS sit side by side only when the manager column is 900 pt or wider; below that they stack.

## [0.14.32] - 2026-11-30

### Added
- NEEDS YOU: **WALK ALL ⇧⏎** (above NOW; or ⇧⏎ once a card click has taken the keyboard out of the terminal) goes through every NOW card under the current chip, one item at a time, in the sheet that already handles it: each pinned question in the answer sheet (SEND or SKIP), the card's documents in the REVIEW sheet (NEXT), and a [?] task with no question in the ANSWER… sheet. The header shows where you are (`3 OF 9`). Items handled elsewhere drop out, and new ones join in card order. CANCEL or Esc stops, and the end shows how many you handled and skipped. What you typed into a card comes along into its sheet. ANSWER ALL stays as before.

## [0.14.31] - 2026-11-30

### Added
- NEEDS YOU has a **LATER** bucket. **LATER** on an open card (or **L**, after a card click has taken the keyboard out of the terminal) snoozes it until the next 09:00. It comes back sooner when something new lands on it: a new pinned question, a new document to review, or its task asking you again. Answering or ticking what is already there keeps it in LATER. **BACK TO NOW** brings it back by hand. Snoozes survive a relaunch, and the chips count NOW and LATER together. In a wide manager column NOW, LATER and WAITING ON OTHERS sit side by side.

## [0.14.30] - 2026-11-30

### Changed
- The Q&A tab is now **NEEDS YOU**, next to TASKS and **SAVED** (the old ANSWERS). NEEDS YOU shows one card per task: its pinned questions, its documents to review and its [?] line together, instead of the same task showing up in several places. Each card has one kind, its strongest need: MAIL, DECIDE, BLOCKED or REVIEW. Chips on top (ALL, DECIDE, REVIEW, MAIL, BLOCKED) count the cards on you and filter them; ALL is the number on the tab. Cards sit in **NOW** (on you) and **WAITING ON OTHERS** ([?] tasks that wait on someone else), side by side in a wide manager column and stacked in a narrow one.
- Click a card to unfold it and answer each pinned question right there: its option cards, a text box and its own SEND, which sends exactly what the answer sheet sends and leaves the card's other questions open. SHEET opens the full answer sheet (with what you typed), REVIEW n DOCS… the review sheet, OPEN LOG the team log; a [?] card keeps RESUME and ANSWER…. ANSWER ALL still walks every pinned question in turn.

## [0.14.29] - 2026-11-30

### Added
- Teams' design QA (boss:design-qa) now has a mandatory geometry gate. Before a team may report a page, the gate opens it at a real 390 px phone width and at 1440 px and checks every arrow: the line must start at its box, the tip must stop just before the next box (not inside, under or far from it, and the line must not poke past it), the arrowhead must be big enough, not cut off, not covered, pointing the right way and centred. It also checks for text running out of its box or cut off, boxes overlapping, and pages that scroll sideways or lay out wider than a phone. Any failure prints a zoomed picture of the spot, and the page is not done until all four counts read 0/0/0/0. Mockups, explainers and review pages all point to it. This catches the broken arrows that reached review pages twice (a tiny arrowhead jammed into the next card's border).

## [0.14.28] - 2026-11-25

### Fixed
- Teams' design QA (boss:design-qa) now takes real phone screenshots at 390 px. Headless Chrome could not go below 500 px, so "phone" shots were a cropped 500 px layout with text cut off on the right. A new screenshot script uses Chrome's phone emulation (390 px, touch), shoots each width in light and in dark, and always closes Chrome afterwards. The dark shot uses the page's own dark mode, the way your Mac shows it in Dark mode, so a page that stays light shows light.

## [0.14.27] - 2026-11-22

### Fixed
- The idle Clawd mascot stays inside its own slot. In the "strolling…" scene he used to walk past the end of his ground line and over the next slot or the LEADERBOARD stats panel; he now turns around on his own ground, and every mascot scene (and the top-bar hammering Clawd) is clipped to its area at any window size.

## [0.14.26] - 2026-11-18

### Added
- Q&A: **ANSWER ALL** above the pinned questions opens them one after another in the answer sheet, in list order, with the position in the header (`3 OF 7`). SEND or **SKIP** opens the next (skipped ones stay pinned); CANCEL or Esc stops. At the end the sheet shows how many you answered and skipped, then closes.

## [0.14.25] - 2026-11-18

### Changed
- Release tooling only, no app change: the public community copy points at its new repo location, and it ships its own secret-scanner ignore file for the two fake test keys, so its history scans clean.

## [0.14.24] - 2026-11-18

### Changed
- Review pages have text-size buttons (A- / A / A+) at the top right instead of the Dark/Light button, which no longer changed anything now that pages are always light. The size grows text and page width together, like Cmd+, and is remembered across review pages. The readable-text skill (version 4) and the review-page skill add the buttons to every new review page.

## [0.14.23] - 2026-11-18

### Fixed
- Review pages stay light (warm paper) when the Mac is in Dark mode. The readable-text and review-page skills no longer add a rule that follows the system dark mode, which had turned pages dark while their own cards stayed light and unreadable. A page's own Dark button still works.

## [0.14.22] - 2026-11-18

### Changed
- Release tooling only, no app change: the public community copy's install check no longer fails on usage history left on the test machine by other test runs.

## [0.14.21] - 2026-11-18

### Added
- Q&A follow-up questions keep their context. When you answer a pinned question with a question of your own, the manager answers it and pins the question again with `boss ask --question "..." --followup <old id> --note '<answer>'`; the new question's sheet shows **YOU ASKED** (your reply) and **ANSWER** (the manager's answer, with a COPY row per link) above the question, so the answer is never only in the chat.
- A reply to a pinned question that ends in "?" now tells the manager it may be a follow-up question (not for email pins).

## [0.14.20] - 2026-11-18

### Changed
- Release tooling only, no app change: the public community copy keeps the license holder and the commit author the owner chose, and its check still refuses the owner's name or handle anywhere else.

## [0.14.19] - 2026-11-18

### Added
- REVIEW: skip review items without reviewing them. Tick the select box at the left of one or more waiting items (or select all waiting) and press SKIP n: they leave the REVIEW chip and tab, stay listed at the bottom as "skipped", and UNSKIP puts one back. The team log line becomes `- [-]`, so skipped is told apart from reviewed `[x]`.
- The manager can do the same for you: `boss review list` shows the items in your REVIEW with ids, `boss review skip <id|path>...` skips several at once and `boss review unskip` undoes it.

## [0.14.18] - 2026-11-18

### Changed
- Release tooling only, no app change: the public community copy also removes a personal folder name from test data.

## [0.14.17] - 2026-11-18

### Changed
- Release tooling only, no app change: the public community copy now also removes the owner's name inside code identifiers and test names, work-like example data and region hints, and stops with an error when one of its hiding rules no longer applies.

## [0.14.16] - 2026-11-17

### Fixed
- Send Diagnostics: folder names in a home path no longer get through when an email or name inside the path was replaced first, teams closed earlier today are aliased like open ones, teams named like everyday words are aliased in crash reports, and log lines of an unknown "name: text" shape are dropped instead of kept. info.txt counts only open teams.

## [0.14.15] - 2026-11-17

### Added
- Help > Send Diagnostics… (was Export Diagnostics) and, from any Terminal, `"/Applications/Claude Boss.app/Contents/MacOS/ClaudeBoss" cli diag export [--out <folder>]` write one zip for a bug report: Claude Boss, Claude Code and macOS versions, the Mac model, the app log, settings and crash reports. Nothing is uploaded; you send the zip by hand.
- The app log now records structured events (session start and ready time, tile state changes, trust prompts seen and answered, auto-recover nudges and restarts, session exits with uptime, manager start failures, uncaught exceptions), so a diagnostics zip shows why a tile got stuck or a session died.

### Changed
- The diagnostics zip is privacy-safe by design: log lines are rebuilt from known formats only (team names become team-1, team-2..., folders, quoted text and terminal text are removed, unknown lines become `<unrecognized>`, repeated lines are collapsed), settings are shown as flags only, `state.json` and notice texts are no longer included, and crash reports lose your home path, user name and device ids. A secret scan (built-in patterns, plus gitleaks when installed) checks every file first and refuses to write the zip on any hit.

## [0.14.14] - 2026-11-17

### Fixed
- Review pages built with the `readable-text` starter skill no longer get oversized headlines on wide or non-Retina screens (capped at 34px), a stray rule line at the top of cards, or tables and captions larger than the body text. Status badges keep their colours.

## [0.14.13] - 2026-11-17

### Changed
- The review site home page (http://127.0.0.1:47555/) is easier to read: a warm newspaper-paper background with brown-black ink instead of near-white, larger text that grows on wide windows (and is a little larger and heavier on non-Retina monitors), and table headers, folder paths and dates at full reading size.
- The bundled `readable-text` starter skill (version 2) and the `boss:review-page` and `boss:explainer` skills now set every new review page on warm paper, with type that grows on wide windows, a 1x-monitor rule, tables, captions and tags at a readable size, and writing rules: short headlines with a one-line summary under them, bullets of 3 lines or fewer, at most 2 numbers per sentence, and one source tag per claim instead of one after every number.

## [0.14.12] - 2026-11-17

### Fixed
- The "Adding a new directory" prompt no longer appears at all: sessions get the Claude Boss vault folder through their settings instead of `--add-dir`, so new tiles, resumed tiles and narrow tiles start without it. Teams still read and write the vault as before.
- Auto-trust now spots Claude Code's "trust this folder?" prompt from the status Claude Code reports to the terminal (Claude Code 2.1.326 and later), not by reading the tile's text, so it works at any tile width. With auto-trust off the tile still turns red until you answer. Claude Code 2.1.317 to 2.1.325 do not report it, so there Boss still reads the tile as before (very narrow tiles go red for you to answer).

## [0.14.11] - 2026-11-17

### Fixed
- Auto-trust now also answers Claude Code's "Adding a new directory" prompt (new in Claude Code 2.1.326) for the Claude Boss vault folder, which every session adds. Before, every new tile sat red at startup on it. Only the exact vault path is answered, never another folder. Folder trust and this prompt each get one answer per launch; when Claude Code holds the first key ("To add it, press ↓ to Yes, then Enter"), Boss answers once more as it asks, and the brief is never typed into the prompt. With auto-trust off the tile turns red ("Trust this folder?"). Not yet covered: tiles resumed after a restart (the answer only holds for one session) and tiles narrower than ~10 columns; there you answer in the tile.

## [0.14.10] - 2026-11-16

### Fixed
- `boss task <id> --status done` now also prints the team log's unticked review lines (with the log path), so the manager ticks the ones you no longer need in the same step instead of leaving them in REVIEW.
- The Q&A tab no longer refuses a new answer at 50 saved: the oldest one is retired to make room, and the reply names it. The manager is told to save each factual answer before it replies.
- Auto-recover now nudges a team that sits idle after a restart stopped its background agent or command ("didn't finish before the previous session ended"). Before, such a tile sent no hook and was never treated as stuck. The nudge says the job was stopped and to re-run it.

## [0.14.9] - 2026-11-16

### Fixed
- Claude Boss Home serves its live preview on port 47557 (test 47558), so it no longer takes 47555 from the work app. While both ran, the work app logged 'preview server failed' every 10 seconds and its teams' preview URLs didn't load. The work URL stays http://127.0.0.1:47555/<team>/.

## [0.14.8] - 2026-11-15

### Added
- The live preview has a home page: open http://127.0.0.1:47555/ to see every review page in ~/Downloads/claude-review (every .html, not only index.html), newest first, with its title, folder and file, when it last changed, and the task its team belongs to with that task's status. A filter box narrows the list and a checkbox hides pages of done or cancelled tasks. The list is built fresh on each load; review pages cannot read it.

## [0.14.7] - 2026-11-15

### Changed
- Tile title bars are always two lines: number and team name on top, then plan chip, model, agents, state and buttons. Tiles side by side now have the same bar height, so their step lines and terminals line up at every grid size and TEXT size.

## [0.14.6] - 2026-11-15

### Added
- Contributors: a project skill prepares the scrubbed community copy of a release tag: it snapshots the tag, rewrites work names, refuses any word from an easy-to-extend word list, runs the tests, gitleaks, a fresh-clone install with launch smoke, and writes the prompt the owner's personal account uses to review and push it. It never pushes.

## [0.14.5] - 2026-11-15

### Fixed
- Test instances: the drive `scroll` action now also reaches scroll views inside other scroll views and inside sheets (READ, LOG).
- Test instances: the drive `permission` action now works on a tile too narrow to show Claude Code's mode footer: it expands the tile while reading it, then puts it back. One Bash permission call runs at a time.
- Test instances: the drive `spawn` action refuses a default folder outside the scratch folder; pass `dir=` to choose one.

## [0.14.4] - 2026-11-15

### Fixed
- Review comments waiting to be typed into a team tile when the app quits or updates are now typed into that team once it resumes, instead of being lost. A team that exits before getting them gets them when you press RESUME. A comment already submitted into a team that is busy mid-turn is still lost at quit, as for the manager.

## [0.14.3] - 2026-11-15

### Added
- `boss ask --list` prints the questions still pinned in the Q&A tab as JSON (id, question, options, task, team). A fresh manager now runs it at START DAY, so it knows what is already waiting on you and the ids your answers will carry, and doesn't ask again.

## [0.14.2] - 2026-11-15

### Fixed
- A team whose start was interrupted by a dialog (an MCP approval, a late trust answer) now gets its brief typed once the dialog closes. Before, the brief was lost if the dialog was still up 10 seconds after the trust prompt.
- Switching auto-trust on while a tile is red for "Trust this folder?" no longer risks choosing "No, exit": Claude Boss answers only when it can see where the cursor is, otherwise the tile stays red for you. A red tile you answer yourself always clears.
- The release plan check now counts emoji plan marks such as `[⏳️]` as open steps, and refuses when a newer checklist sits under a "## Day 2 plan" style heading.

## [0.14.1] - 2026-11-15

### Fixed
- Claude Boss no longer quits about 3 seconds after launch when every email in the email-watch queue has already been handled (0.13.77 and 0.14.0 crashed on every launch then).
- A rare crash when Claude Boss scanned for leftover processes and found one started with no arguments.

### Changed
- Releases now launch the built app with an email queue that has nothing left to pin and require it to stay up, so a crash at launch cannot ship again.

## [0.14.0] - 2026-11-15

First community release. Sums up 0.13.66 to 0.13.77 (details in their entries below), plus corrected privacy and support docs.

### Changed
- Email watch: Claude Boss pins each new email under QUESTIONS by itself and keeps acked.txt current, so the manager no longer re-arms a Monitor. Emails stop at 15 open questions, leaving 5 slots for the manager and teams. An email is never pinned twice; when the slots are full, emails wait with an "Email not pinned" notice that counts them instead of being dropped. (0.13.75, 0.13.76)
- The manager answers every chat message you type with at least a one-line acknowledgement and closes a pinned question your message settles. (0.13.72)
- PRIVACY.md now lists the START DAY login check (gcloud and `claude mcp list`), the per-session token files, dragged-in images and the local preview server; SUPPORT.md names the current token files.

### Fixed
- Messages waiting for the manager (answers, run results, review comments, RESUME/START, AUTO-RECOVER) survive a quit or UPDATE and are typed into the resumed manager; START and RESTART begin clean. (0.13.67, 0.13.74)
- Trust prompts: auto-trust clears a red tile when switched on, an exited tile stays exited, narrow tiles are handled, and the brief resend no longer presses Return in another dialog such as an MCP-server approval. (0.13.71, 0.13.73)
- `boss plan-check` counts every checklist style and refuses a plan under a re-plan heading; the plan chip's ghost mark and popover are easier to read. (0.13.70, 0.13.71)
- Question cards: long option labels wrap, and cards with many options scroll inside short tiles instead of covering the header. (0.13.69, 0.13.77)
- An interactive `boss ask-run` waits up to 60 minutes and reports Ctrl-C or a closed window as exit 130 right away. (0.13.66)

### Added
- Developer test-instance tools: drive actions (`spawn`, `click card=`, `scroll`, `window width=`, `text size=`, `permission tile=`), `scripts/act`, and `scripts/test-instance.sh --seed-skills`. (0.13.68, 0.13.69, 0.13.77)

## [0.13.77] - 2026-11-15

### Fixed
- Long AskUserQuestion option labels wrap onto more lines on the card instead of being cut with "…" or shrunk, at any TEXT size.

### Added
- Test-instance drive actions for teams proving UI changes: `spawn` (a test tile without the manager), `click card=<label>` (press a permission card's button or option), `scroll`, and `window width=`. `scripts/act` runs drive actions from zsh. The boss-test-instance skill says to check measured layout at TEXT 12 and 18.

## [0.13.76] - 2026-11-15

### Fixed
- Email questions now stop at 15 open questions, so the last 5 of the 20 slots always stay free for the manager's and teams' own questions. Further emails wait until one is cleared.
- The "Email not pinned" notice now says how many emails wait. Once dismissed it stays away until that number changes, and it goes away by itself when nothing waits.

## [0.13.75] - 2026-11-15

### Changed
- With the email-watch module, Claude Boss now pins each new email under QUESTIONS by itself (checked every 15 seconds) and keeps acked.txt up to date. The manager no longer has to keep a Monitor armed on the queue and re-arm it every 30 minutes.
- Email questions start with [mail n], their line in the queue. After a Later answer the manager asks again with `boss ask --later <n>`.

### Fixed
- An email is never pinned twice, also while a manager still runs the old prompt. With 20 questions open, new emails wait with an "Email not pinned" notice instead of being dropped.

## [0.13.74] - 2026-11-15

### Fixed
- Answers, run results, review comments and RESUME/START task messages that were still waiting to be typed into the manager when the app quit or updated are now typed into the resumed manager, instead of being lost. Known limit: after a crash (not a quit), a message typed just before the crash may be typed a second time.
- When the manager restarts (REMOTE toggle, failed start), a message it may already have received is no longer typed again into each new manager that day.
- START and RESTART begin with a clean manager: they do not hand it the old manager's waiting answers or run results.

## [0.13.73] - 2026-11-15

### Fixed
- Switching auto-trust on while a tile is red for the trust prompt now answers it and clears the red, instead of leaving the tile red.
- An exited tile that was red for the trust prompt stays exited: the trust check no longer turns it back to "starting" or types the brief into it.
- Auto-trust also finds the trust dialog in tiles under 6 columns wide, where the dialog wraps past 80 lines.
- The 15-second wait after auto-trust answers is no longer thrown off by a change of the Mac's clock.

### Changed
- `boss plan-check` and tile names share one rule for the test prefix, so they cannot drift apart.

## [0.13.72] - 2026-11-15

### Changed
- The manager now answers every chat message you type to it with at least a one-line acknowledgement, never "No response requested". When your message settles a question it pinned, it closes that question, and pins only the part still open.

## [0.13.71] - 2026-11-13

### Fixed
- The brief resend after a trust prompt no longer types into another open dialog. Before, it pressed Return in an MCP-server approval dialog, which chose "Continue without" for you. The tile now waits ("Stuck at startup") until you answer the dialog.
- The red "Trust this folder?" tile reads only the dialog on screen now, not trust text left in the scrollback above a later dialog.
- `boss plan-check` (the release gate) counts `* [ ]`, `+ [ ]` and `1. [ ]` checklist items, and the tile shows them too. It refuses when the newest checklist is under a re-plan heading (`## Revised plan`, `## 2026-11-14 updated plan`) or a quoted `> ## Plan`. A callout inside the real plan, `## Test plan` and `## Rollback plan` do not block it.
- `boss plan-check test-x` in a tagged test instance finds the same log the tile uses (`test-ab-x`), not `test-ab-test-x`.

## [0.13.70] - 2026-11-13

### Fixed
- The plan chip's ghost mark (where the fill stood before the plan grew) is now a tick through the chip's top and bottom edges on normal tiles, easy to see instead of a notch in the border; red and yellow tiles keep it inside the chip.
- The plan popover shows long steps on up to 3 lines (full text on hover) instead of cutting them at one, at every TEXT size, and the footer wraps so the path is no longer cut off.
- The boss-test-instance skill (developers) no longer tells agents to delete the test app's shared settings, which parallel test instances use.

## [0.13.69] - 2026-11-13

### Fixed
- A question card (AskUserQuestion) with several options no longer grows past a short or narrow tile and covers the tile's header: only the question and its options scroll, and SEND and IN TERMINAL / DENY / READ stay visible.

### Added
- Test-instance drive actions (developers): `text size=<9-18>` sets TEXT size, and `permission tile=<name>` makes a real Bash permission card (switches the tile to manual mode first), or `tool=ask` an AskUserQuestion card.

## [0.13.68] - 2026-11-13

### Added
- `scripts/test-instance.sh --seed-skills <scratch dir>` (developers): seeds the test account with synthetic skills in every SKILLS-sheet state (on, off, name-only, slash-only, hidden in Boss, a disabled plugin, and the synced skill `anthropic-skills:pptx` turned off), and `--stop` puts the test account back. Only one instance can be seeded at a time. Work bundle only.

## [0.13.67] - 2026-11-13

### Fixed
- An AUTO-RECOVER message still waiting for the manager when you quit Claude Boss or run UPDATE is no longer lost: the resumed manager gets it once its prompt is ready. Messages about teams that did not come back are dropped, and a new day starts without them.

## [0.13.66] - 2026-11-13

### Fixed
- An interactive `boss ask-run` (the Terminal window, e.g. a login) now waits up to 60 minutes instead of 10 before giving up, and then tells the manager "no exit code after 60 min: the command in the Terminal window is still running" instead of a bare timeout.
- Pressing Ctrl-C in that Terminal window, or closing it, now reports exit 130 to the manager right away instead of leaving it waiting.

## [0.13.65] - 2026-11-13

### Fixed
- Auto-trust now answers Claude Code's "trust this folder?" prompt in the narrowest tiles (15 tiles on a small window, ~6 columns), where the prompt shows only "No, exit". With auto-trust off, those tiles now turn red as they should.
- Auto-trust answers each prompt once. If the prompt is still up 15 s later, the tile turns red for you instead of the app pressing more keys (a second arrow would land back on "No, exit").
- The brief is no longer typed into a trust prompt that is still open, which could pick "No, exit" and close the session.

## [0.13.64] - 2026-11-13

### Fixed
- `boss plan-check` (the release gate) now refuses when the newest plan checklist sits under a heading the tile ignores (`### Plan`, `## Plan: B`), instead of passing on an older ticked plan. Retitle it `## Plan`.
- `boss plan-check <team>` finds home and test logs (`home-<team>`, `test-<team>`): the app now gives every session `BOSS_TEAM_PREFIX`. A session started before this update gets exit 2 and a hint: restart the tile or pass the log path.
- Lines like `- [1] link` no longer count as plan steps on the tile; the gate still treats them as open.
- REFUSE shows each open review item with its real mark (`[/]`, `[?]`), not `[ ]`.

### Changed
- boss-release skill: after any merge, check your CHANGELOG section is still there.

## [0.13.63] - 2026-11-13

### Changed
- boss-release skill: fetch origin again right before the version bump, and run `swift build` plus `./scripts/test.sh` after any merge of origin/main (a clean merge can still drop a closing brace) before committing it.
- boss-test-instance skill: a "Stuck tile" recipe for proving auto-recover with `BOSS_RECOVER_SECONDS` (a long python sleep with an explicit Bash timeout, or SIGSTOP on the team's own process), with the real end-to-end timings.

## [0.13.62] - 2026-11-13

### Added
- SKILLS sheet shows what each skill does in a Boss session: ON, ALWAYS ON (Boss's own skills), NAME ONLY and SLASH ONLY (from skillOverrides in ~/.claude/settings.json), OFF, HIDDEN IN BOSS (SETTINGS > HIDE SKILLS IN BOSS) and PLUGIN OFF (a plugin turned off in enabledPlugins, now listed instead of left out). Skills that are off are dimmed and listed after the ones that are on.
- SKILLS header counts them ("108 skills · 68 on · 40 off"); ALL / ON / OFF buttons in the footer filter the list. NAME ONLY and SLASH ONLY count as on.
- Synced claude.ai skills are listed as `anthropic-skills:<name>`, the name sessions use.
- Test instances: a drive action `sheet viewer=SKILLS [filter=on|off]` opens a manager-column sheet.

## [0.13.61] - 2026-11-13

### Added
- Auto-recover covers mid-turn hangs: a working tile with no hook and no transcript write for 5 minutes (30 while a tool call is still open) enters the same ladder (nudge 10 minutes later, restart 5 minutes after that if nothing answers).
- SETTINGS: "Auto-recover stuck teams" toggle (on by default).

### Fixed
- An AUTO-RECOVER line queued for the manager is no longer lost when the manager relaunches (START, REMOTE, auto-mode retry): it is typed into the new one once its prompt box shows, if that team still runs.
- SETTINGS: a drive action `settings` opens the SETTINGS sheet in a test instance.

## [0.13.60] - 2026-11-13

### Added
- `boss plan-check <team | log path>`: the release gate as a command. It reads a team's log with the same parser as the tile's plan chip and prints OK only when every review item in the last `## Plan` is ticked `[x]`, otherwise REFUSE and the open items. Any session may run it. The boss-release skill now calls it instead of its own awk, so the gate and the tile can no longer disagree.

### Changed
- A plan heading may carry a note, like `## Plan (v2)`; it starts a new plan on the tile. A checklist line with an unusual mark such as `[?]` or `[/]` now counts as an open step instead of being skipped.

## [0.13.59] - 2026-11-13

### Added
- Plan history on the tile's plan chip. When a team adds steps to its plan, a "+N" shows next to the chip and a small mark on the chip's bottom edge shows where the fill was, for 10 minutes (at 5x3 only the mark shows). Steps added after the app first saw the plan carry a boxed "new" tag in the checklist, and its footer says "+N added HH:mm". Ticking, reflowing or renumbering a step does not count as new. The app remembers this only while it runs: after a restart the plan as it stands is the new starting point.

## [0.13.58] - 2026-11-13

### Fixed
- A red tile's permission card no longer cuts its buttons to "A…" / "D…" on narrow tiles: they wrap to two rows, and on the narrowest (~96pt) tiles stack one per line with full labels.
- The plan popover now resizes right away when you fold or unfold "✓ N done", instead of seconds later with blank space or hidden rows; its rows also scale with the TEXT size.

## [0.13.57] - 2026-11-13

### Changed
- The contributor skills `boss-test-instance` and `boss-release` now have one source, the repo's `.claude/skills/`. The test-instance skill lists the `afk`, `peek`, `type` and UPDATE drive actions and says how to prove UPDATE end to end. The release skill says how to resolve the VERSION and CHANGELOG conflict when two teams release at once, without losing the other team's entry.

## [0.13.56] - 2026-11-13

### Added
- `scripts/test-instance.sh --seed` writes the synthetic scratch vault (Tasks.md, Rules.md, a log) and config.json, and `--stop` quits the instance and deletes its scratch dir (only a dir the script created). Teams no longer hand-copy that block.

### Changed
- Parallel test instances no longer share tile names or the preview port: tiles are `test-<tag>-<team>` and each instance gets its own free preview port; the script prints both. Team names there fit in 14 characters, and the spawn error says so.

## [0.13.55] - 2026-11-13

### Fixed
- With AFK on, a run popup (such as START DAY's login renewal) no longer appears or brings the window forward, so it no longer times out with nobody there. It waits, the title bar shows "RUN WAITING", and it appears with the window raised when AFK goes off.

### Added
- Test instances: an `afk` drive action toggles AFK and reports how many run popups are waiting.

## [0.13.54] - 2026-11-13

### Changed
- The boss-release skill refuses to bump the version or tag until the fresh review item in the team's `## Plan` is ticked: a check in the skill reads the team log and prints OK, or REFUSE with the review items still open.

## [0.13.53] - 2026-11-13

### Fixed
- `scripts/test-instance.sh` prints the test manager's real name: `BOSS_TEST_ID` is lowercased and cleaned the same way the app does it, and ids up to 24 characters stay distinct.
- The `width` drive action saves the clamped width, so a huge value no longer carries over to other test instances.
- The boss-release skill's retry steps after a rejected push now fit the merge flow.

## [0.13.52] - 2026-11-13

### Changed
- Test instances started with `scripts/test-instance.sh` name their manager `mgr-test-<id>` (`BOSS_TEST_ID`, or a checksum of the scratch path; the script prints the name), so parallel test instances no longer share a manager name or each other's messages.

### Added
- Test drive action `width manager=<px>` sets the manager column width live (the tiles take the rest), so testing tile widths needs no relaunch.
- The boss-release skill now says merge origin/main, never rebase.

## [0.13.51] - 2026-11-13

### Fixed
- Auto-recover now really restarts a hung team tile: a nudge the tile could not take (its screen stopped updating) no longer keeps it from being recovered, and the new session launches in the same slot as soon as the old process is gone. Before, the old tile was closed but the new one never started.

## [0.13.50] - 2026-11-13

### Fixed
- Red (needs-you) tiles on a narrow matrix (5x3, about 122pt or less) keep their ≡ ⤢ × buttons: the NEEDS YOU label shrinks instead of pushing them out. At about 96pt a tile no longer spills over the next column: its footer then shows only the cost and the approve-all switch. Wider tiles look as before.

## [0.13.49] - 2026-11-13

### Added
- Auto-recover for stuck teams: a team tile that sits idle 10 minutes while its Tasks.md task is still `[/]`, and that is not waiting on you (no question, permission, dialog, held message or running subagent), gets one `[BOSS] NUDGE` asking it to continue from its log, say in one line what it waits on, or report DONE. If the nudge gets no answer at all within 5 minutes and its transcript is not being written, the tile restarts in the same slot with its original brief, once per team and task per app run, and the manager gets one line naming the tile and what its screen showed. A team that answered but stays idle is never restarted: the manager is told instead. Nothing happens after FINISH, on a closed day or during RESTART.

## [0.13.48] - 2026-11-13

### Added
- `boss task <id>` lets the manager change one Tasks.md line by its `^t....` ID (status, title, team, dir, waiting, note, or append a note) instead of hand-editing the file, and `boss task add --title ...` adds a line (after the last task, or first with `--top`) and prints it with its new ID. The ID always stays last and lines it did not touch stay exactly as they were. A value containing "|", a line break or an ID token is refused and nothing is written, so a task can no longer vanish from the tabs because of a stray "|". A [?] task must have a waiting field, and moving a task off [?] drops it.

## [0.13.47] - 2026-11-13

### Changed
- The 7 Boss skills (`plan`, `review-page`, `mockup`, `explainer`, `design-qa`, `context-cost`, `trigger-test`) now ship inside the app as the `boss` plugin. Every Boss session (manager and teams, also on resume) loads them as `boss:plan`, `boss:mockup` and so on, always the version that matches the app. They are no longer starter skills to install, and the team prompt now says `boss:plan`.
- Copies `boss starter install` put in your skills folder in 0.13.44 are switched off inside Boss sessions as long as you have not edited them; your normal Claude still sees them. Edited or your own same-named skills stay listed next to the `boss:` ones, and `boss starter` says so.
- `context-cost` keeps its snapshots in `~/.cache/context-cost` (the app bundle is read-only). `context-cost` and `trigger-test` load the boss plugin in their test runs. Outside Boss, a global skill with the same bare name as a `boss:` one is counted together with it by `trigger-test`.

### Added
- SETTINGS > HIDE SKILLS IN BOSS: global skill names (space separated) that Boss sessions do not load, for example your own older copies of the Boss skills. Your normal Claude keeps them. `boss:` names are ignored there.

## [0.13.46] - 2026-11-13

### Fixed
- RESUME in a waiting task's sheet now keeps the sheet open when the message did not reach the manager, like START, so the failure shows instead of looking sent.

### Added
- Test instances (for developers): new drive actions `click tile=<name>` (the title click that pins the plan checklist), `click target=done` (fold or unfold the done steps) and `key key=esc` (Esc), so pin, unfold and Esc can be proven without Accessibility. `task-start` now refuses while the task's tile runs, as the sheet hides START then.
- `scripts/test-instance.sh` pre-trusts the scratch folder in the test account, so the test manager and its teams start without Claude Code's folder-trust prompt. The boss-test-instance skill also gained a recipe for checking `boss` CLI output from a test instance.

## [0.13.45] - 2026-11-13

### Fixed
- The plan checklist (hover a tile title, or the expanded tile's right rail) is readable on long plans: open steps come first, done steps fold into a "✓ N done" row you click to unfold, and in the popover each step is one line (hover a step for its full text; the rail shows it wrapped). The list scrolls inside a fixed height.
- Click a tile's name or its plan chip to pin the checklist open, so you can move the mouse into it and scroll. Esc or a click outside closes it. Clicking the rest of the title bar still expands the tile.
- START in a task sheet no longer appears while a tile for that task is already running but has not written its log yet, so it cannot spawn a second team. When the send to the manager fails, the sheet now stays open instead of closing as if it worked.

## [0.13.44] - 2026-11-13

### Added
- Starter skills: `plan`, `review-page`, `mockup`, `explainer`, `design-qa`, `context-cost` and `trigger-test` join the starter kit, generic (no personal paths or names; the Taste file and live preview are described as the Claude Boss features they are). Installed only after you say yes, like the others; your own copies (no `.boss-version`) or edited ones are never overwritten.
- Skill dependencies: a starter skill's optional `REQUIRES` file names the bundled skills it loads. `boss starter install` then says which of them are not installed, and the manager offers them (mockup and explainer use review-page and design-qa, which use readable-text).
- Starter task "Add recommended team rules" (`team-rules` guide): the manager offers the working rules that proved useful (skill map per step, end-of-task skill review, disable don't delete, language choice in plans, review-line cleanup at done, smallest change) and appends only the ones you pick. Existing users get it with "add the starter tasks".
- Optional module `prepush-gate`: a git pre-push hook that runs gitleaks on the commits you are about to push and on your uncommitted files, and blocks the push on a finding. Repos' own hooks keep running. See Optional modules.
- Contributor skills `boss-test-instance` and `boss-release` in the repo's `.claude/skills/`.

## [0.13.43] - 2026-11-13

### Fixed
- Test instances: `act shot` again includes a tile's plan popover, now also on top of an open sheet. In 0.13.42 the window order fix dropped popovers, which macOS leaves out of its window order list.
## [0.13.42] - 2026-11-13

### Fixed
- UPDATE no longer stops with "another build is running" when a team is building in the background. It waits for that build to end (it checks every 5 s, for up to 20 minutes, and the log says what it is waiting for), then carries on. After a failed update, clicking UPDATE FAILED opens the log with a RETRY button, and a successful retry clears the badge. Before, the click only reopened the old log file.

### Added
- Test instances only: teams can prove UI changes without Accessibility. `swift scripts/test-drive.swift act <scratch> <action>` opens a task's LOG or TASK sheet, presses START, shows a tile's plan popover, expands or collapses a tile, reads or types into a terminal, drives UPDATE, and saves a screenshot of the window with its sheet and popover. Your own app never has these actions: they need BOSS_VAULT, which the real app refuses to start with.

## [0.13.41] - 2026-11-13

### Added
- START DAY login check. Before spawning teams the manager runs `login-check.py` (python3 stdlib, bundled; never prints a token): one line each for gcloud, application-default credentials and the MCP connectors (Gmail, Slack, Atlassian, Calendar), with how long ago an expired login ran out. If any gcloud login expired, ONE interactive ask-run popup renews them all and START DAY goes on meanwhile; connectors that need a login are named in the plan. Network errors show as ERROR or FAILED, not as expired. Test instances skip it.

### Changed
- REVIEW: a done `[x]` task keeps its unticked review items in the chip and the REVIEW tab; ticked ones stay hidden. Only a cancelled `[-]` task still needs "(needs <name>)" on the line. On upgrade, older done tasks whose logs still have unticked lines show up in REVIEW until they are ticked.

## [0.13.40] - 2026-11-13

### Added
- Task detail view. Clicking a task with no team log (no team, or a team named but never run) no longer says "No log yet". It opens a TASK sheet with the full title, status, team, project dir, notes (text after ` - ` in the dir field), what it waits on, the pinned questions linked to it, and the Goals.md goal it serves. The goal is found when the line says `goal <n>`. Tasks with a log open the log as before. Starter tasks keep their note and ASK MGR TO DO THIS NOW.
- START on that sheet, for todo tasks and running tasks with no team name. It types `[BOSS] START task <id>: <title>` into the manager and closes the sheet. It shows SENT TO MGR… until the manager acts, like RESUME. The manager prompt says what to do with it: name a team if needed, set it to [/], write the brief with the skill map, spawn. The prompt also tells the manager to write `goal <n>` on tasks that serve a goal.

## [0.13.39] - 2026-11-13

### Added
- FINISH DAY daily self-review ("we improve ourselves every day"). After the teams confirm LOGGED, the manager runs `daily-review.py`, a small Python helper (stdlib only, bundled in the app). It digests that day's Claude Code sessions of this account (only that day's lines, even in long sessions) and the team logs into about 100 lines: repeated commands, files edited 3+ times, permission blocks, expired logins, your corrections (including ANSWER texts) and skill-review notes. The manager writes `## Daily review YYYY-MM-DD` to its log (at most 5 findings, each with evidence and a fix) and adds the fixes to Tasks.md as todo lines ending "(from daily review)". It never edits rules, skills or settings that night. After midnight the review covers the day being closed. The FINISH message to the manager now says so.
- START DAY: the manager's plan names the open "(from daily review)" tasks.

## [0.13.38] - 2026-11-13

### Added
- Plan progress on every team tile. Teams keep a `## Plan` checklist in their log (`- [ ]` lines, ticked `- [x]` as they go). The tile title shows a done/total chip that fills left to right: green on ink title bars, an ink chip that fills with paper on red and yellow ones (the text flips colour at the fill edge). The line under the title shows the current step instead of the path ("▸ 3. step"; red tiles: "■ waiting on <you> · step"; "✓ plan done" at the end). Hovering the title opens the checklist; an expanded tile shows it as a rail on the right. The count can go backwards when a team adds steps. A team without a plan looks as before. The last `## Plan` section in the log counts; `[-]` items count as done.
- `boss list` gives each tile `planDone`, `planTotal` and `currentStep` (left out when the team has no plan).
- Team prompt: plan with the 'plan' skill, keep the `## Plan` checklist ticked, start every later log entry under a new `##` heading, follow the brief's skill map, and run the skill review before DONE.

## [0.13.37] - 2026-11-13

### Added
- Stable task IDs: every Tasks.md task line now ends with a permanent ID, ` ^t` plus 4 letters or digits (for example `^tk7q2`), written as an Obsidian block ID so reading view hides it. The app adds one to any line without it when it reads Tasks.md. It re-reads the file just before writing and skips the write if anyone changed the file in between. The ID survives reordering, renames and status changes. A copy-pasted line gets a fresh ID, and a line whose token was deleted gets its old ID back.
- `boss ask --task` and `boss answer --task` take the ID. A plain number still works and means the position. The RESUME, ANSWER and STARTER messages, Q-closed and ANSWER Q messages, the REVIEW and ANSWER sheet headers and log headings (`## Question for <you> (task tk7q2)`) all use the ID.

### Fixed
- A pinned question no longer closes on the wrong task when Tasks.md lines move. Questions already pinned by position are moved to the task's ID once, by title.

## [0.13.36] - 2026-11-11

### Fixed
- ANSWER sheet: a team log's question section shows only on the task it is tagged for (`## Question for <you> (task 13)`). An untagged section shows only when the team has no other waiting task; otherwise the sheet shows just the waiting question. Before, every waiting task of a team showed the same section with other tasks' questions. Teams are now told to write one tagged section per question.
- Starter tasks: clicking one now says the manager runs it, with an ASK MGR TO DO THIS NOW button that sends the manager the request.

## [0.13.35] - 2026-11-11

### Fixed
- An outdated Claude Code (older than 2.1.317) now blocks START: CHECKS opens and says to run `claude update`, then RECHECK. `boss spawn` and `boss import` refuse until then. Older versions have no cross-session SendMessage, so teams silently could not reach the manager.
- A team whose message to the manager fails ("No agent named 'mgr'") now turns its tile red with "Can't reach mgr: …" instead of staying IDLE.

## [0.13.34] - 2026-11-11

### Added
- Live design preview: `~/Downloads/claude-review` is served at `http://127.0.0.1:47555/<team>/`. Open a team's design once and that tab reloads itself whenever the team saves, so updates don't open new tabs. Teams are told to send the URL once and never open it again.

## [0.13.33] - 2026-11-08

### Fixed
- An inactive window can again be dragged by the top bar in one motion (0.13.32 needed a click to activate it first).

## [0.13.32] - 2026-11-08

### Fixed
- Double-clicking an empty part of the top bar now does what macOS says in Desktop & Dock > "Double-click a window's title bar to": Fill/Zoom (default), Minimize, or nothing. Dragging the window by the bar keeps working.

## [0.13.31] - 2026-11-08

### Fixed
- The README path in the manager and team prompts is quoted, since the installed app's path contains spaces. README's UPDATE section now says the sheet closes and the hammering button shows the build output. Removed the old delayed sheet close that UPDATE made redundant.

## [0.13.30] - 2026-11-08

### Changed
- **UPDATE closes its sheet.** Clicking UPDATE in the update sheet now closes it at once; the build goes on in the background and the title bar shows its progress, then RELAUNCH TO the new version.
- **The manager answers questions about Claude Boss from the README.** README.md now ships inside the app (next to CHANGELOG.md), and the manager and team prompts say to read it first for questions about the app's buttons, settings and features. Works on any install, including a copy with no repo. A test keeps the README free of personal references.

## [0.13.29] - 2026-11-08

### Fixed
- **Test instances can no longer reach the real mail.** A test manager whose scratch vault held a copy of the real Rules.md followed its "arm the email-watch queue Monitor" rule with the real $HOME and read the real queue. Test sessions now get a deny list in their session settings (`~/.claude/automation` for Read, Edit and Bash, and every claude.ai connector: Gmail, Calendar, Drive, Slack, Atlassian), and the manager and team prompts tell them to skip any rule about the real automation, mail or connectors. The email-watch module counts as not installed in a test instance (no MAIL chip, no queue in the prompt, `--from-queue` refused). README and CLAUDE.md: seed scratch vaults with synthetic content only.

## [0.13.28] - 2026-11-08

### Added
- **READING FONT** in the THEME sheet: Off (SF Mono, as today), SF Pro or IBM Plex Sans for text people read: Q&A questions and answers, the ANSWER sheet, AskUserQuestion on the card and in READ, and the body of LOG, RULES, CHANGELOG and review documents. Labels, buttons, numbers, headings, commands and code stay monospaced. Applies live.
- **MONO FONT** in the THEME sheet: SF Mono (default), JetBrains Mono and IBM Plex Mono (bundled, SIL Open Font License) or any monospaced font installed on the Mac. Used for the whole app and the terminals; terminals re-measure and resize live. A font that is later uninstalled falls back to SF Mono.

### Changed
- The COLORS button and sheet are now called **THEME**. Everything in them works as before.

### Fixed
- A background test instance (`scripts/test-instance.sh`) no longer shows a Dock icon, and its window stays behind other apps' windows even when its sheets open. The normal app is unchanged.

## [0.13.27] - 2026-11-08

### Fixed
- Test instances no longer steal focus. `scripts/test-instance.sh` sets `BOSS_BACKGROUND=1`, so the app starts behind other apps and never activates, even on ask-run, a second launch or an update relaunch. The normal app is unchanged. For driving a test instance without focus there is `scripts/test-drive.swift` (window screenshots, a focus check) and a test-only `/api/action type` that writes to a session's pty. The recipe is in README, Developing.

## [0.13.26] - 2026-11-08

### Added
- **ADD STARTER TASKS** in SETTINGS adds the starter tasks missing from your task list at any time, for example after declining them at first-run setup. It runs the same code as `boss starter add-tasks`: only missing titles are added, and existing lines (done, or skipped `[-]`) stay as they are. It says how many it added, or that all are already in your task list.

## [0.13.25] - 2026-11-08

### Fixed
- The REVIEW chip and tab now go by each task's own status: a done `[x]` or cancelled `[-]` task shows no chip, even when its log still has unticked review lines (managers often forgot to tick them). Lines marked "(needs <your name>)" are the exception and still count. Before, a team's items counted until every one of its tasks was `[x]`, so cancelled tasks and done tasks sharing a team kept their chips. Other open tasks on the same team keep the team's count. The team prompt says to use "(needs <your name>)" only for the final deliverable.

## [0.13.24] - 2026-11-08

### Added
- **READ** on a permission card (tiles and the manager column) opens the whole request at reading size: full command or tool input, wrapped, monospace. APPROVE / DENY / ALWAYS there act on that exact request; Esc closes it, and it closes itself once the request is answered anywhere.
- AskUserQuestion is answerable by click: the card and the READ sheet show each option as a button, plus a typed answer. The answer goes back through the permission hook, so Claude Code no longer leaves the question only as its terminal selector. The manager's AskUserQuestion is also pinned under Q&A; answering it there answers the same request.

### Changed
- APPROVE ALL no longer waves AskUserQuestion through unanswered.
- The manager and team prompts say never to use AskUserQuestion (the manager asks with `boss ask`).

## [0.13.23] - 2026-11-08

### Added
- Four more default standing rules for a new install's `Rules.md`: give each choice as its own answer card, state the language before writing code, confirm with the manager what goes into a report, PDF or ticket, and delete what a move leaves orphaned. An existing `Rules.md` is never changed.

## [0.13.22] - 2026-11-08

### Fixed
- Expanding a tile to full screen showed its header and footer but an empty terminal. SwiftUI still updated the outgoing grid tile after making the expanded one, and that tile pulled the shared terminal view back into its box just before the box was freed, leaving the terminal in no window. Only the newest terminal box may now take the terminal; switching the expanded tile (Cmd-1...9) also gets a fresh box.

## [0.13.21] - 2026-11-08

### Added
- A new install's `Rules.md` starts with seven more standing rules: fast-forward a git repo before working and report a dirty or diverged one, make the smallest change that works, ask before deleting or overwriting files, keep the review list to real deliverables, don't open files or tabs automatically, log before stopping, and have a fresh reviewer check a pull request to someone else's repository. An existing `Rules.md` is never changed.

## [0.13.20] - 2026-11-08

### Changed
- A shared build carries no local path: `bundle.sh` no longer writes the repo path (`BossRepoPath`) into Info.plist. `install.sh` stores it as a local preference instead, so UPDATE keeps working on the building Mac. A copy with no clone shows "Updates need the source: clone the claude-boss repo and install from it" in the UPDATE sheet, without an UPDATE button. The app binary is built without debug symbols, which held the build folder's path.

## [0.13.19] - 2026-11-06

### Changed
- docs: README describes the TREND tab; PRIVACY lists `usage-history.json`.

## [0.13.18] - 2026-11-06

### Added
- Email pins get a "Label & archive" option (mgr labels the thread and archives it). Calendar invitations get their own set: Accept / Decline / Ignore + label & archive, and Later. The email watcher marks invites with "kind":"invite" (Haiku, and a subject check in filter.py as backup); older queue lines still work.

## [0.13.17] - 2026-11-06

### Fixed
- A test instance (BOSS_VAULT) no longer runs under the real app's bundle id. There it shared the real app's settings (palette, window frame, pane widths), because CFFIXED_USER_HOME does not move UserDefaults, and a quit sent to Claude Boss reached it too. The app now refuses that, and the new scripts/test-instance.sh starts a test copy under its own id. Found by the 1.0 soak.

## [0.13.16] - 2026-11-05

### Added
- Daily usage history: Boss now keeps `usage-history.json` in its data folder. Closed days are rolled up from the Claude Code transcripts (local day, hour, team, project, model). On first launch it backfills every day the transcripts still hold, in the background at low priority, and after that only adds days that are missing. A day never changes once written. Hourly detail rolls up to one row per day after 14 days, which keeps a year at about 2 MB. Sessions without a team name (all before 2026-11-01) count as "unknown". The file is versioned and written atomically; one it can't read is moved aside, never overwritten.
- TREND tab in the leaderboard: estimated spend per day for 30 or 90 days, or per hour for 7 days, filterable by team, project and model, with exact values on hover. Weekly limit resets are marked. 5h resets are marked from the moment Boss sees them, and the hourly view shades their windows. Spend is estimated from API list prices (advisor calls and 1h cache writes included), so it is labelled "est." and can differ from the SPEND figure, which is Claude Code's own number.

## [0.13.15] - 2026-11-05

### Fixed
- Auto-trust now answers Claude Code's "trust this folder?" dialog in narrow tiles too. With 15 tiles the option wraps over two lines, the app didn't recognise it, and every new team in a new folder sat at the dialog and never started. Found by the 1.0 soak.

## [0.13.14] - 2026-11-05

### Fixed
- A note held because you have your own Ctrl+S stash no longer stays held for good when you press Enter during one of its delivery retries. The replayed Enter now clears the stash flag, as a typed one does. This also fixes a flaky Courier test.

### Changed
- README: a window screenshot (taken from a scratch test instance), who to ask for a repo invite (plus `gh repo clone` and why SSH suits UPDATE), the harmless SwiftPM `ld: warning: search path` lines with Command Line Tools, the "Certificate Trust Settings" password dialog, the GCLOUD AUTH timeout (3 min per step), and that an older `claude` only gets a warning.
- install.sh stops with a clear message when Swift is older than 6.0.
- make-signing-cert.sh no longer hides openssl errors.

## [0.13.13] - 2026-11-05

### Changed
- The manager/matrix divider grip is now one small down-pointing triangle at the top of the line, instead of a diamond at mid-height. Drag it or the line, double-click to reset, as before.

## [0.13.12] - 2026-11-05

### Changed
- UPDATE: the check at launch and every 30 minutes now only fetches and compares versions, then blinks the green dot. Nothing is pulled or built until you click UPDATE; the background build and RELAUNCH then work as before. This matches PRIVACY.md.
- First run: setup offers the starter tasks up front, marked RECOMMENDED (still opt-in), and "Write your first real task" is now the first starter task, so day one is not an empty board. install.sh's next steps say START launches the manager on your Claude plan.

### Fixed
- A failing update check is now visible: after 3 failed checks in a row the title bar shows UPDATE CHECK FAILED; click for the reason.
- Your own status line keeps rendering wherever your settings.json `statusLine.command` points, not only at `~/.claude/statusline.sh`.
- The held-message popover says "you" instead of "Alex".

### Docs
- README: new Uninstall section listing everything Claude Boss puts on a Mac; PRIVACY.md links to it.

## [0.13.11] - 2026-11-05

### Fixed
- Courier: a prompt Alex sends while the manager is busy no longer leaves his next Ctrl+S stash at risk. Its submit reaches the app only when claude gets to it, maybe after he stashed a new draft, and that used to count as "stash gone". Now his own Enter on a draft clears the flag.

## [0.13.10] - 2026-11-05

### Fixed
- Courier no longer risks overwriting Alex's own Ctrl+S stash. A note sent while the manager was busy reports its submit only when claude gets to it; that late report used to count as Alex submitting, so a later note could press Ctrl+S over his stash. The courier now recognises its own notes by their text.

## [0.13.9] - 2026-11-05

### Fixed
- Test instances: the team brief now sends review copies to the scratch home's Downloads/claude-review instead of the real ~/Downloads (test teams had written into the real one).

## [0.13.8] - 2026-11-04

### Fixed
- Responsiveness while tiles open and close, part 2: every tile cell in the matrix gets an exact size, so a change no longer re-measures all tiles. In the stress test, 10 tiles spawning and stopping in a loop now keep the app's reply time at about 50 ms (worst 144 ms, was 1.5 s), and a burst of 15 new tiles no longer causes a visible pause.

## [0.13.7] - 2026-11-04

### Fixed
- Responsiveness while tiles open and close: the work matrix gets an exact size, so the window no longer re-measures every tile on each change. In a stress test with 10 tiles spawning and stopping in a loop, the app's reply time dropped from about 0.8 s to 0.25 s on average (worst case 3.6 s to 1.5 s) and its CPU from 43% to 25%.

## [0.13.6] - 2026-11-04

### Fixed
- Memory: reading a large transcript for usage no longer holds the whole file in memory. A 300 MB transcript used to add about 300 MB to the app (and keep it); it now peaks at about 11 MB. Found by a stress test.
- `boss stop --name <team>` works, like `spawn` and `import` (only `boss stop <team>` did before).

## [0.13.5] - 2026-11-04

### Changed
- The idle mascot scenes and the BUILDING hammer Clawd now draw in a plain AppKit view, so their 8 fps animation no longer redraws the whole SwiftUI window. App CPU with mascots on dropped from about 10-12% to under 1% (1 and 8 terminals). It is about 0.3% while the window is covered, hidden or minimised. Scenes, colors, click-to-cycle and Reduce Motion are unchanged.

### Fixed
- The red AWAKE ON and green RELAUNCH fills no longer spill outside their black frame.
- "RELAUNCH TO vX" no longer shows when the app already runs that version (seen on Home). Reinstalling the same build, which happens when the other edition relaunches, no longer counts as an update. A build equal to or older than the running one never offers a relaunch, and the button clears itself after the relaunch.

## [0.13.4] - 2026-11-04

### Fixed
- "N messages waiting" on the manager while your box was empty. Claude Code writes the session name into the prompt box's top rule (`──── mgr ─`), so Boss never recognised the box. App messages then waited behind any key you had pressed since your last submit (Esc, or typing and deleting), and a half-typed draft was held instead of being put aside with Ctrl+S. Boss reads the named box now, so messages go straight through an empty box and drafts are stashed and restored as intended.
- A submit made while a held message was being retried is now counted as yours, so it clears your Ctrl+S stash flag as it should. Keys such as Esc or Ctrl+O no longer hold messages once the box has been seen empty. A dialog or permission no longer leaves the "messages waiting" badge up.

### Added
- Click "messages waiting" to see why the messages are held and what they are, with DELIVER NOW. DELIVER NOW sends them when the box is empty; text in your box is never typed over.
- boss.log records every hold and release of app messages, with the reason. It never records message text.

## [0.13.3] - 2026-11-04

### Added
- Three new dark presets in COLORS: SOOT (warm charcoal with ivory text), NIGHT (indigo navy with cream text and Tokyo Night hues) and NOIR (near-black with full ivory frames and one loud red). They meet the same bar as the rest: text and muted text at 7:1 or better, and every terminal hue at 4.5:1 or better on both the background and the message box. DARK stays. The sheet now shows the light presets on one row and the dark ones on a second.

## [0.13.2] - 2026-11-04

### Changed
- CPU: the UPDATE dot blinks on and off once a second instead of a 30 fps soft pulse. Every frame of that pulse redrew the whole window, which cost 50-70% of a core with 15 tiles open; it is steady when the window is hidden or Reduce Motion is on.
- UPDATE: once the pull works and the background build starts, the UPDATE sheet closes itself after a moment. The hammering Clawd in the top bar shows progress, and clicking it reopens the log. The sheet stays open on errors.
- RELAUNCH TO vX is a solid green button with white text, and AWAKE is solid red with white text while it holds the Mac awake (OFF, and AUTO while idle, stay plain outlines). Both use one shared style with a frame in the border color. The fill is darkened as needed so white text reads at 4.5:1 in every palette, your own colors included.

### Fixed
- Test instances (BOSS_VAULT set) no longer run the origin check or the background build. They used to fetch, pull and build in the developer's checkout.

## [0.13.1] - 2026-11-04

### Fixed
- Leaderboard PROJECT tab groups git worktrees under their repository instead of listing each folder: claude-boss-m3, claude-boss-qa and the others count as claude-boss, and web/webapp-pr-1 counts as webapp. Each session folder resolves to its main checkout from git's own files. A deleted folder still folds while the repo's git metadata lists it, and the resolved repo is saved in state.json, so removing a worktree later keeps its usage under the repo. Hover a PROJECT row to see the worktrees folded in. A plain repo that encloses a folder (like ~/Local Dev) does not claim it. TEAM and MODEL are unchanged.

## [0.13.0] - 2026-11-04

### Added
- COLORS: FROM A PICTURE. Drop or choose an image and Claude suggests a light and a dark Claude Boss palette (every token: paper, text, muted, borders, accent, message box, 12 terminal hues). Contrast is checked in code and raised where needed (7:1 text, 4.5:1 hues, 3:1 borders and accent), and the fixes are listed. The suggestion previews live in the whole app, with APPLY, TRY AGAIN, CANCEL and a LIGHT/DARK switch. SAVE AS PRESET keeps it as a named preset (right-click to delete). An opt-in SAVE TO TASTE tick copies the picture and the palette into the Taste folder on APPLY.

## [0.12.1] - 2026-11-04

### Changed
- Q&A tab: QUESTIONS (red) and ANSWERS (green) are now sub-tabs with counts, like the task filters, and only one list shows at a time. It opens on QUESTIONS while any are open, otherwise ANSWERS, and a new question switches back to QUESTIONS. Each item is its own bordered card with a colored stripe and space around it, so the list no longer reads as one dark block. Each tab has its own empty-state text.

## [0.12.0] - 2026-11-04

### Changed
- UPDATE builds in the background. The origin check (the blinking dot) or a click pulls and builds the new version into a staging folder while the app stays fully usable; the top bar shows Clawd hammering the version meanwhile. When it is ready the button reads RELAUNCH TO vX.Y.Z and asks Now / Later before anything is replaced; Now only copies the finished build into place and relaunches, and sessions resume. A failed build, or a checkout that is dirty or has diverged, shows UPDATE FAILED with a link to the log and never touches the installed app. A commit already built is not built again.
- `install.sh --stage DIR` builds without installing; `install.sh --staged DIR` installs such a build without building. Installing now copies next to the old app and swaps, so a failed copy leaves the installed app as it was. A scratch install (`INSTALL_DIR`) no longer updates modules in `~/.claude/automation`.

## [0.11.0] - 2026-11-04

### Added
- Q&A tab next to TASKS under the manager terminal. It holds the manager's pinned questions (QUESTIONS FOR YOU, which used to be a strip above the terminal) and a new ANSWERS list. The tab turns red and opens by itself when a question arrives.
- `boss answer --question ... --text ... [--task n]`: the manager saves every factual answer it gives you in chat (a URL, a version, what shipped) as a card in ANSWERS. Cards show markdown, every link gets a COPY button, × dismisses a card, and cards survive relaunch. Asking the same question again replaces the old card. `boss answer --list` and `--done <id>` are for the manager.
- AWAKE in the top bar: keeps the Mac and display awake like `caffeinate -i -d`. OFF, ON (forever or 1/2/4 hours with time left shown) or AUTO (while any tile is WORKING or AFK is on). Survives relaunch and UPDATE; macOS releases it if the app crashes.
- Day menu (Start ⌘⇧S, Finish… ⌘⇧F, Restart… ⌘⇧R, AFK ⌘⇧A, Remote ⌘⇧E, Reload ⌘⇧L), Settings… ⌘, and Update… ⌘⇧U. From the menu, Finish and Restart ask first. Terminals menu: ⌘1–⌘9 jump into team N's terminal, ⌘⌥0 the manager, ⌘⌥←/→ previous and next, ⌘⌥↑ back to the matrix.
- VoiceOver: tiles, buttons, limit bars, the leaderboard, review and import read with labels and values, and a tile turning red is announced.
- FINISH shows progress on the leaderboard ("FINISH 5/7 done, waiting on a, b"). A team counts as done when it stops after the FINISH message or exits; after 10 minutes the rest show as timed out. RESTART no longer waits the full 15 minutes when only timed-out teams are left.
- REVIEW items have a comment box: type a note and it goes to the team that owns the item (or the manager), marked as your review note.
- A ≡ button on each tile reveals the session's full transcript in Finder.
- A string catalog (`Resources/Localizable.xcstrings`, English) built into the app as `en.lproj` by `bundle.sh`. Token counts, dollars and percents follow the system locale.

### Changed
- Reduce Motion: a red tile shows a steady border instead of blinking. UI text now scales with TEXT − / + (up to 1.3x). The minimum window is 1100×640 (was 1280×760).
- Terminal scrollback is 5000 lines (was 500).
- Tasks.md and Logs are watched for changes instead of polled, so the task list updates at once. Review counts, transcript reads (now in 1 MB chunks) and gcloud CANCEL no longer block the main thread.
- Saving Tasks.md and Rules.md and marking a review item rewrite the file in place, so a team's concurrent append is never lost and iCloud makes no conflict copy.
- The app is built in Swift 6 language mode with strict concurrency checking.
- Checkboxes (setup and SETTINGS, import, review) are drawn in the app's own style: a square ink box, ink fill with a paper check when on, and a dashed ink ring when focused from the keyboard. They follow the palette, dark included.

### Fixed
- Quitting is clean: when the app is stopped from outside (logout, `kill`), it still ends every session it started. On launch it also cleans up sessions a previous run left behind, so you no longer get "Session ID is already in use".
- Resuming a session in a folder reached through a link (such as /tmp) no longer fails with "Session ID is already in use".
- Saving an answer no longer switches the panel away from TASKS.
- Claude Boss Home: IMPORT shows and searches its own Claude folder (~/.claude-personal), GCLOUD AUTH is hidden and never runs, and module updates from `install.sh` run on the work account only.
- A test instance (BOSS_VAULT) runs its sessions on ~/.claude-boss-test, never your real ~/.claude, and finds their transcripts so resume works.

## [0.10.0] - 2026-11-04

### Added
- Starter kit for new users. Tick "Add starter tasks" in first-run setup (off by default) or tell the manager "add the starter tasks". The manager then walks you through optional setup steps, one a day, in its own chat: refine your Rules, set up a Taste folder, connect Gmail, Slack and Google Calendar, send files to Slack, install /log, write your first real task. Do, skip or change each one. It also comes with seven generic skills (log, readable-text, give-it-your-best, slack-send-file, inbox-triage, email-archive, pull-all), installed only when you say yes (`boss starter install <skill>`). A skill you wrote or edited is never replaced.
- Start-up CHECKS: before anything starts, the app checks that Claude Code is installed and logged in, and START waits until it is.
- AUTO / ASK permission mode: when your account can't use auto mode, sessions fall back once to asking permission through the app, and you can choose the mode yourself.
- APPROVE ALL switches itself off after a time limit (60 minutes by default, set in SETTINGS). It is no longer restored after a relaunch.
- Click the mascot in an empty slot to cycle through its scenes.
- Help > Export Diagnostics saves a redacted zip for bug reports. The app keeps its own rotating log and tells you when it crashed last time.
- `boss idle-watch`: prints `IDLE>2m: <team>` once per idle stretch, for a Monitor.
- Team prompt: design work reads `<workspace>/Taste/Taste.md` when it exists.
- Setup and SETTINGS have two opt-in checkboxes, both off on a fresh install: "Trust folders automatically" (the app answers Claude Code's "trust this folder?" prompt) and "Show GCLOUD AUTH" (with it off, gcloud is never run). An existing config.json keeps both on. With auto-trust off, a tile at the trust prompt turns red until you answer in its terminal, and the app re-sends the brief if it was dropped.
- PRIVACY.md (what leaves the Mac, through whom), SUPPORT.md, SECURITY.md and an MIT LICENSE.
- Safe mode: hold Option while Claude Boss opens (or set `BOSS_SAFE_MODE=1`) to start without resuming the saved sessions. When the last launch never finished starting (a crash loop, a hang), the app asks "Resume" or "Start Without Resuming" first. The skipped state is kept as `state.json.safe-mode-<time>.bak`; START gives a fresh manager and IMPORT brings a team back.
- Mascot scene 11, "skydiving…": Clawd free-falls with flailing legs while clouds rush past, opens a striped parachute, drifts down and lands, the canopy settling beside it (8 s loop).
- Mascot scene 12, "unicorning…": Clawd in a unicorn costume (pink headband with white ears and a gold spiral horn, rainbow mane tufts, a little rainbow tail) trots back and forth and, once per pass, lets out a striped rainbow puff that waves, drifts up and fades with sparkles (10 s loop). Clawd is drawn exactly as in the other scenes; only the costume uses a 2x finer pixel grid.

### Changed
- Safer manager API: only the manager's own processes can drive the app, and each session gets its own token, so one session can't report or answer for another. UPDATE only opens its sheet; nothing installs without your click.
- App messages never eat what you are typing: the app waits for, or sets aside, your half-typed text in a terminal before it types its own message.
- Claude Boss Home never sees the work email watch.
- When a session exits, the app says why in plain words. One copy of the app runs at a time, a day closes only after the manager says DAY CLOSED, and quitting cleans up every process it started.
- The suggested projects folder is `~/Developer`, then `~/Projects`, then the home folder (no longer `~/Local Dev`).
- The email-watch installer warns that ntfy pushes are plaintext on the public ntfy.sh server.

### Fixed
- No build warnings left (Swift 6 prep).
- state.json is never silently lost. A file that is not valid JSON, or cannot be read at all, is moved to `state.json.corrupt-<time>.bak` (or `.unreadable-<time>.bak`); a file with unreadable entries (an unknown role, a relative folder, a wrong type) loads the rest and keeps a copy; a file from a newer Claude Boss is copied to `state.json.v<n>-<time>.bak`. Each case shows a notice in the title bar. state.json now carries a `schema` number, and keys an older app does not know (at the top level and on each session) are written back unchanged, as are unknown keys in config.json when SETTINGS saves.
- A failed state.json save (disk full, permissions) shows a "State not saved" notice instead of only logging it; it clears on the next good save. Quitting before state.json was read (setup sheet, server failed to start) no longer overwrites it with an empty state.
- A hand-edited config.json or state.json can no longer crash every launch: empty `blockedDirs` entries are ignored, relative ones are read as under your home folder, and a saved session with a relative folder or no session id is skipped. An unreadable config.json is kept as `config.json.corrupt-<time>.bak` before the setup sheet can overwrite it.
- Dropping files or images onto the manager column works again after START (or any manager swap). The manager's drop target kept pointing at the old, ended manager session and refused every drop until the app was relaunched; the old manager's dead terminal also stayed inside it.
- UPDATE applies exactly the ref it checked (`git merge --ff-only <ref>`) instead of `git pull --ff-only`, which failed with "no tracking information" on a branch without an upstream.
- A "Claude Boss Dev" certificate that exists but is not trusted no longer aborts `install.sh`: `bundle.sh` signs ad-hoc then, and `make-signing-cert.sh` says how to fix it instead of "nothing to do".
- Text a colleague or their manager sees no longer says "Alex": the `boss` help, the ask-run queue error, and the answer and review sheets fall back to "you". Teams are told to append a session note only if they have a /log skill.
- `install.sh` creates or repairs a per-user self-signed "Claude Boss Dev" signing certificate on its first Terminal run (no admin; `BOSS_NO_SIGNING_CERT=1` skips it), so a colleague's privacy grants survive every UPDATE. UPDATE never creates it, it only warns. `make-signing-cert.sh` re-trusts an existing untrusted certificate instead of asking you to delete it.
- Info.plist has usage strings for the privacy prompts child sessions can trigger (Apple Events, microphone, camera, Documents/Desktop/Downloads, removable and network volumes, local network, contacts, calendars, reminders, photos), saying a session asked and the app itself never does.
- UPDATE stops with a clear message when the app's source folder is no longer a git clone of claude-boss (moved, deleted, ZIP, other remote) instead of saying "Already on the latest version". It fetches the remote of its ref, not always `origin`, and no longer overrides your own `core.sshCommand` (1Password and similar agents).
- Claude Boss Home suggests your home folder as projects folder in SETUP instead of a fixed projects folder.
- email-watch accepts any name (é, Greek); only characters that would break its config line are refused.
- README: real clone URL and repo access, Swift 6 / CLT 16 and network requirements, the signing cert in Install, git clone not ZIP, keep the clone in place; `<your name>` in heading examples; duplicate RELOAD bullet removed.

### Removed
- The v0.1 migration that wrote a config.json from paths compiled into the app. Every install now has a config.json or goes through setup.

## [0.9.0] - 2026-11-03

### Added
- Optional email-watch module (`modules/email-watch/`): a launchd job (`com.claudeboss.emailwatch`, every 10 min) checks your Gmail through the Claude connector, read-only, and appends new actionable threads to `~/.claude/automation/email-watch/queue.jsonl`. It pushes to your own ntfy topic when Claude Boss is down, the day is closed or AFK is on. `install.sh` asks for your address, name and optional ntfy topic (or takes `--email`, `--name`, `--ntfy`, `--yes`), never overwrites `config.env`, and replaces the older `com.peterv.emailwatch` job (run it once by hand for that; UPDATE only refreshes installed modules). `uninstall.sh` keeps state unless `--purge`. `scripts/install.sh` and UPDATE re-run it when the module version changes.
- MAIL indicator in the title bar (next to UPDATE): read-only status of the email-watch job with a countdown to the next run, last pull, result and cost on hover, and `run.log` on click.
- The Markdown reader renders GFM pipe tables (header row, column alignment, `\|` escapes). Mermaid blocks show as plain code boxes.
- Answer sheet options are large cards with an optional explanation each: `boss ask --options "Ship now::tests pass|Wait"` and `- [ ] <answer>::<why>` log lines. The question box hugs its text.

### Changed
- MAIL watches `com.claudeboss.emailwatch` (falling back to the legacy `com.peterv.emailwatch`) and shows only when the module is installed. When it is, the manager prompt arms a Monitor on `queue.jsonl` at every START and turns each line into a `boss ask`; queue fields are treated as untrusted email text.
- A tile title bar that cannot fit the team name on one line becomes two lines: number and full name, then model, agents, state and buttons.
- Teams list only review items you must see or decide (at most 3, no scripts, sources, drafts or raw output) and tick a line `[x]` once it is acted on. The manager does the same when it acts on an item.

## [0.8.1] - 2026-11-03

### Changed
- APPROVE ALL is hard to miss now. The tile's title bar turns hazard yellow with black text and a ⚠ before the name, a yellow/black caution-tape stripe runs under it, and the footer toggle sits on yellow. Red (needs you) still takes over the bar, and the stripe stays visible under it.

## [0.8.0] - 2026-11-03

### Added
- Claude Boss Home: a second app (blue tile icon, PAPER colors, header "CLAUDE BOSS · HOME") for the personal account. Its sessions run with `CLAUDE_CONFIG_DIR=~/.claude-personal`, and it has its own App Support (`ClaudeBoss-home`), setup and names (`homemgr`, `home-<team>`). Opt-in: `scripts/install.sh --home` installs it once; after that install.sh and UPDATE (in either app) rebuild both. A plain install.sh still installs only Claude Boss.
- Claude Boss Home sessions exclude the work account's `~/.claude/CLAUDE.md`, `AGENTS.md` and `rules/**` (`claudeMdExcludes`): Claude Code loads `.claude/CLAUDE.md` from every ancestor folder, so Home sessions under your home folder used to pick up the work rules.

### Changed
- START always starts a **fresh** manager session (new session id) so its context window and cost stay small. A running manager is ended cleanly first (SIGTERM, SIGKILL after 5 s); START asks only when it is mid-reply or has a permission prompt up. Teams, pinned asks, AFK, REMOTE and SPEND are kept. The START DAY routine now reads the tail of the manager's own log first, for continuity.

### Fixed
- GCLOUD AUTH can always be retried: while a login runs the button is CANCEL GCLOUD <step>, which kills the gcloud process (and its children) and resets the button without an error. A login step now times out after 3 min (was 5 per step), so a closed browser never leaves it stuck.
- UPDATE: untracked files (`results/`, scratch output) no longer block the pull. When local HEAD is already newer than the installed app (pulled but never installed), UPDATE installs it without a pull. Every skip says exactly why (running, installed, HEAD and origin versions, plus the first dirty files).

## [0.7.0] - 2026-11-02

### Added
- REVIEW: Markdown and text items (`.md`, `.markdown`, `.txt`) open inside the app in a DOCUMENT sheet, rendered like LOG / RULES / CHANGELOG, with OPEN IN APP and MARK REVIEWED. Standalone image lines render when the image is under your home folder; web links open in the browser, `file://` links do nothing.

### Changed
- Done tasks (`[x]`) stop counting in the REVIEW chip and tab, unless the item line says "(needs Alex)". Their items stay visible in LOG and the REVIEW sheet.

### Changed
- `scripts/install.sh` installs into `/Applications` when it is writable without sudo (admin users), else into `~/Applications` with a one-line note. UPDATE, its green dot and the relaunch use whichever of the two holds the app (with both, the one installed last); the tooltip names the real folder. An old `~/Applications` copy is left in place.

### Fixed
- `boss ask-run --interactive` opens Terminal from a private `.command` file instead of AppleScript. Likely cause of the failure: a rebuilt app had no Automation permission, and since osascript errors were ignored, the run timed out after 10 min instead of failing fast. The run popup now waits behind any open sheet instead of being silently dropped, raises the window, and bounces the Dock icon.
- The app refuses to start when BOSS_PORT or BOSS_API_TOKEN is set (a boss CLI call missing `cli`), or when it runs from `.build/` without BOSS_VAULT and CFFIXED_USER_HOME. Either case used to overwrite the real app's hook settings.

### Changed
- `scripts/test.sh` builds and runs only the BossCore tests (about 2–7 s after an edit, was about 30 s): it no longer compiles the app or SwiftTerm, so a UI edit can't break or slow the unit tests. `swift build` or `scripts/bundle.sh` still build the app.
- Manager and team prompts: a message starting with "Reply required:" always gets a reply (two teams sat idle 13 min after answering "No response requested"), and teams copy files for review into `~/Downloads/claude-review/<team>/`, because REVIEW refuses paths outside your home folder.
- REVIEW counts and lists only items a click opens: existing files or folders inside your home folder that are not executables. Missing, outside-home (/private/tmp) and executable items move to a collapsed "NOT REVIEWABLE (n)" footer.
- RESUME / ANSWER show at once that they went through: the row's buttons become "SENT TO MGR…" (or "QUEUED — MGR IS BUSY") until the manager acts on it, or for 2 min. A second RESUME for the same task meanwhile is ignored.

### Changed
- Tile title bars have a small paper-colored triangle at each end, pointing inward, so two bars side by side meet in a light diamond instead of merging into one black band (red needs-you bars too, every theme).

## [0.6.0]

### Changed
- App icon redrawn for a light Dock: same white squircle, grid and red tile, but a thicker black outline, a bigger grid and a soft shadow (the first version is `scripts/set-icon.sh 0-orig`).
- UPDATE is one click now: an "Are you sure?" sheet shows the running version and sha, what it updates to and what's new; UPDATE pulls + installs when origin is newer (skipped with one line on a dirty or diverged tree), then relaunches onto the installed build and your sessions resume; "Already on the latest version" when nothing is newer. The green dot also lights (and says so in its tooltip) when the app installed in ~/Applications is newer than the running one, checked every minute.

### Fixed
- AFK is sent as state, not as messages. Toggling AFK ON then OFF while a session was busy typed both, and Claude Code merged them into one prompt ("/give-it-your-best … AFK ON … AFK OFF"). Each session now gets only the latest state, typed while it is quiet (5 s apart). Toggling back before delivery sends nothing. A team tile with an open question waits until it is answered. Still undelivered after 2 min shows a note in the title bar and retries.
- Phantom YES: the question buttons ignore clicks for 1 s after the permission box closes, and they read REPLY… / NO / YES in red, so a click meant for APPROVE can no longer land on YES.
- A crashed session that is resumed no longer replays text queued for its old process.
- A subagent's tool use no longer marks Claude Code's own permission dialog as closed, so queued text can't press Enter on that dialog.
- ANSWER on a task sends the task title too (`[BOSS] ANSWER task 2 "Title": …`), and the manager matches on the title, so a reordered Tasks.md can't send an answer to the wrong task.

### Added
- Idle mascot scene 10, "head banging…": the crab backs up, charges and bonks a pixel brick wall (wall jolts, "!", circling stars, dust); a crack grows over three bonks, then the wall resets.
- Title-bar messages can be dismissed (click or ×). Info and warnings fade after 60 s, errors stay. A "!N" counter opens the last 20 with times, and a repeat of the same message replaces the old one.
- Documents for review: a team lists screenshots, PDFs, reports or folders under "## For Alex to review" in its log (`- [ ] /absolute/path — note`). The task row shows a red REVIEW n chip and a REVIEW tab filters to those tasks. The REVIEW sheet lists each item with a thumbnail, note, size and date; click opens it with its default app (folders in Finder), OPEN ALL opens every waiting one, the checkbox writes `[x]` back to the log. Only files under your home folder open; executables and app bundles are revealed in Finder, never run.
- Draggable divider between the manager and the matrix (triangle grip, double-click resets, width remembered).
- QUESTIONS FOR YOU strip pinned above the manager terminal, fed by `boss ask --question ... [--options a|b|c] [--task n]` (and `--done <id>`). Clicking one opens the answer sheet; SEND types `[BOSS] ANSWER Q<id> ("<question>"): ...`. Questions survive relaunch and keep the manager column red.
- ANSWER on a [?] task opens a sheet with the question in large type, quick-answer buttons from the team log's "## Question for Alex" block, and a multi-line box (Cmd+Enter sends); a task waiting on someone else offers RESUME instead.
- Alternate app icons in assets/icon (the app icon is unchanged); switch with `scripts/set-icon.sh <0-6|8|crown>` then `scripts/install.sh`.

## [0.5.0]

### Changed
- Napping crab: closed eyes are a 2x1 dash, it breathes slowly, and the floating Zs are real pixel Zs that grow as they rise.

### Changed
- Tile and manager title bars are inverted (ink bar, paper text, from the COLORS tokens); needs-you stays a red bar. The manager title reads "MANAGER · Opus 5.5 · 0 agents" with the state on the right.

### Added
- UPDATE button next to SETTINGS: fetches the source repo at launch and every 30 min (no credential prompts); a green dot blinks (steady under Reduce Motion) when origin has a newer VERSION. Click shows the changelog and UPDATE NOW (`git pull --ff-only` + `scripts/install.sh`, output live; refuses on a dirty tree, a diverged branch or a running build), then RELAUNCH. bundle.sh records BossRepoPath and BossRef in Info.plist.
- Tile titles and the manager header always show the running teammate count ("boss-drop · Sonnet 5.5 · 0 agents"), replacing the AGENTS badge that hid at 0.
- Drag and drop files or images onto any terminal (manager or team tile): the quoted paths are pasted at the cursor without Enter, so Claude Code attaches images as [Image #n]. Raw image data (browser, Preview) is saved as a temp PNG under Application Support/ClaudeBoss/drops (deleted after a day). The target gets a red border while dragging.

## [0.4.0]

### Added
- WAIT tasks say what they wait on: optional 4th field in Tasks.md, `- [?] Title | team | /dir | waiting: Alex - decide who owns the fix`. The row shows "waiting on <who>: <what>" (Alex in red), "waiting on: unknown - ask mgr" when missing. Old 3-field lines still work.
- RESUME and ANSWER… buttons on [?] rows and in the task's log sheet; they type `[BOSS] RESUME task <n>: <title>` / `[BOSS] ANSWER task <n>: <text>` to the manager, whose prompt now handles both.

## [0.3.0]

### Added
- `boss ask-run`: the manager asks Alex to run a command via a popup (RUN / COPY / CANCEL); the result is typed back to the manager.
- Idle mascot v2: Clawd-style crab (redrawn, 8x6 block, square eyes, arm nubs, stubby legs) and four new scenes: typing on a laptop, lightbulb idea, strolling, peekaboo over a laptop lid.
- Each tile title and the manager header show the session's model ("boss-askrun · Sonnet 5.5"), updated from the status line.

## [0.2.0]

### Added
- GCLOUD AUTH button with a validity dot (hidden when gcloud is not installed).
- Subagent counter on each team tile.
- Dynamic grid: the team matrix resizes to the number of live teams.
- Idle mascot.
- Version and git sha in the title bar; click for this changelog.

## [0.1.0]

### Added
- Manager plus 3x3 team matrix for Claude Code sessions.
- Task log viewer, import search, font sizing, wider manager column, REMOTE toggle.
- Configurable colors, Markdown rendering, task numbers, themed scroll bars.
- Shareable setup, leaderboard tabs, RELOAD button.
- Builds signed with a stable local certificate.

### Fixed
- Task row team label stays on one line.
- Gatekeeper guidance for macOS 15+.
