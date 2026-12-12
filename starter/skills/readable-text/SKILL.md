---
name: readable-text
description: Use when building any page, artifact, report, PDF or HTML document meant to be read on a screen, or when someone says text is hard to read, too small, too wide, too dark, centered, cramped, too dense (walls of text, tiny tables or labels), or asks for a newspaper / book / editorial reading look.
---

# Readable Text

## Overview

Set long-form screen text the way the reading research supports: brown-black ink on a warm newspaper-paper page, large type, a 60-75 character line, open leading, left-aligned. Always light, no dark toggle; a text-size control (A- / A / A+) instead.

Big body text is not enough. A page with perfect 19px body still reads badly when the tables, captions and labels that carry the numbers are 11-14px, and when every bullet is a 6-line paragraph. Secondary text and chunking get rules too.

## Rules and evidence

| Choice | Rule | Evidence |
| --- | --- | --- |
| Polarity | Dark text on light background by default | Strong: positive polarity reads and proofreads better, more so at small sizes and for older readers (Buchner & Baumgartner 2007; Piepenbrock et al. 2013) |
| Dark mode | None: always light, no dark toggle, never follow the OS. A text-size control A- / A / A+ instead (see Implementation) | Moderate: pure white on black causes halation, worst with astigmatism |
| Size | Body 1.1875rem: 19px on a 1280px-wide window, growing to about 22px on 1920px+ through the fluid root (see Big windows); never below 16px | Strong: larger text improved reading and comprehension up to ~18pt (Rello, Pielot & Marcos, CHI 2016) |
| Line length | `max-width: 68ch` (60-75 characters); never above 80 | Strong for comfort and WCAG 1.4.8; very long lines read slightly faster but feel worse (Dyson & Haselgrove 2001) |
| Line height | 1.5-1.6 for body, 1.2 for headings | WCAG 1.4.8 (≥1.5); Rello et al. 2016 |
| Alignment | Left-aligned, ragged right. Never justify body text. Center only one-line titles | WCAG 1.4.8; justified text makes uneven word gaps, worse for dyslexic readers |
| Paragraphs | 1em+ gap between paragraphs, not indents | WCAG 1.4.12 spacing guidance |
| Font | One familiar text face with a large x-height, regular weight, normal width (`font-stretch: 100%`). No condensed, light (<400) or italic body text, no all-caps paragraphs | Serif vs sans: no reliable difference on modern screens (Bernard et al. 2003). Italics hurt dyslexic readers (Rello & Baeza-Yates 2013) |
| Letter spacing | 0 for body; never negative on body | Extra spacing helps dyslexic readers (Zorzi et al. 2012); tight spacing hurts everyone |
| Contrast and paper | Brown-black ink #2a2118 on warm paper #f3ebd8 (13:1). Cards, stripes and lines in the same paper family. Never near-white (#fff, #fbf9f4) or pure #000. Check body text ≥7:1 | WCAG 1.4.6 (AAA). Near-white tires readers over a long read; warm paper cuts glare (newspaper convention: preference, not proven) |
| Secondary text | Tables, captions, legends, notes: 16px (1rem) or more, in the body colour, not grey, and never larger than the body text. Inline labels/badges: 12px or more, no letter-spaced capitals; status badges keep their colours | Captions are read more than body text (Wingify); the numbers live in tables, so they must not be the smallest text on the page |
| Lists | 0.6em between list items; a bullet is one idea, 3 lines or fewer | Chunking: 3-4 lines per block (Wingify); spacing aids scanning (designmodo) |
| Headings | H1 at most 34px and 12 words or fewer, with a one-line dek under it for the rest. A rule or clear gap (≥3rem) above each H2 | Headers distinct from body and easy to find (designmodo, twissel) |
| Wide tables | Let a table wider than the column step out of it (up to ~1040px) instead of wrapping each cell over 3 lines; scroll inside its own box on a phone | Line length rules are for prose; numbers read best one row per line |
| Phone | Line height 1.7 under 600px | designmodo: 1.75-2 on mobile vs 1.5 on desktop |
| Big windows | Fluid root size: `clamp(1rem, .6875rem + .390625vw, 1.15625rem)` so body grows from 19px (1280px wide) to 22px (1920px+); size everything in rem/ch so tables, tags and the 68ch column grow with it | Line length stays ~68 characters while the text stops looking tiny in a wide window |
| 1x monitors | Under `max-resolution: 1.5dppx`: root one step larger and `-webkit-text-stroke: .3px` on body text (reset to 0 on headings, bold, labels and buttons). Never set `-webkit-font-smoothing: antialiased` | macOS draws serifs thin without Retina, so text on a 1x external screen looks small and faint |

