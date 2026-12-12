---
name: design-qa
description: Visual QA for an HTML page or mockup before it goes to the user - headless Chrome screenshots at several widths, a mandatory geometry gate (arrows, text overflow, box overlap, sideways scroll must read 0/0/0/0), crops of the risky parts, a fresh-eyes reviewer agent, and a fix list.
---

# design-qa

Check a page the way the user will see it, not the way the code reads. Run it before DONE on every page from `boss:review-page`, `boss:mockup` or `boss:explainer`. Three steps are mandatory: the geometry gate (step 2), the polish review (step 4) and the fresh eyes (step 5). A page whose gate RESULT is not `0/0/0/0`, or whose polish review is not `PASS` (and not overridden by mgr), is not done and may not be reported.

## 1. Screenshots

Chrome is usually at `/Applications/Google Chrome.app` (no Chrome: say so, skip the screenshots and do the reviewer pass on the source). Shoot every width that matters: 390 (phone), 1440 (laptop), plus the page's own real sizes (a mockup's smallest and largest tile). Use the shooter script, never `chrome --headless --window-size`: headless Chrome cannot go below 500 px, so a "390" shot from it is a cropped 500 px layout.

```bash
U=http://127.0.0.1:47555/<team>/   # what the user opens (Claude Boss live preview; use the port your brief names, Home: 47557)
[ "$(curl -s -o /dev/null -w '%{http_code}' $U)" = 200 ] || U=<absolute path to the html>
O=<scratchpad>/qa
node "${CLAUDE_SKILL_DIR}/scripts/shoot.mjs" "$U" $O --widths 390,1440   # add the page's own sizes to --widths
```

It needs Node 22+ and nothing else. Per width it writes `w<W>-light.png` and `w<W>-dark.png` (the first screen, 900 high) plus `-full.png` (the whole page up to 16000 px tall; 100vh sections keep their real height), and prints `innerWidth` per shot: it must equal the width. If not, the line says why, and both are real phone bugs to fix: no `<meta name="viewport">` (lays out at 980) or content wider than the screen. Phone widths (below 600) get mobile layout and touch, so `(pointer: coarse)` rules apply. An http URL that answers an error status (404, 500) stops the run. Dark is the system dark mode (`prefers-color-scheme`), exactly what the user sees on a Mac in Dark mode; it never sets `data-theme`, so a page that stays light in dark mode shows light, as it should. Chrome is closed when the script ends, also on errors. Options: `--schemes light`, `--height <first-screen height>`, `--scale 2` (retina), `--wait <ms>` (settle time after load, default 1000; raise it for pages that animate in or fetch data).

Crop the risky parts (smallest tiles, long names, tables, the top of the page) with `sips -c <h> <w> --cropOffset <y> <x> in.png --out crop.png`. Judge first-screen layout on the 900-high shots only. Look at every image yourself with Read. Use real viewport shots like these, not an iframe inside another page (iframe phone checks have missed real bugs).

## 2. Geometry gate (mandatory)

