---
name: readable-text
description: Use when building any page, artifact, report, PDF or HTML document meant to be read on a screen, or when someone says text is hard to read, too small, too wide, too dark, centered, cramped, or asks for a newspaper / book / editorial reading look.
---

# Readable Text

## Overview

Set long-form screen text the way the reading research supports: dark text on a warm light page, large type, a 60-75 character line, open leading, left-aligned. Light is the default every time; dark is a reader's choice behind a toggle, never automatic.

## Rules and evidence

| Choice | Rule | Evidence |
| --- | --- | --- |
| Polarity | Dark text on light background by default | Strong: positive polarity reads and proofreads better, more so at small sizes and for older readers (Buchner & Baumgartner 2007; Piepenbrock et al. 2013) |
| Dark mode | Only via a manual toggle; never follow the OS. Dark gray (#17191d), not black; off-white text | Moderate: pure white on black causes halation, worst with astigmatism |
| Size | Body 18-20px (1.125-1.25rem); never below 16px | Strong: larger text improved reading and comprehension up to ~18pt (Rello, Pielot & Marcos, CHI 2016) |
| Line length | `max-width: 68ch` (60-75 characters); never above 80 | Strong for comfort and WCAG 1.4.8; very long lines read slightly faster but feel worse (Dyson & Haselgrove 2001) |
| Line height | 1.5-1.6 for body, 1.2 for headings | WCAG 1.4.8 (≥1.5); Rello et al. 2016 |
| Alignment | Left-aligned, ragged right. Never justify body text. Center only one-line titles | WCAG 1.4.8; justified text makes uneven word gaps, worse for dyslexic readers |
| Paragraphs | 1em+ gap between paragraphs, not indents | WCAG 1.4.12 spacing guidance |
| Font | One familiar text face with a large x-height, regular weight, normal width (`font-stretch: 100%`). No condensed, light (<400) or italic body text, no all-caps paragraphs | Serif vs sans: no reliable difference on modern screens (Bernard et al. 2003). Italics hurt dyslexic readers (Rello & Baeza-Yates 2013) |
| Letter spacing | 0 for body; never negative on body | Extra spacing helps dyslexic readers (Zorzi et al. 2012); tight spacing hurts everyone |
| Contrast | Near-black on off-white, ≥7:1; avoid pure #000 on #fff | WCAG 1.4.6 (AAA). The warm off-white is a newspaper convention to cut glare: preference, not proven |

## Implementation

Put `data-theme="light"` on `<html>`. It keeps the page light even when the OS is dark, and still satisfies the artifact-design dark-mode contract.

**Artifacts:** the publish skeleton supplies `<html>`, so you can't write the attribute. Instead, put a script before `<style>` that runs before first paint: `let t='light'; try{ if(localStorage.getItem('theme')==='dark') t='dark' }catch{}; document.documentElement.dataset.theme=t;`. The toggle script then only flips the value and updates the button label.

```html
<html lang="en" data-theme="light">
<style>
:root {
  --bg: #fbf9f4; --fg: #1f2124; --muted: #5a5f66; --rule: #ddd8cc; --link: #1f4e79;
  color-scheme: light;
}
/* Why: the artifact contract wants OS dark mode honored; the light default above opts out of it. */
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) { --bg: #17191d; --fg: #e4e1da; --muted: #a3a8af; --rule: #34383f; --link: #8db8e8; color-scheme: dark; }
}
:root[data-theme="dark"] { --bg: #17191d; --fg: #e4e1da; --muted: #a3a8af; --rule: #34383f; --link: #8db8e8; color-scheme: dark; }
body {
  background: var(--bg); color: var(--fg);
  font: 400 1.1875rem/1.6 Charter, "Iowan Old Style", Georgia, serif; /* 19px */
  max-width: 68ch; margin: 0 auto; padding: 3rem 16px 5rem;
  text-align: left; letter-spacing: 0; font-stretch: 100%; font-kerning: normal;
}
p, ul, ol { margin: 0 0 1.1em; }
h1, h2, h3 { line-height: 1.2; text-align: left; text-wrap: balance; }
h1 { font-size: 2.2rem; } h2 { font-size: 1.55rem; margin: 2.6rem 0 .8rem; } h3 { font-size: 1.25rem; margin: 2rem 0 .6rem; }
a { color: var(--link); text-underline-offset: .15em; }
table { width: 100%; border-collapse: collapse; font-size: .95rem; line-height: 1.45; font-variant-numeric: tabular-nums; }
th, td { padding: .5em .75em; text-align: left; border-bottom: 1px solid var(--rule); vertical-align: top; }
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

For PDFs, use the same values in print units: 11-12pt body, 1.45 leading, about 65 characters per line, black on white.

## Common mistakes

- Following `prefers-color-scheme` alone, so the page opens dark. Keep `data-theme="light"`.
- Centering body text or whole sections. Center at most a title line.
- `text-align: justify` on screen.
- Body text at 14-16px "to fit more". Use more height, not smaller type.
- Full-width text on wide monitors. Keep the 68ch cap.
- Gray-on-gray "elegant" body text below 7:1 contrast.

## Limits

This skill cannot restyle the Claude Docs viewer. Its theme and column come from claude.ai.