## Implementation

Put `data-theme="light"` on `<html>`. It keeps the page light even when the OS is dark.

**Artifacts:** the publish skeleton supplies `<html>`, so you can't write the attribute. Instead, put a script before `<style>` that runs before first paint: `document.documentElement.dataset.theme='light';`. If the Artifact contract asks for a guarded `@media (prefers-color-scheme: dark) { :root:not([data-theme="light"]) {...} }` block and a `:root[data-theme="dark"]` block, they may stay only alongside this script: the script always sets `data-theme="light"`, so neither ever fires.

```html
<html lang="en" data-theme="light">
<style>
:root {
  --bg: #f3ebd8; --fg: #2a2118; --muted: #554534; --rule: #d3c3a2; --link: #7a2d10; --box: #ebe1c9;
  color-scheme: light;
  font-size: clamp(1rem, .6875rem + .390625vw, 1.15625rem); /* grows with wide windows */
}
@media (max-resolution: 1.5dppx), (-webkit-max-device-pixel-ratio: 1.5) { /* 1x monitors */
  :root { font-size: clamp(1.0625rem, .75rem + .390625vw, 1.21875rem); }
  body { -webkit-text-stroke: .3px currentColor; }
  :is(h1, h2, h3, h4, h5, h6, b, strong, th, dt, summary, button, code, .tag) { -webkit-text-stroke: 0; }
}
body {
  background: var(--bg); color: var(--fg);
  font: 400 1.1875rem/1.6 Charter, "Iowan Old Style", Georgia, serif; /* 19px at 1280, ~22px at 1920+ */
  max-width: 68ch; margin: 0 auto; padding: 3rem 16px 5rem;
  text-align: left; letter-spacing: 0; font-stretch: 100%; font-kerning: normal; text-rendering: optimizeLegibility;
}
p, ul, ol { margin: 0 0 1.1em; }
h1, h2, h3 { line-height: 1.2; text-align: left; text-wrap: balance; }
h1 { font-size: clamp(26px, 1.2rem + .9vw, 34px); } /* px cap: the fluid root would push a rem cap past 37px */
h2 { font-size: 1.55rem; margin: 3.2rem 0 .8rem; }
:is(body, main, article) > h2:not(:first-child) { padding-top: .9rem; border-top: 2px solid var(--rule); } /* not inside cards */
h3 { font-size: 1.25rem; margin: 2rem 0 .6rem; }
li { margin-bottom: .6em; }
a { color: var(--link); text-underline-offset: .15em; }
.wrap { overflow-x: auto; } /* put each table in <div class="wrap"> */
@media (min-width: 1100px) { .wrap { width: min(1040px, calc(100vw - 48px)); margin-left: calc(50% - min(520px, 50vw - 24px)); } }
table { width: 100%; border-collapse: collapse; font-size: 1rem; line-height: 1.5; font-variant-numeric: tabular-nums; }
th, td { padding: .6em .75em; text-align: left; border-bottom: 1px solid var(--rule); vertical-align: top; }
tbody tr:nth-child(even) { background: color-mix(in srgb, var(--fg) 4%, transparent); }
figcaption, caption, .cap, .note { font-size: 1rem; line-height: 1.55; } /* body colour, not grey */
.tag { font: 600 .75rem/1 system-ui, sans-serif; padding: .15em .4em; border: 1px solid var(--rule); border-radius: 3px; color: var(--muted); }
.box { background: var(--box); border: 1px solid var(--rule); border-radius: 6px; padding: 1em 1.2em; } /* cards, decision blocks */
@media (max-width: 600px) { body { line-height: 1.7; } }
@media print { :root { --bg: #fff; --fg: #000; --box: #f4f4f4; } body { -webkit-text-stroke: 0; } } /* ink on white paper */
</style>
<body>
<style>.textsize{position:fixed;top:12px;right:12px;z-index:10;display:flex;gap:4px}.textsize button{font:600 13px/1 -apple-system,system-ui,sans-serif;min-width:2.5em;margin:0;padding:.45em .5em;background:#f3ebd8;color:#2a2118;border:1px solid #b9a888;border-radius:6px;box-shadow:none;cursor:pointer}.textsize button[aria-pressed="true"]{border-color:#2a2118}.textsize button[aria-disabled="true"]{opacity:.4;cursor:default}html[style*="zoom: 1."] body{overflow-wrap:break-word}html[style*="zoom: 1."] table{max-width:100%;min-width:0}html[style*="zoom: 1."] :is(.wrap,.wide){width:auto;margin-left:auto;margin-right:auto;left:auto;transform:none}@media print{.textsize{display:none}html{zoom:1!important}}</style>
<div class="textsize" role="group" aria-label="Text size"><button type="button" data-step="-1" aria-label="Smaller text">A-</button><button type="button" data-step="0" aria-label="Default text size">A</button><button type="button" data-step="1" aria-label="Larger text">A+</button></div>
<script>(()=>{const S=[.9,1,1.15,1.3],r=document.documentElement,bs=document.currentScript.previousElementSibling.querySelectorAll('button');let i=1;try{const v=S.indexOf(+localStorage.getItem('textsize'));if(v>=0)i=v}catch(e){}
const set=n=>{i=Math.max(0,Math.min(S.length-1,n));r.style.zoom=S[i]===1?'':String(S[i]);bs[0].setAttribute('aria-disabled',String(i===0));bs[2].setAttribute('aria-disabled',String(i===S.length-1));bs[1].setAttribute('aria-pressed',String(i===1))};set(i);
bs.forEach(b=>b.addEventListener('click',()=>{const d=+b.dataset.step;set(d?i+d:1);try{localStorage.setItem('textsize',String(S[i]))}catch(e){}}))})();</script>
```

