---
name: readable-text
description: Use when building any page, artifact, report, PDF or HTML document meant to be read on a screen, or when someone says text is hard to read, too small, too wide, too dark, centered, cramped, too dense (walls of text, tiny tables or labels), or asks for a newspaper / book / editorial reading look.
---

# Readable Text

## Overview

Set long-form screen text the way the reading research supports: brown-black ink on a warm newspaper-paper page, large type, a 60-75 character line, open leading, left-aligned. Light is the default every time; dark is a reader's choice behind a toggle, never automatic.

Big body text is not enough. A page with perfect 19px body still reads badly when the tables, captions and labels that carry the numbers are 11-14px, and when every bullet is a 6-line paragraph. Secondary text and chunking get rules too.

## Rules and evidence

| Choice | Rule | Evidence |
| --- | --- | --- |
| Polarity | Dark text on light background by default | Strong: positive polarity reads and proofreads better, more so at small sizes and for older readers (Buchner & Baumgartner 2007; Piepenbrock et al. 2013) |
| Dark mode | Only via a manual toggle; never follow the OS. A warm dark brown (#1f1a14), not black or blue-black; warm off-white text (#ece2cc) | Moderate: pure white on black causes halation, worst with astigmatism |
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

Put `data-theme="light"` on `<html>`. It keeps the page light even when the OS is dark, and still satisfies the artifact-design dark-mode contract.

**Artifacts:** the publish skeleton supplies `<html>`, so you can't write the attribute. Instead, put a script before `<style>` that runs before first paint: `let t='light'; try{ if(localStorage.getItem('theme')==='dark') t='dark' }catch{}; document.documentElement.dataset.theme=t;`. The toggle script then only flips the value and updates the button label.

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
/* Why: the artifact contract wants OS dark mode honored; the light default above opts out of it. */
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) { --bg: #1f1a14; --fg: #ece2cc; --muted: #b9aa90; --rule: #40372b; --link: #eda67f; --box: #2a241c; color-scheme: dark; }
}
:root[data-theme="dark"] { --bg: #1f1a14; --fg: #ece2cc; --muted: #b9aa90; --rule: #40372b; --link: #eda67f; --box: #2a241c; color-scheme: dark; }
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
.theme-toggle { position: fixed; top: 12px; right: 12px; font: inherit; font-size: .85rem; padding: .3em .7em;
  background: var(--bg); color: var(--fg); border: 1px solid var(--rule); border-radius: 6px; cursor: pointer; }
</style>
<button class="theme-toggle" type="button" aria-label="Switch light or dark">Dark</button>
<script>
// Why try/catch: storage throws in private windows and previews; the page must still work.
(() => {
  const root = document.documentElement, btn = document.querySelector('.theme-toggle');
  const set = t => { root.dataset.theme = t; btn.textContent = t === 'dark' ? 'Light' : 'Dark'; };
  try { if (localStorage.getItem('theme') === 'dark') set('dark'); } catch {}
  btn.addEventListener('click', () => {
    const next = root.dataset.theme === 'dark' ? 'light' : 'dark';
    set(next);
    try { localStorage.setItem('theme', next); } catch {}
  });
})();
</script>
```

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

- Following `prefers-color-scheme` alone, so the page opens dark. Keep `data-theme="light"`.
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
