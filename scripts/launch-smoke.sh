#!/bin/sh
# Release gate: launches the built app as a background test instance with a scratch email queue whose
# lines are all already handled (the 0.13.77/0.14.0 launch crash: nothing to pin trapped in pumpMailQueue)
# and fails unless the pump ran and the app is still alive at least 15 s after launch.
# Usage: scripts/launch-smoke.sh [app bundle]   (default build/Claude Boss.app; run scripts/bundle.sh first)
set -eu
cd "$(dirname "$0")/.."
S=$(mktemp -d "${TMPDIR:-/tmp}/boss-smoke.XXXXXX")
S=$(cd "$S" && pwd -P)   # /private/var/...: the form lsof reports, so the cwd match below works
rmdir "$S"               # test-instance.sh marks (and later deletes) only a dir it creates
M="$S-mail" PID=
cleanup() {
  scripts/test-instance.sh --stop "$S" >/dev/null 2>&1 && { rm -rf "$M"; return; }
  # A crashed or hung app can leave itself or its manager running: stop the app and processes whose cwd is in $S.
  [ -z "$PID" ] || ! ps -p "$PID" -o command= | grep -qF "$S/test.app/" || kill -9 "$PID" 2>/dev/null || true
  for p in $(lsof -a -d cwd -Fpn 2>/dev/null | S="$S" awk '/^p/ { p = substr($0, 2) } /^n/ { d = substr($0, 2); if (d == ENVIRON["S"] || index(d, ENVIRON["S"] "/") == 1) print p }'); do kill "$p" 2>/dev/null || true; done
  sleep 3
  scripts/test-instance.sh --stop "$S" || echo "launch smoke: could not clean up $S" >&2
  rm -rf "$M"
}
trap cleanup EXIT
mkdir -p "$M"; : > "$M/watch.sh"
i=0; while [ $i -lt 56 ]; do echo '{"from":"f","subject":"s","ask":"a"}' >> "$M/queue.jsonl"; i=$((i+1)); done
# No acked.txt: the pump then starts after the last line (nothing to pin, the same path as a fully acked
# queue) and writes acked.txt = 56, which proves it ran (it waits for restore and preflight).
PID=$(BOSS_TEST_MAIL_DIR="$M" scripts/test-instance.sh --seed "$S" ${1:+"$1"})
t=0
while [ $t -lt 90 ]; do
  sleep 1; t=$((t+1))
  kill -0 "$PID" 2>/dev/null || {
    echo "launch smoke: FAIL (app exited after ${t} s; see ~/Library/Logs/DiagnosticReports)" >&2; tail -20 "$S/app.log" >&2 || true; exit 1; }
  [ $t -lt 15 ] || [ "$(cat "$M/acked.txt" 2>/dev/null)" != 56 ] || { echo "launch smoke: PASS (pump ran, alive after ${t} s)"; exit 0; }
done
echo "launch smoke: FAIL (alive, but the mail pump never ran in 90 s: preflight blocked? the test account must be logged in)" >&2; exit 1
