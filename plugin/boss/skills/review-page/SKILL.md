---
name: review-page
description: Base for any HTML page made for the user to review (e.g. by a Claude Boss team): file location, live URL, review line, question. mockup and explainer build on it.
---

# review-page

The shared base for every HTML page a team makes for the user. `boss:mockup` and `boss:explainer` add their own rules on top; this file says where the page lives and how it reaches the user.

## Before writing

1. Read the Taste file the user keeps (e.g. `<workspace>/Taste/Taste.md`, if it exists) and design from it (start from its recurring threads and the entry closest to your page). A real app being mocked overrides Taste: match the app.
2. Load `readable-text` (starter skill, if installed) for any page with paragraphs or tables to read.

## The file

- One self-contained file: `~/Downloads/claude-review/<team>/index.html` (`<team>` = your Boss team name; outside Claude Boss, a short name for the task). Inline CSS, JS and data; images as `data:` URIs or files in the same folder. When running inside Claude Boss, the preview server lets a page read only its own team folder, so no `../` links.
- No network fetches at view time. Scripts only if a CDN copy is pinned to an exact version; prefer none.
- Light mode by default; a dark toggle is optional, never automatic.
- Works at 390 px (phone) and 1440 px: no horizontal page scroll; wide tables scroll inside their own box.
- The H1 is the answer as a full sentence ("Dev handles 100 URLs/s and breaks at 200"), then 3-5 bullets, then detail. Headings state findings, not topics. Never open on raw counts.
- Recommendation + runner-up, one sentence of trade-off each. Actions the user approves get stable IDs (A01, A02...) that never get renumbered.
- A new round updates the same file: "What changed" at the top, older rounds below. Corrections stay visible ("first version said X, the code shows Y").
- Use the domain's real thresholds and names (e.g. a product's own 60/90 score bands), never invented bands.
- Pages with many numbers: build them from a small script + data file so a rerun or fix is one command.
- Every number shows where it came from (see `boss:explainer` for the tags). Every option or chart has a one-line caption saying what to notice.

## Reaching the user

- When running inside Claude Boss, send mgr the live URL `http://127.0.0.1:47555/<team>/` (47556 in a test instance) **once**, the first time the file exists. The tab reloads itself on every save: after that just save the file. Outside Claude Boss, give the user the file path once.
- Never `open` the file or the URL, never re-send the URL. Headless Chrome screenshots for `boss:design-qa` are fine.
- When it is final, add its path line to the log under a new heading at the end:
  `## For <user> to review`
  `- [ ] ~/Downloads/claude-review/<team>/index.html — <what to look at or decide> (needs <user>)`
  At most 3 lines; only things the user must open or decide. "(needs <user>)" only on the final deliverable. (`<user>` = the name your brief uses for the user.)
- A choice for the user goes to mgr as `Question for <user>: <question>` with each option on its own `- [ ]` line (one example each) and your recommendation first. mgr answers, decides or pins it; you never ask the user directly. Outside Claude Boss, ask the user the same way in your reply.

## Before DONE

- Run `boss:design-qa` on the page (screenshots at several widths + a fresh-eyes reviewer). Fix what it finds. If you skip any step, tell mgr which and why.
- Check every number on the page against the raw data once more.
