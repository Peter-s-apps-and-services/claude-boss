# Decisions made while building v0.1 (Alex was AFK)

Each decision is reversible. "Undo" says how.

1. **Name: "Claude Boss".** I used it as a placeholder in the mockup, and Alex approved the mockup. Undo: rename it in `Package.swift`, `scripts/bundle.sh` and `TitleBar`.
2. **Terminals are ink on ivory, like the rest of the app** (this replaced dark terminals on Nov 1).
    - **Background:** one token, `Theme.paper` = `#F1EAD8`, shared by the chrome and every terminal. `#F7F3E8` still read as white.
    - **Ink:** `#141413`, 15.4:1 on paper. Secondary text `Theme.mute` = `#4A4740`, 7.7:1. The old `#8A8780` was 3:1.
    - **Claude Code's theme:** sessions get `"theme": "light"` through the per-session `--settings`. Alex's global theme is untouched.
    - **Contrast floor:** Claude Code's grays are RGB and its faint text blends toward the background, so `minimumContrastRatio = 7` (WCAG AAA) darkens any glyph below 7:1 at draw time.
    - **ANSI palette:** darkened for ivory. Yellow is amber, white is gray, and both grays are 7.7:1.
    - **Borders:** one weight, `Theme.line` = 2pt ink, between every grid cell, column, header and footer. List rows use the quieter `Theme.rule` hairline. There's no frame around a terminal inside its tile.
    - Undo: `Theme.swift` plus the `theme` key in `sessionSettingsJSON`.
3. **The manager's "chat" is its real terminal, not a separate message feed.** You type to the manager directly, and it can show prompts and permission dialogs. Undo: a feed view built from `boss peek mgr`.
4. **Red means you're actually needed:** a permission request, `NEEDS-HUMAN:`, or being stuck at startup. An idle tile that has finished its work is **not** red, because that would be noise all day.
5. **Approve / Deny / Always come from a PermissionRequest hook held open until you click**, for up to 24 hours. After that, Claude Code falls back to its own terminal prompt. "Always" passes Claude Code's own suggested rules back.
6. **"Approve all" is implemented in the app, not with `bypassPermissions`.** Bypass would put that session in a different messaging class, so messages from the manager would be held for approval.
7. **The manager lives in `~/Local Dev`.** That folder's memory and CLAUDE.md already know every project. It sees the vault through `permissions.additionalDirectories` in the session settings (not `--add-dir`, which raises a trust dialog since Claude Code 2.1.326).
8. **The project registry is the vault's `Projects/*.md` plus `~/Local Dev` folders.** The manager must mark a task `?` and ask you instead of inventing a project. This was observed working in testing: it asked about "Improve UI" and "Create new app".
9. **Tokens exclude cache reads.** They're about 10% of the price and would dwarf everything else. Spend uses Claude Code's own `cost.total_cost_usd`, which is a list-price estimate.
10. **Usage covers sessions that Claude Boss launched today**, not every Claude session on the machine. The 5h and weekly bars are account-wide anyway.
11. **The task file is markdown checkboxes in the Obsidian Tasks style** (`[/]` running, `[-]` cancelled), plus `[?]` for waiting on you. Malformed lines are shown in red, never silently dropped.
12. **FINISH sets `dayClosed`.** The next launch starts a fresh day. Without it (a crash or a plain quit), the next launch resumes every tile.
13. **`boss peek` reads the screen plus the last 80 history rows** (M3, Q30; it used select-all before, which copied the whole buffer and cleared your selection). Wrapped rows are joined like a copy would join them (`joinScreenRows`).
14. **The manager's model is left at your Claude Code default.** It picks a model per team with `--model`.
15. **I added a token-protected `/api/action` (start|finish|restart|afk) and `/api/snapshot`** for testing without clicks. They're also handy for Raycast or a hotkey later.
16. **The project folder is `~/Local Dev/claude-boss`, git-initialised, nothing committed, no GitHub repo.** Per your rules, I don't commit or create repos without asking.
17. **After the independent review:**
    - The tokens are split, so only the manager can drive the app.
    - The Personal-folder guard compares canonical paths, case-insensitively.
    - App-typed messages (FINISH, AFK) wait while a dialog may be on screen, so they can never press Enter on a prompt you haven't seen.
    - Permission requests queue in arrival order, and one whose client went away clears itself.
    - `PostToolUse` is hooked so red clears after you answer in the terminal.
    - A crashed tile is red and has ↻ resume.
    - SPEND persists per session for the day.
    - The status-line token moved off the curl command line into a 0600 file.
18. **A new calendar day without FINISH** resumes yesterday's teams, so their progress is kept, and starts a **fresh** manager with START DAY. If the app was left open overnight, it doesn't auto-restart at midnight. Press START in the morning.
19. **Not done: spend per model.** Claude Code reports cost only per session. Per model shows tokens only.
20. **Who may drive the app: the manager's process tree, not a token (Q16, superseded the manager token).** A `boss` API call must come from a process under the manager session (its PTY shell, which execs claude, or any descendant). The server finds which process holds the client end of the loopback TCP connection (libproc fd scan of the manager tree, `ProcessTree.ownsConnection`; the root pid is kept with its start time, so a reused pid never matches). A token in an environment can be copied; the kernel's fd table cannot. The manager's own children still inherit the right (a team that talks the manager into running a command is a confused deputy, not stopped here).
21. **After the second review:**
    - A NEEDS-HUMAN question is stored apart from the tile state, so a later permission request can't erase it.
    - `idle_prompt` unsticks sessions where you pressed Esc or denied in the terminal.
    - Spend resets at midnight while the app is open.
    - A fresh manager is told about AFK.
    - A clean `/exit` no longer shows as a crash.
    - RESTART doesn't wait 15 minutes when the manager is dead.
22. **Rules, skills and MCPs viewers, plus in-app editors (boss-viewers).** The strip under the manager terminal reads `EDIT RULES · TASKS.MD | RULES · SKILLS · MCPS`. Each one opens a sheet inside the app.
    - EDIT RULES and TASKS.MD are plain-text editors with Save and Cancel. The file is re-read every time the sheet opens. Save refuses (red message) if the file changed on disk since then, so the manager's or Obsidian's newer edits are never overwritten. A file that can't be read is never saved over. Undo: restore `NSWorkspace.open` in `ManagerColumn`.
    - RULES shows `Rules.md` and `~/.claude/CLAUDE.md` read-only. `@`-imports are not expanded.
    - SKILLS lists `~/.claude/skills`, claude.ai-synced skills (`skills/synced/<bucket>`), and the skills of plugins that are both installed and set to `true` in `enabledPlugins`. Project-level `.claude/skills` are skipped, because they differ per team folder.
    - MCPS runs `claude mcp list` through the session login shell, with the app's account (`CLAUDE_CONFIG_DIR` unset in the work app, `~/.claude-personal` in Home). It is the only source that also lists claude.ai connectors. It pings servers (about 7 s) and is killed after 60 s. It never writes MCP config.
    - Added a TODO filter tab, so a queued task shows outside ALL. WAIT still means `?` only.
