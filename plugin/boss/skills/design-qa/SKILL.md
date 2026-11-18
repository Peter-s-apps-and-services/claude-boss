---
name: design-qa
description: Visual QA for an HTML page or mockup before it goes to the user - headless Chrome screenshots at several widths, crops of the risky parts, a fresh-eyes reviewer agent, and a fix list.
---

# design-qa

Check a page the way the user will see it, not the way the code reads. Run it before DONE on every page from `boss:review-page`, `boss:mockup` or `boss:explainer`.

## 1. Screenshots

Chrome is usually at `/Applications/Google Chrome.app` (no Chrome: say so, skip the screenshots and do the reviewer pass on the source). Shoot every width that matters: 390 (phone), 1440 (laptop), plus the page's own real sizes (a mockup's smallest and largest tile).

```bash
C="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
U=http://127.0.0.1:47555/<team>/   # what the user opens (Claude Boss live preview; use the port your brief names, Home: 47557)
[ "$(curl -s -o /dev/null -w '%{http_code}' $U)" = 200 ] || U=file://<absolute path to the html>
O=<scratchpad>/qa; mkdir -p $O
for w in 390 1440; do for h in 900 4000; do
  "$C" --headless=new --disable-gpu --hide-scrollbars --virtual-time-budget=3000 \
    --window-size=$w,$h --screenshot=$O/w$w-h$h.png "$U"
done; done
```

h900 is the first screen the user sees; h4000 is the whole page (100vh sections stretch there, so judge first-screen layout on h900 only). Crop the risky parts (smallest tiles, long names, tables, the top of the page) with `sips -c <h> <w> --cropOffset <y> <x> in.png --out crop.png`. Look at every image yourself with Read. Use real viewport shots like these, not an iframe inside another page (iframe phone checks have missed real bugs).

## 2. Own pass

For each shot, check: the answer/recommendation is visible without scrolling in w1440-h900; no horizontal scroll or cut text; nothing overlaps; text contrast and size per `readable-text` (starter skill, if installed); every option shows every state; numbers carry their tags (`boss:explainer`); empty and partial data render (no JS crash, no empty card); no leaked local paths or stale wording; print keeps badges and headings (`print-color-adjust: exact`).

## 3. Fresh eyes

Always spawn a reviewer agent that has not seen your reasoning, even for one small page; QA without it is not done. Note the agent in the log. Give it the screenshot paths, the page path and the brief's goal only. Ask for: what it understood first, what confused it, and every visual defect, each with the image and region. 

## 4. Fix list

Write the findings as a numbered list in the log: fixed (with what changed) or not fixed (with why). Re-shoot after fixes and look again. Done when the reviewer's critical items are fixed and re-shot.
