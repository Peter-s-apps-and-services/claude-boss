#!/bin/sh
# Starts an isolated test instance of a bundled build: copies the bundle into <scratch>/test.app under
# its own bundle id (UserDefaults and quits then never reach the real app), then launches it with a
# scratch home and vault and a haiku manager. Usage: scripts/test-instance.sh <scratch dir> [app bundle]
# It runs in the background (BOSS_BACKGROUND=1): it never takes focus. Drive it with scripts/test-drive.swift and
# /api/peek + /api/action type, never System Events (see README, Developing). Prints the app's PID; stop it with `kill <pid>`.
set -eu
[ $# -ge 1 ] || { echo "usage: $0 <scratch dir> [app bundle]" >&2; exit 64; }
S=$(mkdir -p "$1" && cd "$1" && pwd -P)
SRC=${2:-"$(cd "$(dirname "$0")/.." && pwd)/build/Claude Boss.app"}
[ -d "$SRC" ] || { echo "no bundle at $SRC (run scripts/bundle.sh)" >&2; exit 1; }
rm -rf "${S:?}/test.app"
cp -R "$SRC" "$S/test.app"
plutil -replace CFBundleIdentifier -string com.peterv.claudeboss.test "$S/test.app/Contents/Info.plist"
codesign --force --sign - "$S/test.app" 2>/dev/null
mkdir -p "$S/home" "$S/vault/AI/Claude Boss"
env -u BOSS_PORT -u BOSS_API_TOKEN -u BOSS_TOKEN -u BOSS_BIN -u BOSS_CURLRC -u BOSS_SESSION -u CLAUDECODE -u CLAUDE_CONFIG_DIR \
  CFFIXED_USER_HOME="$S/home" BOSS_VAULT="$S/vault" BOSS_MANAGER_MODEL="${BOSS_MANAGER_MODEL:-haiku}" BOSS_BACKGROUND="${BOSS_BACKGROUND:-1}" \
  "$S/test.app/Contents/MacOS/ClaudeBoss" > "$S/app.log" 2>&1 &
echo $!