23. **Import session (boss-import).**
    - The button sits on the first free slot, not in a header, because that slot is where the session lands. It opens a sheet; picking a session asks for a team name (suggested from the folder) and a task (default: the session's title).
    - The title is the session's `/rename` title, else Claude Code's AI title, else the first typed prompt. Only the first 512 KB of each transcript is read, because they reach 80 MB. The list is the newest 60 sessions by file modification time, which is also "last activity".
    - The tile resumes with `--resume <id> --name <team>` and the team system prompt, plus a `[BOSS] IMPORTED` first prompt that repeats the full team rules (`importBrief`). A resumed session with a long history largely ignores `--append-system-prompt`: ai-url-labler asked Alex plain questions without `NEEDS-HUMAN:`, so its tile never went red. The brief is one line, because the trust-prompt fallback types it into the terminal, where a newline would press Enter. Tiles are keyed by session (`.id`), not by slot: a tile moving into a closed tile's slot otherwise showed the dead terminal. `--name` is now passed on every resume; for Boss's own sessions it is the same name again.
    - The tile keeps the session's original `cwd`, not the symlink-resolved path, because the transcript folder is named after it and `launch` falls back to a fresh start when it can't find the transcript.
    - "May be open elsewhere" means the transcript changed in the last 2 minutes. The sheet asks for a confirm tick and `boss import` refuses without `--force`. A session already in a tile is always refused.
    - The manager is told to use `boss import` only when Alex asks.
24. **YES / NO / REPLY on NEEDS-HUMAN tiles (boss-answer).**
    - The red NEEDS YOU box on a team tile shows the question with YES, NO and REPLY… buttons. REPLY… opens a one-line field with SEND (Enter also sends) and ×.
    - A click types the answer into that session's own terminal through `Session.type`, as Alex's keystrokes plus Enter, and clears the red at once. It never goes through mgr or SendMessage.
    - The buttons appear only for an open NEEDS-HUMAN question, never for a permission request, a terminal dialog or a crash: there, typed text could answer the wrong prompt.
    - `typedAnswer` (BossCore) turns newlines and control characters into spaces, because a newline would press Enter mid-answer and Esc or Ctrl-C would drive the TUI. An empty answer sends nothing.
    - Open questions are saved per session id in `state.json`, written whenever a question opens or a prompt is submitted, and restored on relaunch. Before this, a relaunch showed a waiting tile as IDLE. Known edge: if a resume falls back to a fresh start, the saved question stays until the first prompt clears it.
    - Skipped buttons in the manager column, because it has no waiting list.
25. **Configurable colors (boss-colors). This supersedes the fixed colors in #2.**
    - **COLORS** in the title bar (next to TEXT -/+) opens a sheet with:
        - Seven presets. Light: IVORY (the old look, byte for byte), PAPER (cool near-white) and SEPIA. Dark, on a second row: DARK, SOOT (warm charcoal + ivory), NIGHT (indigo + cream, Tokyo Night hues) and NOIR (near-black, full ivory frames). The three newer dark presets were picked by Alex from five mockups (boss-dark, 2026-11-04). Every hue is at least 4.5:1 on the background and on the message box, and frames are at least 7:1.
        - Native pickers for the core colors: Background, Text, Muted text, Borders, Accent (needs you) and Message box.
        - Pickers for the 12 terminal hues.
        - RESET TO DEFAULT (Ivory).
        - Text and Muted text show their contrast on the background, and Message box shows the contrast of text on the box. Each turns red with "BELOW 7:1" under 7:1.
    - Changes apply live everywhere. The palette is stored in UserDefaults (`palette`, JSON) and restored on launch. Garbage falls back to Ivory.
    - **One source of truth.** `ThemeStore.palette` is @Observable. The `Theme.*` colors are computed from it, and `Store.applyTheme` restyles every terminal and sets the native light or dark appearance. No color literal is left outside the presets in `BossCore/Palette.swift`.
    - **Claude Code runs with `"theme": "light-ansi"` for every preset** (per-session `--settings` only; the global theme is untouched).
        - That theme draws everything from the 16 ANSI slots, so the palette controls Claude Code's own colors too: the user-message box, prompt rules, diffs, syntax highlighting and spinners.
        - The palette assigns the slots by role: 0 is text, 7 is the user-message box and prompt rules, 8 is muted text, and 15 is the bash-message box (half way from the message box to the background).
        - DARK therefore needs no `dark-ansi` switch. Switching would need Claude Code to reload its settings file, which is not verified, and would not be live.
        - Verified on Claude Code 2.1.316 by counting escapes in a raw pty capture with a code block and a diff:
            - Under `light`: 43 truecolor foregrounds and 3 truecolor backgrounds. The user-message row is `48;2;240;240;240`, the bluish-white box.
            - Under `light-ansi`: the row is `ESC[47m` (slot 7).
            - The only truecolor left is the transient "thinking" spinner label, `rgb(153,153,153)`. The 7:1 floor still applies to it.
    - The 7:1 drawing floor (`minimumContrastRatio = 7`) stays, so a hue or custom color picked below 7:1 is drawn darker (or lighter on Dark) than its swatch. Ivory's three bright hues are 4.18–4.44:1 on ivory, kept exact for byte-for-byte Ivory. The other presets hold all hues at 4.5:1 or more.
    - Alex's status line uses ANSI green and blue only, so it follows the palette.
    - Test hooks on the manager-token `/api/action`: `{"action":"palette","preset":"dark"}` and `{"action":"colors"}` (toggles the sheet).
    - `/api/snapshot` captures an open sheet and reports `visible` and each terminal's real background and foreground. Terminal pixels come out blank when the window is occluded, because SwiftTerm pauses drawing then.
    - Undo: `git checkout` Theme.swift, ColorsView.swift and the `theme` key in `sessionSettingsJSON`.
26. **Task numbers and themed scroll bars (boss-tasklist).**
    - Each task gets `TaskItem.number`: its 1-based position among the real tasks in Tasks.md, which is also its priority order. Headings, prose and unreadable lines get no number. It is set at parse time, so a task shows the same number under every filter tab. The row shows it before the checkbox in muted mono, right-aligned to the width of the largest number.
    - Scroll bars: `main.swift` writes `AppleShowScrollBars = WhenScrolling` into the app's own defaults domain before any window opens. It shadows Alex's global "Always" (or the legacy bars a connected mouse brings) for Claude Boss only, and covers every NSScrollView, TextEditor included. `register(defaults:)` would not work, because that domain ranks below the global one. Verified with a probe binary: "Always" in the app domain gives legacy, "WhenScrolling" gives overlay. Undo: `defaults delete <bundle id> AppleShowScrollBars`.
    - SwiftUI ScrollViews also get `ThemedScroller` (Scrollers.swift), installed by `.themedScroller()` on the scroll content. It draws a slim square knob in the palette's `mute` color and no track. TextEditor keeps the system overlay knob.
    - Terminals are unchanged: SwiftTerm already uses its own overlay scroller (`labelColor` at 55%), which follows `NSApp.appearance`, and `applyTheme` sets that from the palette.
27. **RELOAD skills + plugins (boss-reload).**
    - Both `/reload-skills` and `/reload-plugins` exist in Claude Code 2.1.316. They are typed through `Session.type` only once `isQuietForRelaunch` holds for that session. `ReloadRun` (BossCore) tracks who is still waiting; after 120s the rest are skipped and reported, never typed into.
    - Fixed in `Session.flush`: a second `type()` while one message was mid-send sent its text before the first Enter, so both merged into one prompt (`/reload-skills/reload-plugins`). A `sending` flag now sends messages strictly one after another.
    - Test hook: `/api/action {"action":"reload"}`.
28. **Stable code signing (boss-sign).**
    - Ad-hoc signing (`codesign --sign -`) gave every rebuild a new code identity, so macOS dropped the Screen Recording and microphone grants each time. Claude sessions inside the app get their screen and mic requests attributed to Claude Boss, so Alex was asked again and again.
    - `scripts/make-signing-cert.sh` (optional, one time) creates a self-signed "Claude Boss Dev" certificate: RSA 2048, extended key usage codeSigning, 10 years. It is imported into the login keychain with `-T /usr/bin/codesign` and trusted with `add-trusted-cert -p codeSign` in the user's trust settings only, never admin or system.
    - `bundle.sh` signs with "Claude Boss Dev" when `security find-identity -p codesigning` lists it, otherwise ad-hoc with a one-line note, so colleagues are unaffected.
    - No explicit designated requirement: codesign's default for this cert is `identifier "com.peterv.claudeboss" and certificate leaf = H"<cert hash>"`, which stays the same as long as the cert does. Recreating the cert changes it, and the grants have to be given once more.
    - Undo: delete the certificate in Keychain Access, `git checkout scripts/bundle.sh`.
29. **GCLOUD AUTH button (boss-auth).**
    - Plain `Process` runs, stdin /dev/null, no Claude session, no terminal sheet (Alex's direction). A step that needs input or a callback that never comes is killed after 5 minutes and reported as "timed out" in the title bar, so the UI never blocks.
    - gcloud is found in the usual install paths, else via `zsh -lc 'command -v gcloud'`; not found = button hidden.
    - Dot: `auth print-access-token` and `auth application-default print-access-token` both exit 0. Checked every 10 min (2s timer gate) and after a login.
    - Not run in the real app: the login needs a browser. Compiled, unit-tested (error shortener), and the two check commands verified from the shell.
    - Undo: delete `Store+Gcloud.swift`, `BossCore/Gcloud.swift`, the gcloud lines in Store.swift and LeaderboardView.
30. **Idle mascot in empty matrix slots (boss-mascot).**
    - `MascotView` (ClaudeBoss) draws an original orange pixel crab with Canvas, 36x22 logical pixels, integer scale. Five scenes: grilling, sunbathing (a sun crosses the sky once a minute), fishing (a fish bites now and then), napping in a hammock, coffee break.
    - `mascotScene(slot:epoch:count:)` (BossCore, tested) gives each empty slot a different scene and rotates them every 45 s. Five scenes means up to 5 distinct slots; a bigger matrix repeats.
    - The crab and small props use fixed colors (Claude orange, yellow); outlines, ground and captions use the palette's ink and mute, so every preset works. The accent stays reserved for "needs you".
    - 8 fps `TimelineView`, paused when no app window is visible (occlusion notification) and under Reduce Motion (one static frame).
    - Toggle: COLORS sheet, "IDLE MASCOT IN EMPTY MATRIX SLOTS" (`mascot` in UserDefaults, default on). Off = blank slots as before.
    - Undo: delete MascotView.swift, restore the `else` branch in MatrixView.cell, the toggle in ColorsView and `mascot` in ThemeStore.
31. **Mascot v2: Clawd-style redraw (boss-mascot2).**
    - Sprite redrawn to Clawd's proportions (8x6 block body, 1x1 black eyes, 2x2 arm nubs, four 2-high legs, 12x8) in the same Canvas renderer. Four new scenes (typing on a laptop, lightbulb thinking, strolling with step hop, peekaboo over a laptop lid), 9 in total. Same rules: 8 fps, pause when hidden, static under Reduce Motion, theme colors for everything except the crab, yellow props and black eyes.
    - Licenses (checked, nothing bundled): crashchen/cc-gifs is MIT for its Python code only, and its README says Clawd/Claude imagery is Anthropic's IP (it ships no GIFs; its generator script was not run). cleverhack.com Clawd GIF is CC BY-NC 4.0 (non-commercial, not clearly redistributable). Tenor GIF has no license. All three were used only as visual reference (downloaded to a scratchpad dir, verified with `file`, viewed); every sprite is redrawn by us. No new dependency, no runtime network.
    - Undo: revert MascotView.swift to the v1 scenes (git history/DECISIONS 30).


32. **UPDATE confirm sheet + relaunch (boss-relaunch).**
    - Logic in BossCore/Update.swift (tested): `planUpdate` (pull only when origin is newer AND tree clean AND fast-forwardable, else a one-line skip note), `installedDiffers` (installed Info.plist version / BossGitSha is a newer build than the running one, via `isNewerBuild`: another commit, `-dirty` ignored, and not an older version; a different commit at the same version counts as newer since commits can't be ordered without git), `shouldRelaunch`. No mtime check: install.sh reinstalls both editions, so the work app's RELAUNCH rewrote Home's bundle with the build Home already ran and Home offered RELAUNCH TO its own version (0.13.3). A rebuild of the running commit no longer offers a relaunch.
    - UPDATE: refuse while a build runs, fetch, plan, pull + install.sh if planned, then relaunch if something was installed or the installed app differs; otherwise "Already on the latest version".
    - Relaunch: a detached `sh` waits for this pid to exit (30 s cap), then `open --env CFFIXED_USER_HOME/BOSS_VAULT/BOSS_MANAGER_MODEL ... <installed app>` (so a scratch instance comes back as a scratch instance). `NSApp.terminate` was vetoed in the scratch test (cause not found), so after 3 s the app runs `applicationWillTerminate` (save state, end sessions) itself and `exit(0)`.
    - Build check matches the build processes (`sh scripts/bundle.sh`, `swift-build`), anchored: an unanchored `pgrep -f` also matched any Claude session whose prompt mentions bundle.sh, and every UPDATE was refused.
    - Dot = origin newer OR installed newer; tooltip says which. Installed plist checked every 60 s, origin fetch every 30 min. `/api/action {"action":"update"}` only opens the sheet: installing always needs a click (Q16).
    - Undo: git revert of this entry's files (Update.swift, UpdateTests, Store+Update.swift, UpdateViews.swift, one line in Store+Routes).

33. **Review documents on tasks (boss-review).**
    - Source of truth is the team log: `## For <user> to review` sections (any number, heading matched by prefix, case-insensitive) with `- [ ] /abs/path — note`. Teams append a new section at the end each time, because a section ends at the next `##` (a date heading). Parser, checkbox flip and open guard live in BossCore/Review.swift (tested).
    - Mark reviewed re-reads the log and refuses only if THAT line changed (by index and text), not the whole file like the Rules/Tasks editors: teams append to their logs all day, so a whole-file check would refuse nearly every click.
    - Open guard: resolve symlinks (and `..`), require the target under the real home (getpwuid, not CFFIXED_USER_HOME), then: denylisted extension (scripts, .app, .command, .terminal, .webloc, .pkg ...), a package folder, or an extensionless file with the x bit are revealed in Finder, never opened. A 0755 .png still opens (LaunchServices goes by type).
    - Counts come from re-reading every task's team log on the 5 s timer.
    - Undo: delete Review.swift, ReviewSheet.swift, ReviewTests.swift; revert the REVIEW lines in Tasks.swift (TaskFilter.review), Store.swift (unreviewed + timer call), CatalogViews (Viewer.review, review fields, LOG footer button), ManagerColumn (chip), Prompts.

34. **AFK is state, delivered when idle; title-bar notices (boss-afkfix).**
    - AFK messages merged in Claude Code's queue when typed into a busy session. `BossCore/Afk.swift` (AfkDelivery, tested) keeps one pending state per session. It sends only while the session is quiet (`isQuietForRelaunch`), 5 s apart. Toggling back cancels. Restored sessions count as unknown, so any toggle is sent. A new or relaunched session is `fresh` (not AFK). The 2 min overdue note fires once and stays pending.
    - Team tiles with an open question are skipped (AFK typed there reads as an answer and clears the red). The manager is exempt. Consequence: a team that is asking when Alex leaves only hears AFK ON after it is answered. The overdue note is error level, so it is still there when Alex is back.
    - Skipped: an AFK state file for sessions to read. Add it if teams need to know AFK mid-turn.
    - `BossCore/Notices.swift`: the kind is the text before the first ":", so call sites need no kind names. `Store.error` stays as a setter shim (posts an error; nil is a no-op, use `notices.clear(prefix:)`).
    - `clearsDialog`: only main-agent UserPromptSubmit/PostToolUse/Stop clear `dialogOpen`. Docs say subagent tool hooks carry `agent_id`. That it is absent in the main session is inferred from its definition, not stated.
    - Undo: delete Afk.swift, Notices.swift, AfkNoticesTests.swift; restore direct `type(afkOnMessage)` calls and the `error` var + TitleBar text.

- **App icon stays the original** (ink-and-paper 3x3 grid, one red tile). Eight Gemini-generated alternates (assets/icon, crab-free from round 2) were compared on Nov 2; Alex kept the original. Second choice is the crown over `>_` (assets/icon/alt-crown, `scripts/set-icon.sh crown`).

- **ask-run --interactive uses `open -a Terminal x.command`, not AppleScript** (2026-11-02, boss-ux). osascript needs Automation permission per signed binary. A rebuilt or `build/` copy likely lacked it (not confirmed from TCC logs), and the run waited 10 min for an exit file. The `.command` file sits in a private 0700 temp dir, is 0700 itself, and is deleted after the run. Cost: the Terminal window is no longer closed for you.
    - The run sheet is gated on "no other sheet open", because SwiftUI drops a second sheet. Its binding setter is a no-op, so gating can never cancel a run: CANCEL/Esc is the only way out.
- **RESUME/ANSWER feedback (`SendGate`)**: pending until a manager PostToolUse/Stop that follows a UserPromptSubmit that came after the send, or 2 min. Requiring the submit first stops a busy manager's ongoing turn from clearing it early. Keyed by task title.
- **REVIEW counts only `.open` targets.** Unreadable-but-present files still count (privacy-gated Downloads opens fine in its own app).
- **Launch guard** (`appLaunchRefusal`): no app start with BOSS_PORT/BOSS_TOKEN in env, and no `.build/` start without BOSS_VAULT + CFFIXED_USER_HOME. A CLI call missing `cli` once rewrote the real hook settings.
- **test.sh builds only the BossCore test target** (2026-11-02, boss-speed). `swift build --target BossCoreTests` then `swift test --skip-build`, because `swift test` always builds every target and `--build-tests` cannot be combined with `--target`. No ClaudeBoss, no SwiftTerm, so a UI edit no longer slows or breaks another team's tests. Measured in a scratch copy of HEAD: the old script took 22–33 s whenever the app recompiled, the new one 1.5–5.7 s; 6.8 s in the shared checkout, against a 36 s median today. Clean (empty `.build`): 30 s against 80 s. Cost: test.sh no longer proves the app compiles; `swift build` (debug) or bundle.sh does. A failing test or compile error still exits non-zero (checked).
    - The cache mismatch is real: a plain `swift build` right after test.sh took 41.6 s, because the `-plugin-path` flags differ. It now matters less, since teams no longer build the app.
- **Reply required** (boss-speed). Manager and team prompts: a cross-session message starting with `Reply required:` (`replyRequiredPrefix`) always gets a reply, never "No response requested". mgr starts every message that needs action with it, and a team never ends a turn silently after a mgr request. Skipped: the app re-sending when a tile goes idle unanswered. Add it if a team still drops one.
- **Review copies go to `~/Downloads/claude-review/<team>/`** (boss-speed). The team prompt says so, because the REVIEW guard refuses paths outside home (scratchpad, /private/tmp).

35. **Markdown review items open in-app; done tasks stop counting in REVIEW (boss-mdview).**
    - A row click on a `.md` / `.markdown` / `.txt` item opens a DOCUMENT sheet (MarkdownView, title = file name) with ◂ REVIEW, OPEN IN APP (the old external open) and MARK REVIEWED (the same line-checked write). OPEN ALL still opens externally. Other types are unchanged. Reads the first 128 KB (MarkdownView is not lazy), decoded leniently.
    - Images: only a line that is just `![alt](src)` renders, resolved against the doc's folder (or `~/`), and only when `reviewTarget` says `.open` and it is an image (`BossCore.splitDocImages`, tested: `../` out of home and symlinks out are refused). Inline images in a paragraph stay text.
    - Links in the sheet: http/https/mailto go to the system; anything else (`file://`) is dropped, since a team-written link could otherwise launch a script past the executable check.
    - REVIEW chip / tab: a done `[x]` task keeps its unticked items (ticked ones are gone); a cancelled `[-]` task's items count only when the line contains "(needs <user>)" (`countsTowardReview`, `reviewChipCount`, tested). Until 2026-11-13 done tasks needed the flag too; Alex wanted unticked items of done tasks to show (boss-health-review). They stay in the LOG sheet's REVIEW button and the REVIEW sheet. The team prompt now mentions the flag.
    - Undo: route the row click back to `openReview`, drop `.reviewDoc`, and use `!reviewed` again in `scanReviews`.

36. **API safety (m2-api: Q16, Q34, Q35).**
    - Manager API by process tree, see #20. `BOSS_API_TOKEN` is gone; a call from outside the tree gets an immediate 403 with `notManagerError`, which `boss` prints.
    - One hook token per session: `HMAC-SHA256(per-launch key, session id)`, sent as `X-Boss-Token` + `X-Boss-Session` (env `BOSS_TOKEN`, `BOSS_SESSION`; the status line reads its own 0600 `curlrc/<session id>`). The server keeps no registry. `/hook` and `/status` ignore a payload whose `session_id` is not the token's session: no forged red, idle, answers or costs.
    - The token is checked as soon as the headers arrive, so a bad caller never makes the server buffer a 4 MB body. The idle timeout was already there (`BossServer.readTimeout`, m1/safety).
    - APPROVE ALL is never restored after a relaunch and switches itself off after `approveAllMinutes` (SETTINGS sheet or config.json, 1–1440, default 60). `state.json` still reads the old `approveAll` key, but it is no longer written.
    - REVIEW opens only an allow-list of document, image and media types (`openableExtensions`); everything else (`.afploc`, `.ftploc`, extensionless, scripts) is revealed in Finder. `.html` stays openable on purpose: the Rules make HTML deliverables reviewable, and browsers sandbox `file://` pages.
    - Undo: `git revert` the m2-api commit.

### Proposal for Alex (not built): one git worktree per team (boss-speed, 2026-11-02)
Problem: every claude-boss team edits one checkout and shares one `.build`. On Nov 2 this caused 6 builds broken by another team's half-done edit, SwiftPM lock waits, and 17–34 min of lost time (results/slowness-report-2026-11-02.md). The test.sh change above removes most of the breakage (app edits no longer reach the tests); BossCore edits still collide.

- **When:** `boss spawn` gets a worktree only if another live tile already works in the same git repo (`git rev-parse --show-toplevel` of both dirs match). A lone team keeps working in the real checkout, as today. Override: `--worktree` / `--no-worktree`.
- **Where: a fixed pool of slots, not one folder per team.** `<repo>/.claude/worktrees/slot-<n>` (the proposal adds `.claude/worktrees/` to .gitignore). Measured: swift-build keys its cache on absolute paths, so an APFS clone of `.build` into a new path saved only 5 s (25 s against 30 s clean test build; the first app build there still took 54 s). A slot that keeps its path keeps a warm `.build`: after the first use, test runs cost seconds again. The app records which team holds which slot in state.json.
- **Start:** `git worktree add --detach <slot> HEAD` the first time; when a slot is reused, `git -C <slot> checkout --detach <main HEAD> && git -C <slot> clean -fdx -e .build`, but only after its previous patch was applied (below). The tile's `dir` is the slot. The brief says: "you are in a worktree of <repo>; the main checkout is <path>; don't edit it".
- **Uncommitted work in main:** the worktree starts from HEAD, so it does not see another team's uncommitted edits. Fine for independent tasks. A team that builds on unmerged work should run in the main checkout (`--no-worktree`) or start after that team is merged back.
- **Merge back (at DONE, no commits; keeps Alex's no-auto-commit rule):** a `boss merge <team>` route, which mgr calls when it gets DONE. Per changed file (`git -C <slot> add -A -N` so new files show, then `git -C <slot> diff HEAD --name-status`):
    - Modified: `git merge-file -L main -L base -L <team> <main>/<f> <(git show HEAD:<f>) <slot>/<f>`. This merges into the main working file even when it is dirty, which it always is: nobody commits, and CHANGELOG.md has every team's lines. Overlapping edits leave conflict markers; the exit code is the conflict count.
    - Added: copy the file in (if main has a different file at that path, treat it as a conflict). Deleted: remove the file, only if main's copy still equals HEAD.
    - Checked in a scratch repo: `git apply --3way` refuses a dirty target ("does not match index"); plain `git apply` works for edits that don't overlap but rejects the whole file when they do. `merge-file` handled both cases.
    - Result: the team's edits sit as uncommitted changes in the main checkout, exactly where they land today, and mgr's one install per batch picks them up.
    - **Conflict:** `boss merge` lists the files with markers; mgr asks the team (still alive) to resolve them in the main checkout, then re-run test.sh. The slot is not reset until the merge is clean.
    - Before merging, `git -C <slot> diff HEAD --binary` is saved to `~/Library/Application Support/ClaudeBoss/patches/<team>-<time>.patch` as a record.
- **Stop:** `boss stop` of a team with an unmerged slot refuses (says "merge first"), unless `--discard`.
- **Ponytail line:** a fixed slot count (4) at first; more slots when more than 4 teams share a repo at once.
- **Open questions for Alex:** (1) OK that teams in a worktree never see each other's unfinished work until DONE? (2) Pool location inside the repo (`.claude/worktrees`, gitignored) or outside it (`~/Library/Application Support/ClaudeBoss/worktrees`)? Inside keeps CLAUDE.md and project settings working; Claude Code's per-project memory is keyed by path, so a slot would get its own memory either way (to verify). (3) Build it after the test.sh change has run for a day, to see how much contention is left?

## Home Edition (2026-11-02, boss-home)
- **One binary, two bundles.** `bundle.sh` writes `Claude Boss.app` (`com.peterv.claudeboss`) and `Claude Boss Home.app` (`com.peterv.claudeboss.home`) from the same release build. The edition comes from the Info.plist key `BossEdition=home`, plus `BossClaudeConfigDir`. A bundle without the key is the work app, with exactly the old values. Rejected: an env var, because UPDATE's `open` relaunch drops it and it can't give a separate Dock name, icon or defaults; and a fork or branch, which would need merging to get updates.
- **Accounts:** a bundle setting, not inheritance. Work unsets `CLAUDE_CONFIG_DIR` after `.zshrc`. Home exports its own dir there (`Edition.shellAccountLine`) and also sets it in the session env and ask-run. Gcloud and UPDATE never run claude, so they keep stripping it in both apps. `~` in the config dir resolves against the real home (getpwuid), so a test instance under `CFFIXED_USER_HOME` still uses the real personal login. `claudeHome` (usage, IMPORT, SKILLS/RULES, statusline hand-off) follows the same dir.
- **No collisions:** App Support is `ClaudeBoss-home` (`-home-test` in a test instance), the manager is `homemgr` (`homemgr-test`), teams start with `home-` (`home-test-`), and REMOTE uses `Claude Boss Home mgr`.
- **Home never migrated v0.1's config** (it would pick up the work vault; the migration is gone since M2). Its SETUP suggests `~/Documents/Claude Boss Home` and the home folder as projects folder: no Alex-specific path, and it probes nothing (the work projects folder is no personal default). No blocked dirs.
- **Look:** the same grid icon with the red tile hue-shifted to blue (`scripts/make-icon-home.swift`, checked in as `Resources/AppIcon-home.icns`). Header `CLAUDE BOSS · HOME`, window title "Claude Boss Home", default palette PAPER. Its UserDefaults are separate because the bundle id is.
- **UPDATE:** `installedApp` and relaunch use the app's own bundle name. Home is opt-in (mgr, for colleagues who share the app): a plain install.sh installs only the work app, and `install.sh --home` adds Home. From then on, install.sh (and so UPDATE) rebuilds every edition that is installed, so UPDATE in either app updates both. `bundle.sh` always builds both bundles, since the second is only a copy and a codesign. The other app notices within 60 s that its installed Info.plist changed and offers UPDATE/relaunch.
- **Test-instance caveat:** `CFFIXED_USER_HOME` does not isolate UserDefaults (cfprefsd writes the real `~/Library/Preferences/<bundle id>.plist`). Only the window frame landed there during testing; it was removed.

## START always starts a fresh manager (2026-11-03, boss-fresh-start)
- START no longer types START DAY into a live manager. It ends it (SIGTERM, like quitting the app, so the transcript flushes; SIGKILL after 5 s so START never hangs), waits for the exit, then launches a new manager session id with START DAY. Why: a manager that lives for days grows a huge context and cost.
- Continuity comes from the manager's log: the START DAY routine first reads the last ~80 lines of `Logs/<manager>.md`. Teams, pinned asks, AFK, REMOTE and SPEND (keyed per session id) are untouched.
- Confirm dialog only when the manager is WORKING or has a permission prompt up (`startNeedsConfirm`); idle or red (waiting on you) is replaced without asking.
- Undo: restore `m.type(startDayMessage)` for a live manager in `Store.start()`.

## Markdown tables in the reader (2026-11-03, boss-mdtables)
- GFM pipe tables parse into `MarkdownBlock.table` (BossCore): header + `|---|:-:|--:|` delimiter row with the same cell count, `\|` escapes, rows padded/cut to the header width, rows end at a blank or pipe-less line.
- Drawn by a small custom `Layout` per row, not `Grid`: `Grid` gave every column equal width. Each column gets a floor (its longest header word, so headers never split) plus a share of the rest weighted by its longest cell (clamped 4...40 chars). Half-point cell borders in `Theme.rule`, header on the code-box tint.
- Mermaid is not rendered: a ```mermaid block shows as a plain code box (graceful).

## Two-line tile title bar when narrow (2026-11-03, boss-mdtables; superseded 2026-11-15: always two lines)
- `TileTitleBar` uses `ViewThatFits`: one line (`name · model · n agents … STATE ⤢ ×`) when it all fits at its natural width, else two lines: number + full team name, then model/agents, state and buttons. The name only shrinks (to 75%) or cuts on a tile too narrow even for that.
- Superseded 2026-11-15 (boss-titlebar): the bar is always two lines. Mixed one- and two-line bars in a row put the step lines and terminals at different heights (Alex's screenshot). `ViewThatFits` now only picks between the normal and the 5x3 two-line layouts.

## AFK and REMOTE are states the manager reads (2026-11-03, boss-toggles)
- `boss state` (GET `/api/state`, manager token) prints `{afk, remote, dayClosed, afkSince, remoteSince, dayClosedSince}` (ISO 8601; a since is absent until its flag is seen changing). The since times persist in state.json next to the existing `afk`/`remote`/`dayClosed` keys, which email-watch keeps reading unchanged. Served from the live store rather than the CLI reading state.json: BOSS_PORT already points at the right instance, so the CLI never has to work out the work/Home/test support folder.
- The manager prompt says: run `boss state` before asking Alex; both off = ask normally; AFK = decide the most reversible option, log why, still pin it; REMOTE = also send a phone push (PushNotification / SendUserFile proactive).
- Teams never hear AFK (Alex's call): a team that needs a decision messages the manager "Question for Alex: …" and waits. The manager answers or pins it with `boss ask --team`. NEEDS-HUMAN in a team tile only when the manager says so, because the team's own permission check needs Alex's approval typed there.
- Messages: only AFK ON is typed, into the manager only, one line, no `/give-it-your-best` (that ran a whole skill and churned context). Why keep it at all: a manager idling on a pinned question has nothing else that makes it re-check `boss state`. AFK OFF is recorded but not typed: pinned questions are still there on return. A fresh or relaunched manager is not told; it reads `boss state`. AfkDelivery still guards against merged queued prompts.
- Undo: restore team delivery in `toggleAFK`, the `afkDelivery.fresh` calls (spawn, import, startManager, relaunchManager), `afkOffMessage`, `afkSkill`, and the old prompt lines.

## M2 stranger defaults (Q22, Q23, N3), 2026-11-04

- Folder trust and GCLOUD are opt-in (`autoTrust`, `gcloud` in config.json; two checkboxes in setup and SETTINGS). A fresh install has both off. A config.json without the keys (every install before this change) decodes them as on, so the owner's behavior does not change. Why: a stranger should consent once before the app answers a trust prompt for them, or before it runs `gcloud auth print-access-token` every 10 minutes.
- Auto-trust off: the tile goes red ("Trust this folder? Answer in its terminal") while the prompt is on screen. Once it is gone, the tile goes back to starting and the brief is re-sent, as auto-trust does, if no prompt hook arrives.
- The projects default is `~/Developer`, then `~/Projects`, then home. `~/Local Dev` was the owner's folder.
- The v0.1 legacy migration is removed (Q38): it hard-coded the owner's vault path and name. The owner's install already has a config.json. A test instance with only an old state.json now gets the setup sheet.
- ntfy.sh: no code change, because the topic was already optional. The installer now says pushes are plaintext and public by topic, and PRIVACY.md documents it.
- Out of scope here: the `com.peterv.*` bundle ids change together with the Developer ID signature (one migration, one round of re-approving privacy grants). LICENSE: MIT (owner's choice); support is GitHub issues, security reports are GitHub private advisories.

## M2 starter kit, 2026-11-04

- Starter tasks are plain Tasks.md lines (`Starter: <title> | | <workspace>`), not a new UI: do/skip/change is just editing the line. Empty team = the manager runs it in its own chat; teams cannot talk to the user, and these need OAuth clicks and answers. The workspace as dir keeps every line parseable.
- Seeding is opt-in (checkbox off by default, the most conservative choice) and only on first run, when Tasks.md is created. Existing users ask the manager; `addStarterTasks` is append-only and de-dupes by title, so a skipped `[-]` task never comes back.
- Guides and skills ship inside the app bundle (`Contents/Resources/starter`), so UPDATE refreshes them. Skills update like modules (VERSION vs an installed marker), plus a checksum: a copy the user edited is theirs and is never replaced. Dot files are not part of the checksum and survive an update.
- Install target: `<config dir>/skills` by edition, `<support>/test-skills` for any test instance, `BOSS_SKILLS_DIR` override. A test run can never write the real ~/.claude/skills.
- All starter routes go through the manager-only API (Q16), not local file writes in the CLI: a team cannot install skills or edit Tasks.md through them.
- `boss idle-watch` is in Swift (no Homebrew bash 4 or jq to install), in addition to the owner's existing script, which stays.
- Session notes default to `<workspace>/Notes/` (kept apart from the app-managed `Logs/`).
- Not bundled: third-party skills (licence unknown, repo is MIT) and the owner's work skills. pull-all lost its CLAUDE.md inlining (needed bun).

## M3 polish (2026-11-04, boss-m3)
- **FINISH progress (Q31).** Teams say LOGGED to mgr by SendMessage, which the app can't see. A team counts as done when it stops (Stop hook) after its `[BOSS] FINISH DAY` prompt, or when its process is gone. After `finishTeamTimeout` (10 min) the rest show as timed out. RESTART may now go ahead after about 10 minutes, not 15, when only timed-out teams are left and nothing is busy. DAY CLOSED is still the only thing that closes the day (#12).
- **Contrast floor kept (Q30).** SwiftTerm applies `minimumContrastRatio` once per distinct style and caches it, so under heavy output it costs a dictionary lookup, not per-glyph math. Scrollback is 5000 lines: about 4–8 MB per full terminal, 70–140 MB worst case across 17. The tile's ≡ button reveals the full transcript in Finder.
- **File writes (Q27).** Logs and Tasks.md are written in place (`rewriteInPlace`, `appendToFile`), never by temp file and rename: a rename drops a team's concurrent `>>` and iCloud sees a new file.
- **Watching (N5).** One FSEvents stream on the vault root (0.3 s latency) reloads tasks and review counts. A 45 s poll is the fallback for events iCloud never delivers.
- **Menus (Q21).** Finish… and Restart… from the menu or their ⌘⇧ shortcuts ask first; the leaderboard buttons don't (unchanged). ⌘1–⌘9 follow the tile badge numbers.
- **Text size (Q33).** Chrome text scales with the TEXT setting (5% per point above 12, at most 1.3x). There's no separate UI-scale setting. Minimum window 1100×640: below that the matrix gets too narrow beside the fixed leaderboard.
- **Localization (Q37).** `Resources/Localizable.xcstrings` is the source. Command Line Tools have no xcstringstool, so `scripts/xcstrings-to-strings.swift` converts it to `en.lproj/Localizable.strings` in `bundle.sh`. A test fails when a `String(localized:)` key is missing from the catalog. SwiftUI literal keys aren't checked: add new ones to the catalog by hand. Prompts, CLI and API output, logs, and notices cleared by English prefix stay English. Money uses the narrow `$` symbol so SPEND reads `$12.34` in en_IL too.
- **Swift 6 (Q36).** The app target is in Swift 6 language mode, with no warnings.

## Background UPDATE (2026-11-04, boss-bgupdate)
- **Stage, then swap.** `install.sh --stage <dir>` runs the normal build and copies `build/*.app` (both editions) to `<dir>.tmp`, then renames it to `<dir>` with a `.stamp` ("version sha"), so a half-finished build never looks ready. `--staged <dir>` copies each installed edition next to the old app and `mv`s it into place, then deletes the stage. The stage lives under `NSHomeDirectory()/Library/Caches/<bundle id>/`, so a test instance (CFFIXED_USER_HOME) keeps it in its fake home; a test instance also passes `INSTALL_DIR=<fake home>/Applications`, and `INSTALL_DIR` skips modules (they write the real `~/.claude`).
- **No auto build (0.13.12).** The 30-min origin check only fetches, compares versions and blinks the dot; pull and build start only from a click on UPDATE (Alex, 2026-11-05; PRIVACY.md promised click-only). 3 failed checks in a row show UPDATE CHECK FAILED. Builds run through `stream` (no 60 s timeout). The pgrep guard stays.
- **No mid-build cancel.** A newer commit during a build is picked up by the next check, which rebuilds over the stage. Killing `swift build` reliably needs a process group, which Foundation's Process doesn't give; a build is a few minutes.
- **Dirty / diverged = UPDATE FAILED** (mgr). The background path never builds local HEAD instead of origin, and never stashes or resets. The reason and the first changed files are in the log.
- **Staged sha compare** ignores `-dirty`: bundle.sh marks untracked files dirty, planUpdate ignores them, so without stripping it every check would rebuild.
- **Relaunch confirm** is an NSAlert (Relaunch Now / Later). Later keeps the stage; at the next launch the old app finds a usable stage (other commit, not older) and shows RELAUNCH at once. Manually installed newer builds (install.sh by hand) still relaunch straight away, with no copy.
- **Hammer Clawd** draws on its own 24×14 grid at 1 pt per pixel (Clawd 11 px tall), not the empty-slot sprite scaled down; 8 fps, static under Reduce Motion or when the window is hidden.

## Palette from a picture (2026-11-04, boss-palette)
- **One-shot `claude -p`, not an API key.** Same account as sessions (`shellWrapped` + `appEdition`, so a work test instance uses `~/.claude-boss-test`). Flags: `--model haiku --restricted --strict-mcp-config --tools Read --disable-slash-commands --no-session-persistence --output-format json --json-schema`. The cwd is a private 0700 temp dir that holds only `photo.png`, a PNG re-encode at most 768 px wide, so EXIF/GPS data never leaves and Read cannot reach anything else. Timeout 90 s. About 3 s and $0.001 per run.
- **Claude proposes, code decides readability.** `PhotoPalette.parse` validates strictly: every token must be `#RRGGBB` and there must be exactly 12 hues. `readable()` then fixes the palette: it swaps paper and ink if they are inverted, raises ink and mute to 7:1 and ink on the message box to 7:1, hues to 4.5:1, and border and accent to 3:1. It mixes in 5% steps toward black or white and always terminates. The fixes are shown under the swatches.
- **Light and dark both**, since Palette is a single variant. The LIGHT/DARK switch picks which variant gets previewed or saved. It starts on whichever matches the current palette.
- **The whole app is the preview.** ThemeStore follows the suggestion, and CANCEL restores the palette from before. DONE while previewing keeps the preview, the same as editing a picker, and clears the suggestion so a later CANCEL cannot revert to a stale palette.
- **Custom presets** live in UserDefaults `customPalettes` as `[NamedPalette]`, with garbage decoding to `[]`. Saving a preset under an existing name replaces it.
- **Taste is opt-in**, done on APPLY only. It writes to `<workspace>/Taste` if that folder exists, else `<vault>/Taste` (vault = `notesRoot`). If neither exists it shows an error and creates nothing, because a new stray Taste folder would hide the entry. The original picture goes in `images/YYYY-MM-DD-palette-<name>.<ext>`, and an entry with both variants' core hexes is appended to Taste.md.
- **Test hook** `POST /api/action {"action":"photo","path":...}` opens COLORS and runs the same path as a drop.

## Background test instances (2026-11-08, boss-bg-test)

- **`BOSS_BACKGROUND=1`** (set by `scripts/test-instance.sh`): no `activate` at launch, on ask-run, from a second copy or on an update relaunch (`open -g`), and the window is ordered back. Testing teams kept taking Alex's keyboard and display. Sessions never inherit it (all `BOSS_*` are stripped).
- **Test hook** `POST /api/action {"action":"type","name":...,"text":...}` writes raw bytes to that session's pty, so a test can type into a background window. Test instances (`BOSS_VAULT`) only: on the real app, raw pty writes on the manager token would let the manager answer a team's permission prompts.
- **Terminal text is read with `/api/peek`, never from pixels.** An occluded window (and a locked screen) blanks SwiftTerm in `screencapture -l` as well as in `/api/snapshot`.

## Reading font and mono font (2026-11-08, boss-font-mock)
- **THEME** replaces COLORS as the title-bar button and sheet name; everything it did stays.
- **READING FONT** picker in THEME: Off (SF Mono, default) / SF Pro / IBM Plex Sans (`readingFont` in UserDefaults; unknown values load as Off, so an update changes nobody's look). `Theme.prose(size, weight)` returns `Theme.mono` when Off. Otherwise the chosen font at size + 1 (proportional text at the same point size reads small next to mono), same TEXT scaling.
- Prose only: Q&A question and answer text, the ANSWER sheet's question, option cards and answer box, AskUserQuestion text (card and READ sheet), the ask-run reason, and MarkdownView paragraphs, lists, quotes and tables (LOG, RULES, CHANGELOG, review documents, answers). Headings, labels, buttons, numbers, commands, code blocks and inline code stay mono.
- **MONO FONT** picker in THEME: SF Mono (default) plus every installed fixed-pitch family (NSFontManager, `isFixedPitch`). `monoFont` in UserDefaults; a family no longer installed loads as SF Mono at launch (the pref is kept). Used by `Theme.mono` (all chrome) and `Theme.terminalFont` (medium weight, falling back to SF Mono). A change re-runs `applyFonts`; setting `TerminalView.font` makes SwiftTerm recompute the cell size and resize the pty, the same path TEXT -/+ uses.
- **Bundled fonts** (SIL OFL 1.1, licenses in `Resources/Fonts/OFL-*.txt`): JetBrains Mono v2.304 (github.com/JetBrains/JetBrainsMono release zip, files identical to the v2.304 tag), IBM Plex Mono 2.5.0 (release zip matches GitHub's sha256 digest) and IBM Plex Sans 1.1.0 (files identical to the tag); Regular, Medium and Bold only, 1.9 MB. `Resources/Fonts/SHA256SUMS` pins them (FontFilesTests). bundle.sh copies the folder; they are registered for this process only (`CTFontManagerRegisterFontURLs`, `.process`) before the font list is built. A debug build run from .build lists none of them.
- Live: ThemeStore is @Observable, so views using `Theme.mono` / `Theme.prose` redraw on change.

## Shipping the starter skills, team rules and pre-push gate (2026-11-13, boss-ship-skills)
- **Generic copies, not links.** The seven skills are copied into `starter/skills/` with personal names, paths and team names removed. The live preview URL and `~/Downloads/claude-review` stay: they are documented Claude Boss features. StarterTests' leak regex covers the whole kit.
- **Dependencies are a hint, not an auto-install.** `REQUIRES` lists bundled names only (anything else is ignored, so it can never point at a path), followed transitively; install reports the missing ones and the manager offers them, because a skill is only ever installed after a yes.
- **Team rules are a starter task, not prompt text.** Rules are the user's to pick and edit, so they go into Rules.md through the same opt-in as other starter tasks. Only rules the prompts don't already carry are offered, to avoid saying the same thing twice.
- **The pre-push module is gitleaks only.** The original gate also ran company CI and PR checks; those depend on one org's setup and stay out. Missing gitleaks or an internal error never blocks a push; only a finding does. It sets `core.hooksPath` and refuses to replace a different one.
- **Contributor skills live in `.claude/skills/`** of the repo, so they load for anyone working in a clone and never ship to users.


## The app pins email-watch queue lines itself (2026-11-15, boss-email-pin)

- **The app tails queue.jsonl, not the manager.** A Monitor expires every 30 min and is lost on relaunch, so mgr re-armed it ~90 times over two idle days. The 15 s MAIL check now pins each new complete line (a half-written last line waits) through the same code as `boss ask --from-queue`, then writes acked.txt atomically. A bad line is logged and skipped so it never stalls the queue.
- **Own count in state.json (`queuePinned`), acked.txt is a mirror.** A manager on the old prompt still adds 1 to acked.txt after each answer; if the app trusted that file, the double bump would skip lines. acked.txt is read once, as the starting point on the first run of this build (lines after it are the ones the old manager pinned and Alex has not answered); missing or not a number starts at the end, so the queue history is never pinned. A truncated queue drops the count to its line count.
- **Never pinned twice.** Pins carry `[mail n]`; both paths compare the text without that tag, so pins made by the old prompt still match. `--from-queue n` for a line the app already counted returns the open pin, or nothing once answered (an old-prompt manager's Monitor can fire minutes later). Re-asking after Later is `boss ask --later <n>`, the only way to pin a counted line again. The count is persisted before acked.txt is written, and acked.txt is rewritten on every check where it differs.
- **Never dropped.** At 15 open questions (`askMaxOpenEmail`; 5 of the 20 stay free for mgr and team asks) the pump and `--from-queue` stop at that line, posts an "Email not pinned" notice and retries every check. A malformed line is logged and skipped so it never stalls the queue.
- Off in Home and test instances for free: it keys on `paths.emailWatchDir`, which is nil there.

## Preview home page at the server root (2026-11-15, boss-preview-home)
- **Built on each request, not a file.** `/` walks the review folder and reads Tasks.md every load, so it is never stale. ponytail: fine for ~100 pages; cache titles by mtime if the folder grows to thousands.
- **Folder to task by team name.** A folder's task is the Tasks.md line whose team field equals the folder name; an open one wins (first by priority), else the last closed one. A reused team name therefore shows its old pages under the current open task.
- **Only a top-level load can read it.** It lists task titles, which review pages (and the CDN scripts they load) never could read before. It answers only `Sec-Fetch-Dest: document` (or no header, e.g. curl), with `X-Frame-Options: DENY` and `Cross-Origin-Opener-Policy: same-origin`, so a same-origin page cannot fetch, frame or `window.open` it and read it. It only links; pages are still served by the per-folder rules.

## Folder trust from OSC 7501, vault via settings (2026-11-17, boss-trust-structured)
- **The vault is `permissions.additionalDirectories` in the session settings, not `--add-dir`.** Claude Code 2.1.326 asks "Adding a new directory" for an untrusted `--add-dir` on every launch and resume ("Yes, add it" is never saved); settings directories get no dialog and still allow reads and writes. The vault has no `.claude/` folder, so nothing that `--add-dir` loaded (skills, commands) is lost.
- **Folder trust is answered from Claude Code's OSC 7501 report**, not the screen: SwiftTerm 1.99 answers the `7501;?` probe, and 2.1.326 reports `state=blocked`, msg `trust this folder` while the dialog is open, at any tile width. Answered only before the first hook (Boss's own launch, never a later /cd), once per launch, ↓⏎ from 0.4 s (Claude Code ignores keys in its first ~150 ms). Reports come only on change, so the stuck check also polls the current records (auto-trust switched on while red; red when still blocked 15 s after the answer).
- **Screen text stays as a fallback for 2.1.317-2.1.325** (Boss's floor), which send no trust report (checked: 2.1.317, 2.1.322, 2.1.323, 2.1.325 binaries have no `msg:"trust this folder"`). It runs only while no trust report came this launch, from 2 s. The add-dir matcher and its held-key retry are gone. Undo: drop the fallback once the floor reaches 2.1.326.
