---
name: explainer
description: Use when a team reports findings, research, eval or test results, or a cost model to the user: answer first, sourced numbers, a pick, as a page.
---

# explainer

A page that answers a question with evidence. Load `boss:review-page` first: it sets the file, URL, review line and question. This skill adds what a report needs.

## Order on the page

1. **The answer** in 1-3 sentences: the recommendation, the verdict or the number the user asked for.
2. **Decisions** for the user in one block: each decision, the options (one `- [ ]` line each), your pick and why. The same block goes to mgr as `Question for <user>` (see `boss:review-page`). No decisions hidden further down.
3. **Why**: the evidence, most important first. Detail and method last.

## Every number is tagged

Every number on the page is covered by one tag, shown as a small label at the end of its sentence or table cell, with its source in a tooltip or footnote. Several numbers from one source in one sentence share one tag; never a tag after every number. When one sentence mixes sources (a LIVE number and an ESTIMATE), split the sentence or tag each number. Tags are quiet: 12px or more, muted outline, no letter-spacing (`readable-text`), so they do not break the sentence.

| Tag | Means | Source to cite |
|---|---|---|
| LIVE | measured now from the running system or real data | command or query + when it ran |
| EXTRACT | copied from a file, log or document | path (+ line) |
| RESEARCH | from outside sources | URL + date read |
| ESTIMATE | your calculation or guess | the formula and its inputs |

Claims about code cite `file:line` evidence; a claim you could not check locally is not on the page. A figure built from LIVE inputs is ESTIMATE with the formula shown.

- Under each table or chart, its counting rule ("accepted/s = accepted / 15 s").
- Unknown inputs (volume, price): show per-1,000 cost plus a 3-row sensitivity table, not one guessed total.
- Missing values say "Not recorded", never a guess or blank. Bad data is flagged, not charted ("95% of polls failed, so p50 is not real").
- Savings also show the cost that stays. A spend ask is one explicit number.
- End with "How this was counted": inputs, what counts, what was excluded, why an earlier number differed.

## Charts and diagrams

- Charts: load `dataviz` (if installed) before the first chart. One chart per point; caption says what to notice.
- Diagrams only when they explain a mechanism the text can't (flow, architecture, timeline). Use `artifact-diagramming` ideas (if installed): inline SVG, real component names, readable on the light page. No decorative diagrams.

## Before DONE

- Re-check every number against the raw data (re-run the query or re-read the file). Write "numbers checked against <source>" in the log.
- Then `boss:design-qa` as `boss:review-page` says, including its geometry gate: every diagram arrow and box must pass (`0/0/0/0`), and its polish review must read `POLISH: PASS`, before you report.