Eyes miss small geometry: arrows shipped broken twice (a tiny arrowhead jammed into the next card's border, the line detached from the card above), and diagram text ran out of its boxes. The gate measures what looking misses, at a real 390 px phone and at 1440:

```bash
node "${CLAUDE_SKILL_DIR}/scripts/gate.mjs" "$U" $O/gate --widths 390,1440   # add the page's own sizes
```

It finds every connector (SVG lines/paths with marker or triangle heads, CSS `::before`/`::after` lines and border-triangles, arrow-glyph elements) and fails when: the line starts more than 6 px from its source box; the tip sits inside the target box, stops more than 16 px short of it, or the line runs past the tip; the head is cut by an `overflow`/SVG edge or the window; the head is under another element (`elementFromPoint`); it is smaller than 8 px either way or less than twice the line width; it is off-centre between two stacked boxes, or the line is off the head's axis; the line crosses another box. Across the page it also counts text out of its box or cut by `overflow: hidden`, overlapping boxes, and sideways scroll (including a page that lays out wider than the screen: `innerWidth` must equal the width). A deliberate `text-overflow: ellipsis` is not counted (the first line says how many; check in the shots that the full text is reachable, e.g. a `title`). Text that clips on purpose because the real product clips it (a terminal pane in a tile mockup) is not counted inside an element marked `data-gate-clip`; name each such element in the log.

Each failure prints one `FAIL <kind>` line with a 3x zoomed crop (`$O/gate/gate-w<W>-NN-<kind>.png`); look at every crop with Read. Per width it prints `RESULT w<W> arrows/text-overflow/box-overlap/h-scroll = a/b/c/d`, then one final RESULT line; exit 1 means not done, exit 2 means the gate could not run (bad URL, error status, no Chrome): fix that, it is not a pass. Fix the page and rerun until the final line reads `0/0/0/0 ... PASS`, and paste that line into the log and the DONE report. Never edit the gate or its thresholds to make a page pass; if a FAIL is truly wrong (the crop shows nothing broken), say so in the log with the crop and tell mgr, and keep the rest of the page at zero. For an arrow, the shape that passes is one SVG per connector: the line starts on the source box's edge, the filled head is at least 8 px, and the tip stops about 6 px before the target. `gate-fixtures/run.sh` is the gate's self-test (a broken and a fixed arrow page plus one page per defect).

## 3. Own pass

For each shot, check: the answer/recommendation is visible without scrolling in w1440-light.png; no horizontal scroll or cut text; nothing overlaps; text contrast and size per `readable-text` (starter skill, if installed); every option shows every state; numbers carry their tags (`boss:explainer`); empty and partial data render (no JS crash, no empty card); no leaked local paths or stale wording; print keeps badges and headings (`print-color-adjust: exact`).

## 4. Polish review (mandatory)

The gate measures geometry and the fresh eyes hunt defects; neither asks whether it looks finished. A chain timeline passed both while looking half-baked: marks with no stems to the axis, one mark dropped to a second row to dodge an overlap, verdict bars dangling below a mark. Copy crops of each main component, at every width you shot, into their own folder (`$O/polish/`). Spawn a brand-new agent (never the step 5 reviewer) that gets only those crop paths and one line of intent per crop ("what this component is for"; for a mockup also name the option and state, which are deliberate): no page path, source, brief, gate output or your reasoning. Prompt:

> These crops show: <one line per crop: file - intent>. Would a design lead ship this as a finished, polished product? Check: every element visually connected to what it belongs to (marks to their axis, labels to their items, badges to their mark); consistent alignment, rows and baselines; no layout hack to dodge a collision (a stagger, an item dropped to a new row) unless clearly intentional; line weights, sizes and colours consistent across the crops; nothing dangling or floating; empty space intentional. FAIL only for what a design lead would send back before shipping; list smaller nits under "Nits (not blocking)". First line `PASS` or `FAIL`, then at most 5 fixes, each with crop and region.

Log every run as `POLISH: PASS|FAIL (<reviewer agent>, run <n>)`. FAIL blocks done like the gate: fix, re-shoot and re-run with another brand-new agent until PASS, and paste the PASS line next to the gate's RESULT line in the log and the DONE report. Never argue a FAIL away. If one is truly wrong, or run 3 still FAILs, put the crops and why in the log and ask mgr; only mgr can let it through, logged as `POLISH: FAIL overridden by mgr (<reason>)`.

## 5. Fresh eyes

Always spawn a reviewer agent that has not seen your reasoning, even for one small page; QA without it is not done. Note the agent in the log. Give it the screenshot paths, the gate crops, the page path and the brief's goal only. Ask for: what it understood first, what confused it, and every visual defect, each with the image and region. 

## 6. Fix list

Write the findings as a numbered list in the log: fixed (with what changed) or not fixed (with why). Re-shoot and re-run the gate after fixes and look again. The polish PASS must be on the final shots: re-run it after fixes that change what its crops show. Done when the gate reads `0/0/0/0`, the polish review reads `PASS`, and the fresh-eyes reviewer's critical items are fixed and re-shot.
