#!/bin/bash
# Installs the optional email-watch module: copies watch.sh + filter.py to ~/.claude/automation/email-watch,
# writes config.env once (never overwritten) and loads launchd job com.claudeboss.emailwatch (every 10 min).
# Safe to re-run; scripts/install.sh re-runs it with --yes when VERSION changes. Replaces the legacy
# com.peterv.emailwatch job, keeping its state (cursor, seen, acked, queue, run.log).
# Needs: claude on PATH, signed in, with the claude.ai Gmail connector enabled.
# Test hooks: EW_DIR (install dir), EW_AGENTS (LaunchAgents dir), LAUNCHCTL (e.g. "echo").
set -euo pipefail
SRC="$(cd "$(dirname "$0")" && pwd)"
DIR="${EW_DIR:-$HOME/.claude/automation/email-watch}"
AGENTS="${EW_AGENTS:-$HOME/Library/LaunchAgents}"
LAUNCHCTL="${LAUNCHCTL:-launchctl}"
LABEL=com.claudeboss.emailwatch; LEGACY=com.peterv.emailwatch
YES=0; EMAIL=""; NAME=""; NTFY=""
while (( $# )); do
  case "$1" in
    --yes) YES=1 ;;
    --email) EMAIL="${2:?--email needs a value}"; shift ;;
    --name) NAME="${2:?--name needs a value}"; shift ;;
    --ntfy) NTFY="${2:?--ntfy needs a value}"; shift ;;
    *) echo "usage: $0 [--yes] [--email you@x.com] [--name Name] [--ntfy topic]" >&2; exit 2 ;;
  esac
  shift
done

mkdir -p "$DIR" "$AGENTS"
CONF="$DIR/config.env"
if [[ ! -f "$CONF" ]]; then
  # Migration: the legacy install kept the topic in ntfy_topic.txt.
  if [[ -z "$NTFY" && -f "$DIR/ntfy_topic.txt" ]]; then
    NTFY=$(tr -d '[:space:]' < "$DIR/ntfy_topic.txt")
    [[ "$NTFY" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { echo "warning: ntfy_topic.txt topic not usable, skipped (set EW_NTFY_TOPIC in config.env)" >&2; NTFY=""; }
  fi
  if (( ! YES )); then
    [[ -t 0 ]] || { echo "no config.env yet: run interactively or pass --yes --email ... --name ..." >&2; exit 1; }
    [[ -n "$EMAIL" ]] || read -rp "Gmail address to watch: " EMAIL
    [[ -n "$NAME" ]] || read -rp "Your first name (used in the prompt): " NAME
    if [[ -z "$NTFY" ]]; then
      echo "ntfy pushes go to the public ntfy.sh server in plaintext (sender, subject, the ask)."
      echo "Anyone who knows the topic can read them: use a long random one, or leave it empty."
      read -rp "ntfy.sh topic for phone pushes (empty = none): " NTFY
    fi
  fi
  # Values land in a sourced file and in the model prompt: allow only plain characters.
  [[ "$EMAIL" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$ ]] || { echo "invalid or missing --email" >&2; exit 1; }
  # Any script (é, Hebrew) is fine; only what would break the quoted EW_NAME="..." line is refused.
  [[ -n "$NAME" && ${#NAME} -le 40 && "$NAME" != *[\"\$\`\\]* && "$NAME" != *$'\n'* ]] || { echo "invalid or missing --name (at most 40 characters, no quotes, \$, \` or \\)" >&2; exit 1; }
  [[ -z "$NTFY" || "$NTFY" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { echo "invalid --ntfy topic" >&2; exit 1; }
  CLAUDE_BIN=$(command -v claude || echo "$HOME/.local/bin/claude")
  umask 077
  printf 'EW_EMAIL=%s\nEW_NAME="%s"\nEW_NTFY_TOPIC=%s\nEW_CLAUDE_BIN="%s"\n' "$EMAIL" "$NAME" "$NTFY" "$CLAUDE_BIN" > "$CONF"
  umask 022
  echo "Wrote $CONF"
else
  echo "Keeping $CONF"
fi

# Don't cut a run in half: take watch.sh's own lock (wait max 5 min; a run takes ~1 min).
[[ -d "$DIR/.lock" ]] && echo "email-watch run in progress, waiting for it..."
GOT=0; for _ in $(seq 60); do mkdir "$DIR/.lock" 2>/dev/null && { GOT=1; break; }; sleep 5; done
(( GOT )) && trap 'rmdir "$DIR/.lock" 2>/dev/null' EXIT
# temp + mv: a new inode, so a bash already reading the old watch.sh is never handed new code
for f in watch.sh filter.py; do cp "$SRC/$f" "$DIR/.$f.new"; mv -f "$DIR/.$f.new" "$DIR/$f"; done
sed -e "s#__DIR__#$DIR#g" -e "s#__LABEL__#$LABEL#g" "$SRC/emailwatch.plist" > "$AGENTS/$LABEL.plist"

UID_=$(id -u)
if [[ -f "$AGENTS/$LEGACY.plist" ]] || $LAUNCHCTL list "$LEGACY" >/dev/null 2>&1; then
  $LAUNCHCTL bootout "gui/$UID_/$LEGACY" 2>/dev/null || true
  rm -f "$AGENTS/$LEGACY.plist" "$DIR/$LEGACY.plist"
  echo "Replaced legacy job $LEGACY (state kept)"
fi
rm -f "$DIR/ntfy_topic.txt"   # now in config.env
$LAUNCHCTL bootout "gui/$UID_/$LABEL" 2>/dev/null || true
# bootstrap right after bootout can fail (EIO) while launchd still tears the old job down: retry.
for i in 1 2 3 4 5; do
  $LAUNCHCTL bootstrap "gui/$UID_" "$AGENTS/$LABEL.plist" 2>/dev/null && break
  (( i == 5 )) && { echo "launchctl bootstrap $LABEL failed" >&2; exit 1; }
  sleep 2
done
cp "$SRC/VERSION" "$DIR/.module-version"
echo "email-watch $(cat "$SRC/VERSION") installed: $LABEL every 10 min, log $DIR/run.log"
echo "Needs the claude.ai Gmail connector on the account claude uses; the first run's log line shows MISSING-TOOLS if it is off."
