---
name: mockup
description: Use to mock up or sketch UI options (screen, tile, row, layout, state) before building: one HTML page, 3-4 options side by side.
---

# mockup

A mockup lets the user pick a design before code is written. Load `boss:review-page` first: it sets the file, the URL, the review line and the question. This skill adds what a mockup page needs.

## Ground it in the real app (step 1, before drawing)

Read the app's code and copy its real values into the page: colours (palette file), fonts, sizes, borders, spacing, the component that changes and its neighbours. Note each one in the plan with `file:line`. Do not invent a style; The user's Taste file (if any) only fills gaps the app leaves open.

Find the real sizes: the smallest and largest the element is ever shown at (window widths, grid densities, longest real name, empty list, 1 item, 50 items). Use real content from the app or its data, not lorem ipsum.

## The page

- **3-4 options that differ in idea**, not in colour shades. Name each by its idea ("A thin bar", "B pips"). If two options collapse into one, replace one.
- **Every realistic state** for every option in one grid (option x state): empty, typical, full/overflow, error/blocked, loading, selected, disabled, whatever the element really has.
- **Real density:** show each option at the smallest and the largest real size, inside its real surroundings (the title bar, the grid, the window), not floating on a blank canvas.
- **Hover and expanded views** drawn next to the closed state, not only on real hover.
- **Recommendation at the top:** the option you would build, the runner-up, and one line on why. Then the decision for the user as `Question for <user>` via mgr (see `boss:review-page`).
- Under the grid: a comparison table on the criteria that decide it (reads at the smallest size, clashes with alarm colours, scales to the largest data, build cost in files).
- Alarm colours stay exclusive: no option adds a second red/green next to the app's warning colours.

## Rules

- No app code changes, no commits. The page is the only output.
- Static HTML/CSS; a little vanilla JS only to switch states or sizes.
- Before DONE run `boss:design-qa` at the real sizes above (the smallest one is where options break). Its geometry gate (arrows, text overflow, overlap, sideways scroll) must read `0/0/0/0`; a mockup with any non-zero count, or without `POLISH: PASS` from its polish review, is not done.
