#!/bin/bash
# Self-test for scripts/gate.mjs: every fixture must give its expected exit code and failure kinds.
# usage: gate-fixtures/run.sh [outdir]   -> prints PASS/FAIL per fixture, exit 1 on any mismatch
set -u
here="$(cd "$(dirname "$0")" && pwd)"
gate="$here/../scripts/gate.mjs"
out="${1:-$(mktemp -d -t gate-fixtures)}"
mkdir -p "$out"
bad=0
# fixture | expected exit | failure kinds that must appear (space separated, empty = none)
while IFS='|' read -r f want kinds; do
  [ -z "$f" ] && continue
  log="$out/${f%.html}.log"
  node "$gate" "$here/$f" "$out/${f%.html}" > "$log" 2>&1 < /dev/null
  got=$?
  ok=1
  [ "$got" = "$want" ] || ok=0
  for k in $kinds; do grep -q "FAIL [a-z]*/$k " "$log" || ok=0; done
  [ "$want" = 0 ] && ! grep -q "= 0/0/0/0 at" "$log" && ok=0
  if [ $ok = 1 ]; then echo "PASS $f (exit $got${kinds:+, $kinds})"; else echo "FAIL $f: exit $got (want $want), kinds wanted: ${kinds:-none}; see $log"; bad=1; fi
done <<'EOF'
fixed-arrow.html|0|
ok-page.html|0|
ok-clipx.html|0|
broken-arrow.html|1|shaft-past-tip head-too-small
arrow-tip-in-target.html|1|tip-in-target
arrow-clipped.html|1|head-clipped
arrow-detached.html|1|start-detached
arrow-off-centre.html|1|off-centre
arrow-covered.html|1|head-covered
arrow-wrong-way.html|1|head-wrong-way
arrow-marker-crossing.html|1|crosses-box
text-overflow.html|1|text-overflow text-cut
box-overlap.html|1|box-overlap
arrow-glyph-in-panel.html|1|head-too-small
text-cut-lines.html|1|text-cut
narrow-only.html|1|layout-width
no-viewport.html|1|layout-width
EOF
# narrow-only must pass at a laptop width: the failure is phone-only
node "$gate" "$here/narrow-only.html" "$out/narrow-only-1440" --widths 1440 > "$out/narrow-only-1440.log" 2>&1 \
  && echo "PASS narrow-only.html at 1440 (phone-only failure)" || { echo "FAIL narrow-only.html should pass at 1440"; bad=1; }
[ $bad = 0 ] && echo "ALL PASS ($out)" || echo "SOME FAILED ($out)"
exit $bad
