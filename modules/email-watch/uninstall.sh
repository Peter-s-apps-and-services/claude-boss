#!/bin/bash
# Stops and removes the email-watch launchd job. Keeps ~/.claude/automation/email-watch (state, config)
# unless --purge. Test hooks as in install.sh.
set -euo pipefail
DIR="${EW_DIR:-$HOME/.claude/automation/email-watch}"
AGENTS="${EW_AGENTS:-$HOME/Library/LaunchAgents}"
LAUNCHCTL="${LAUNCHCTL:-launchctl}"
for L in com.claudeboss.emailwatch com.peterv.emailwatch; do
  $LAUNCHCTL bootout "gui/$(id -u)/$L" 2>/dev/null || true
  rm -f "$AGENTS/$L.plist"
done
if [[ "${1:-}" == "--purge" ]]; then rm -rf "$DIR"; echo "Removed job and $DIR"
else rm -f "$DIR/.module-version" "$DIR/watch.sh" "$DIR/filter.py"; echo "Removed job; state kept in $DIR (--purge deletes it)"; fi
