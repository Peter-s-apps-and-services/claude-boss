#!/bin/sh
# Opt-in live check that app messages never merge with a half-typed draft, against the REAL
# claude binary (haiku, a few cents). Rerun after Claude Code upgrades: it relies on
# ctrl+s = chat:stash and on the prompt box layout. Prints PASS/FAIL per case; exit 1 on any FAIL.
set -eu
cd "$(dirname "$0")/check-courier"
swift build -q
dir=$(mktemp -d) && dir=$(cd "$dir" && pwd -P)
fail=0
for mode in idle busy; do
    echo "== $mode"
    .build/debug/check-courier "$dir" "$dir/prompts-$mode.log" "$mode" || fail=1
done
# The runs leave a transcript folder under ~/.claude/projects; drop it with the scratch dir.
t="$HOME/.claude/projects/$(printf %s "$dir" | sed 's/[^A-Za-z0-9]/-/g')"
[ -d "$t" ] && rm -rf "$t"
rm -rf "$dir"
[ $fail -eq 0 ] && echo "ALL PASS" || { echo "FAIL"; exit 1; }