Every page gets the text-size control above: A- / A / A+ top right (90/100/115/130%), remembered in localStorage `textsize`. Put it right after `<body>` (in an Artifact: first thing in your content) so it runs before content paints; keep the three parts in this order, once per page. It uses CSS `zoom` on `<html>`, not root font-size, so px-sized widths and `clamp(px)` grow with the text and reflow like Cmd+. While zoomed, tables scroll inside themselves and the `.wrap` breakout (and a page's own `.wide`) drop their `vw` widths (`vw` does not shrink under zoom, so they would overflow).

## Writing for the screen

The CSS cannot fix dense writing. For any page someone sits down to read:

- Lead with the point (inverted pyramid). Headings state findings, not topics.
- One idea per bullet, 3 lines or fewer, starting with a bold key phrase. Paragraphs 4 lines or fewer.
- At most 2 numbers per sentence. More numbers go in a table.
- Words before codes: "the link cap (C3)" the first time, never a bare code the reader must look up. Plain words over jargon, about a grade 8 reading level.
- Tables 6 columns or fewer; split or transpose wider ones.
- Source or status labels once per claim, at the end of the sentence, not after every number.

The four web-copy articles behind these rules suggest 14-16px body; this skill keeps the stricter research-backed 18-20px.

For PDFs, use the same values in print units: 11-12pt body, 1.45 leading, about 65 characters per line, ink on white (print paper is already warm).

## Common mistakes

- Any `prefers-color-scheme: dark` rule. On a page without `data-theme="light"` (or pasted into an existing page) it turns the page dark in OS dark mode while the page's own cards, tables and code keep their light colours: light-on-light, unreadable. There is no dark mode: no dark toggle and no working dark palette (an Artifact's contract blocks may stay, see Implementation: the pre-paint script keeps them from ever firing).
- Centering body text or whole sections. Center at most a title line.
- `text-align: justify` on screen.
- Body text at 14-16px "to fit more". Use more height, not smaller type.
- Full-width text on wide monitors. Keep the 68ch cap.
- Gray-on-gray "elegant" body text below 7:1 contrast.
- A near-white page (#fff, #fbf9f4): tiring over a long read. Use the warm paper.
- Body text in px: it will not grow on wide windows. Use rem.
- Perfect body text with 14px tables, grey 14px captions and 11px capital-letter tags: the numbers become the hardest part to read.
- Bullets that are really paragraphs (5+ lines, 4+ numbers each).
- A 3-4 line H1 at display size: the page opens on a paragraph in big type.

## Limits

This skill cannot restyle the Claude Docs viewer. Its theme and column come from claude.ai.
