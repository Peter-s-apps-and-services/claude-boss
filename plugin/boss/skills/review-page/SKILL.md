---
name: review-page
description: Base for any HTML page made for the user to review (e.g. by a Claude Boss team): file location, live URL, review line, question. mockup and explainer build on it.
---

# review-page

The shared base for every HTML page a team makes for the user. `boss:mockup` and `boss:explainer` add their own rules on top; this file says where the page lives and how it reaches the user.

## Before writing

1. Read the Taste file the user keeps (e.g. `<workspace>/Taste/Taste.md`, if it exists) and design from it (start from its recurring threads and the entry closest to your page). A real app being mocked overrides Taste: match the app.
2. Load `readable-text` (starter skill, if installed) for any page with paragraphs or tables to read, and copy its CSS block. Without it: warm paper page #f3ebd8 with brown-black ink #2a2118 (never near-white; body text ≥7:1); body 1.1875rem (19px at 1280 wide, about 22px at 1920+) with a fluid root (`clamp(1rem, .6875rem + .390625vw, 1.15625rem)`), and on 1x screens (`max-resolution: 1.5dppx`) one step larger plus `-webkit-text-stroke: .3px` on body text only (0 on headings, bold, labels); 60-75 character lines (`max-width: 68ch`), line height 1.5-1.6; tables, captions and legends 16px or more in the body colour; inline tags 12px or more, no letter-spaced capitals.

## The file

- One self-contained file: `~/Downloads/claude-review/<team>/index.html` (`<team>` = your Boss team name; outside Claude Boss, a short name for the task). Inline CSS, JS and data; images as `data:` URIs or files in the same folder. When running inside Claude Boss, the preview server lets a page read only its own team folder, so no `../` links.
- No network fetches at view time. Scripts only if a CDN copy is pinned to an exact version; prefer none.
- Always light (warm paper), whatever the OS setting: `data-theme="light"` on `<html>` (an Artifact: the pre-paint script in `readable-text`) and no `prefers-color-scheme: dark` rules. No dark toggle. Every review page gets the text-size control (A- / A / A+, top right) instead: copy the snippet from `readable-text`; without it, paste this right after `<body>`:

```html
<style>.textsize{position:fixed;top:12px;right:12px;z-index:10;display:flex;gap:4px}.textsize button{font:600 13px/1 -apple-system,system-ui,sans-serif;min-width:2.5em;margin:0;padding:.45em .5em;background:#f3ebd8;color:#2a2118;border:1px solid #b9a888;border-radius:6px;box-shadow:none;cursor:pointer}.textsize button[aria-pressed="true"]{border-color:#2a2118}.textsize button[aria-disabled="true"]{opacity:.4;cursor:default}html[style*="zoom: 1."] body{overflow-wrap:break-word}html[style*="zoom: 1."] table{max-width:100%;min-width:0}html[style*="zoom: 1."] :is(.wrap,.wide){width:auto;margin-left:auto;margin-right:auto;left:auto;transform:none}@media print{.textsize{display:none}html{zoom:1!important}}</style>
<div class="textsize" role="group" aria-label="Text size"><button type="button" data-step="-1" aria-label="Smaller text">A-</button><button type="button" data-step="0" aria-label="Default text size">A</button><button type="button" data-step="1" aria-label="Larger text">A+</button></div>
<script>(()=>{const S=[.9,1,1.15,1.3],r=document.documentElement,bs=document.currentScript.previousElementSibling.querySelectorAll('button');let i=1;try{const v=S.indexOf(+localStorage.getItem('textsize'));if(v>=0)i=v}catch(e){}
const set=n=>{i=Math.max(0,Math.min(S.length-1,n));r.style.zoom=S[i]===1?'':String(S[i]);bs[0].setAttribute('aria-disabled',String(i===0));bs[2].setAttribute('aria-disabled',String(i===S.length-1));bs[1].setAttribute('aria-pressed',String(i===1))};set(i);
bs.forEach(b=>b.addEventListener('click',()=>{const d=+b.dataset.step;set(d?i+d:1);try{localStorage.setItem('textsize',String(S[i]))}catch(e){}}))})();</script>
```

- Works at 390 px (phone) and 1440 px: no horizontal page scroll; wide tables scroll inside their own box.
- The H1 is the answer as a full sentence of 12 words or fewer ("Dev handles 100 URLs/s and breaks at 200"); the rest goes in a one-line dek under it. Then 3-5 bullets, then detail. Headings state findings, not topics. Never open on raw counts.
- Write to be read, not just scanned: one idea per bullet, 3 lines or fewer, starting with a bold key phrase; paragraphs 4 lines or fewer; at most 2 numbers per sentence (more go in a table); tables of 6 columns or fewer. Name things in words before codes ("the link cap (C3)" the first time) and use plain words.
- Recommendation + runner-up, one sentence of trade-off each. Actions the user approves get stable IDs (A01, A02...) that never get renumbered.
- A new round updates the same file: "What changed" at the top, older rounds below. Corrections stay visible ("first version said X, the code shows Y").
- Use the domain's real thresholds and names (e.g. a product's own 60/90 score bands), never invented bands.
- Pages with many numbers: build them from a small script + data file so a rerun or fix is one command.
- Every number shows where it came from (see `boss:explainer` for the tags). Every option or chart has a one-line caption saying what to notice.

## Reaching the user

- When running inside Claude Boss, send mgr the live URL `http://127.0.0.1:47555/<team>/` (47556 in a test instance; Claude Boss Home: 47557, test 47558; your brief names the right one) **once**, the first time the file exists. The tab reloads itself on every save: after that just save the file. Outside Claude Boss, give the user the file path once.
- Never `open` the file or the URL, never re-send the URL. Headless Chrome screenshots for `boss:design-qa` are fine.
- When it is final, add its path line to the log under a new heading at the end:
  `## For <user> to review`
  `- [ ] ~/Downloads/claude-review/<team>/index.html — <what to look at or decide> (needs <user>)`
  At most 3 lines; only things the user must open or decide. "(needs <user>)" only on the final deliverable. (`<user>` = the name your brief uses for the user.)
- A choice for the user goes to mgr as `Question for <user>: <question>` with each option on its own `- [ ]` line (one example each) and your recommendation first. mgr answers, decides or pins it; you never ask the user directly. Outside Claude Boss, ask the user the same way in your reply.

## Before DONE

- Run `boss:design-qa` on the page (screenshots at several widths, the geometry gate, the polish review, a fresh-eyes reviewer). Fix what it finds. The gate, the polish review and the fresh-eyes reviewer are not optional: report the page only when the gate's RESULT line reads `0/0/0/0` and the polish review reads `POLISH: PASS`, and paste both lines in the DONE report. If you skip any other step, tell mgr which and why.
- Check every number on the page against the raw data once more.
