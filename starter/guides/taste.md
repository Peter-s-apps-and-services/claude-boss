# Starter: Set up a Taste folder

Purpose: collect designs the user likes so teams doing design work match their taste.

## What the user gets
A `Taste/` folder in the workspace with a Taste.md file and saved images. Teams read it before any design or UI work.

## Steps
1. mgr: create `<workspace>/Taste/` and `<workspace>/Taste/images/`. If they already exist, keep everything in them.
2. mgr: if Taste.md doesn't exist, create it with this header:
   ```markdown
   # Taste
   Designs I like, and why. Teams read this before design or UI work.

   ## Recurring threads
   (Patterns that show up across several entries. mgr fills this in over time.)

   ## Entries
   ```
3. mgr: ask the user for 2-3 screenshots or links of designs they like: apps, sites, posters, anything.
4. user: drop the images into the chat, or paste the links.
5. mgr: save each image as `images/YYYY-MM-DD-short-name.ext` (today's date, a few lowercase words). For a link, save the link.
6. mgr: for each one, ask what they like about it, then add one entry under "Entries":
   `- YYYY-MM-DD short-name: what it is. What they like: ... ![](images/YYYY-MM-DD-short-name.png)` (or the link).
7. mgr: if two or more entries share something (a color, density, a type of font), add it as a line under "Recurring threads".

## Verify
Taste.md has the header and one entry per item, and every image path in it exists.

## Done when
At least two entries are saved and the user is happy with them. Mark the task `[x]`.

## If they skip or want it changed
Skip: mark `[-]`. They can add entries later by sending mgr a screenshot and saying "add this to Taste".

## Edition note
Same in both editions.
