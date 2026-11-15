---
name: boss-release
description: Release a Claude Boss change (bump, tag, push).
---

# boss-release

Releases one change to Claude Boss (this repo). Push only with the user's approval (a standing approval
for this repo counts); any other repo still needs the user's explicit OK. Not for other projects'
`release` skills, nor for writing release notes on their own.

Work happens on a branch in your worktree (`../claude-boss-<topic>`). Never release from the user's main
checkout, and never push from it while it has uncommitted edits.

## 1. Gate
- `./scripts/test.sh` passes (BossCore tests) and `swift build` passes (compiles the UI code).
- `./scripts/bundle.sh && ./scripts/launch-smoke.sh` prints `launch smoke: PASS`: the built app, as a background
  test instance with an email queue that has nothing left to pin (the crash path), runs the pump and is still alive after 15 s (0.14.0 shipped a crash 3 s after launch).
- Fresh independent review of the full diff: code-review skill at `high`, run by a reviewer who did not
  write the code. Fix every finding or answer it in the team log with a reason. Brief the reviewer:
  "work only in the worktree `<path>`; the diff is `git diff origin/main...HEAD`" (it otherwise reviews
  the main checkout; plain `git show HEAD` misses earlier commits on the branch).
- The review is ticked: the review item in your team's `## Plan` (the last one in your log,
  `Logs/<team>.md`, path in your brief) reads `- [x]`. Run this; anything but `OK` means stop: do not
  bump, commit the release or tag. Run the review, fix its findings, tick the item, then rerun.
  ```sh
  boss plan-check "<your Logs/<team>.md path>"   # absolute, no ~; or just your team name
  ```
  It uses the same parser as the tile's plan chip, so gate and tile cannot disagree. If `boss` says
  it has no `plan-check` (the installed app is older), run `.build/debug/ClaudeBoss cli plan-check "<path>"`
  after the `swift build` above. Changing plan-check itself: the installed `boss` runs the old gate, so
  gate with the worktree's `.build/debug/ClaudeBoss cli plan-check "<path>"`. A review item names "independent review", "code-review", "fresh review",
  "fresh agent" or "fresh reviewer"; the boss-release step itself does not count. Every one must be `[x]`
  (`[-]`, dropped, does not count); REFUSE lists the open ones. No such item means no review: add it to
  the plan and run it.
- Any UI change: click proof via the `boss-test-instance` skill (screenshots in
  `~/Downloads/claude-review/<team>/`, listed under `## For <user> to review`).

## 2. Merge the latest origin
```sh
git fetch origin
git merge origin/main             # merge, never rebase; never --force
cat VERSION; git tag | sort -V | tail -3
```
A parallel team may have released meanwhile. Take the NEXT FREE patch version after origin's
`VERSION` and the highest tag (0.13.40 -> 0.13.41). Never reuse a version or tag. If the
merge brought in changes, rerun `./scripts/test.sh` and `swift build` (a clean merge can still drop a closing
`}`, see the conflict recipe below) and fix any break in a follow-up commit.

## 3. Bump, changelog, commit, tag
- Only after the step 1 review check printed `OK` (rerun it now if the plan changed since).
- Fetch again right before the bump: `git fetch origin && git log --oneline HEAD..origin/main`. Parallel
  teams often take the version between your step 2 merge and your bump. If
  that prints anything, redo step 2 first.
- Write the new version into `VERSION`.
- Add a section at the top of `CHANGELOG.md`, under `## [Unreleased]`, in the existing style (read the
  top entries first): `## [X.Y.Z] - YYYY-MM-DD`, then `### Added` / `### Fixed` / `### Changed`, one
  bullet per user-visible change in plain sentences: what the user sees and does, not code internals.
- Commit with conventional commits. Either one feature commit that includes the bump, or the
  feature commits plus a separate `chore: release X.Y.Z (<short summary>)`
  (e.g. `chore: release 0.13.39 (FINISH DAY daily self-review)`). End every message with
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Tag: lightweight `vX.Y.Z` on the release commit (`git tag v0.13.41`), matching `git tag | sort -V | tail`.

## 4. Push
```sh
git push origin HEAD:main
git push origin vX.Y.Z
```
Never `--force`. If the push is rejected (someone released first): delete your local tag
(`git tag -d vX.Y.Z`), `git fetch`, merge origin/main again (VERSION and CHANGELOG will conflict: keep theirs,
then put your entry on top under the next free version), commit the merge as `chore: release X.Y.Z (...)`,
tag that commit, push again.

VERSION/CHANGELOG conflict (in step 2 or after a rejected push), resolved by hand, never with `-X ours/theirs`
on the whole merge. Pick the next free version, above origin's VERSION and the highest tag:
```sh
git checkout --theirs VERSION; THEIRS=$(cat VERSION)
printf '%s\n' "$THEIRS" $(git tag | sed 's/^v//') | sort -V | tail -1 | awk -F. '{print $1"."$2"."$3+1}' > VERSION
echo "theirs=$THEIRS mine=$(cat VERSION)"
```
Note both numbers and type them literally from here on (shell variables do not carry over to your next command).
Rebuild the top of `CHANGELOG.md` by hand: when both teams took the same version, git merges the shared heading
and leaves only the bullets in conflict, so there is no "your section" to move. Write your own full section
(`## [<mine>] - <today>` and its `###` groups and bullets) right under `## [Unreleased]`, then their complete
`## [<theirs>]` section with all of their bullets, then the older entries. Check:
```sh
grep -c '^<<<<<<<\|^=======$\|^>>>>>>>' CHANGELOG.md   # must print 0
grep -n '^## \[' CHANGELOG.md | head -4                # <mine>, then <theirs>, each once
```
Then `git add VERSION CHANGELOG.md`. Before you commit the merge, run `swift build` and `./scripts/test.sh`:
when both teams appended tests at the end of the same file, git can merge them cleanly yet drop a closing
`}`, so a "clean" merge may not compile. Fix any break, `git add` it, then commit and tag `v<mine>` (literal version).
After any merge, conflict or not, rerun `grep -n '^## \[' CHANGELOG.md | head -3` and check your section is still there: a clean merge dropped one in 0.13.63.

## 5. Report to mgr
SendMessage to the manager with: the version and tag, commit hash, proof paths
(`~/Downloads/claude-review/<team>/...`), and the test output (the `test.sh` summary line and that
`swift build` passed), plus how the review findings were handled.
