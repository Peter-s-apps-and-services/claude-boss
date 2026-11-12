#!/bin/sh
# Builds and installs "Claude Boss.app" into /Applications when writable without sudo
# (admin users), else ~/Applications. Never uses sudo.
# Home Edition is opt-in: `install.sh --home` adds "Claude Boss Home.app" once. After that every
# install.sh (and UPDATE) rebuilds it too, as long as it is installed. Delete it to opt out.
# `--print-editions` only prints which apps would be installed (tests use it; INSTALL_DIR overrides the folder).
# UPDATE runs it in two steps so the app stays usable while it builds:
#   --stage DIR   build and copy the apps into DIR (plus DIR/.stamp "version sha"); installs nothing.
#   --staged DIR  install the apps a --stage run left in DIR (no build), then remove DIR.
set -eu
HOME_FLAG=0; PRINT=0; STAGE=""; STAGED=""
while [ $# -gt 0 ]; do
  case "$1" in
    --home) HOME_FLAG=1 ;;
    --print-editions) PRINT=1 ;;
    --stage) STAGE=${2:?--stage needs a folder}; shift ;;
    --staged) STAGED=${2:?--staged needs a folder}; shift ;;
    *) echo "usage: $0 [--home] [--print-editions] [--stage DIR | --staged DIR]" >&2; exit 2 ;;
  esac
  shift
done

if [ -n "${INSTALL_DIR:-}" ]; then
  DIR=$INSTALL_DIR
elif [ -w /Applications ]; then
  DIR=/Applications
else
  DIR="$HOME/Applications"
fi
NAMES="Claude Boss"
if [ "$HOME_FLAG" = 1 ] || [ -d "$DIR/Claude Boss Home.app" ]; then NAMES="Claude Boss|Claude Boss Home"; fi
if [ "$PRINT" = 1 ]; then echo "$NAMES"; exit 0; fi

cd "$(dirname "$0")/.."
SRC=build
if [ -n "$STAGED" ]; then
  [ -f "$STAGED/.stamp" ] || { echo "no finished build in $STAGED: nothing installed" >&2; exit 1; }
  SRC=$STAGED
else

if ! command -v swift >/dev/null 2>&1; then
  echo "swift not found: install Xcode Command Line Tools with xcode-select --install" >&2
  exit 1
fi
SWIFT_MAJOR=$(swift --version 2>/dev/null | sed -n 's/.*Swift version \([0-9]*\)\..*/\1/p' | head -1)
if [ "${SWIFT_MAJOR:-0}" -lt 6 ]; then
  echo "Swift 6.0 or newer is needed (found: ${SWIFT_MAJOR:-unknown}): update Xcode Command Line Tools" >&2
  exit 1
fi

# A stable signing identity keeps macOS privacy grants across rebuilds. Create it only when someone
# can answer the password prompt: UPDATE runs this with stdin=/dev/null. BOSS_NO_SIGNING_CERT=1 skips it.
if [ "${BOSS_NO_SIGNING_CERT:-}" != 1 ] && ! security find-identity -v -p codesigning | grep -q '"Claude Boss Dev"'; then
  if [ -t 0 ]; then
    echo "Creating a self-signed \"Claude Boss Dev\" code-signing certificate (for you only, in your login keychain; no admin needed, macOS may ask for your login password once)."
    ./scripts/make-signing-cert.sh || echo "warning: signing certificate not set up; building ad-hoc (run ./scripts/make-signing-cert.sh to retry)" >&2
  else
    echo "warning: no \"Claude Boss Dev\" signing certificate: building ad-hoc, so macOS re-asks for privacy grants after updates. Run ./scripts/make-signing-cert.sh once in Terminal." >&2
  fi
fi

./scripts/bundle.sh

if [ -n "$STAGE" ]; then
  # Built into STAGE.tmp first, renamed at the end: a failed build never leaves a half-staged folder.
  rm -rf "$STAGE.tmp"; mkdir -p "$STAGE.tmp"
  for A in build/*.app; do ditto "$A" "$STAGE.tmp/$(basename "$A")"; done
  P="build/Claude Boss.app/Contents/Info.plist"
  echo "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$P") $(/usr/libexec/PlistBuddy -c 'Print BossGitSha' "$P")" > "$STAGE.tmp/.stamp"
  rm -rf "$STAGE"; mv "$STAGE.tmp" "$STAGE"
  echo "Staged $(cat "$STAGE/.stamp") in $STAGE (not installed)"
  exit 0
fi
fi

if [ "$DIR" = "$HOME/Applications" ] && [ -z "${INSTALL_DIR:-}" ]; then
  mkdir -p "$DIR"
  echo "/Applications is not writable for $(whoami) (not an admin user): installing into ~/Applications instead."
fi
# Every edition already installed (plus Home with --home), so UPDATE in either app updates both.
# Copied next to the old app first, then swapped: a failed copy leaves the installed app as it was.
IFS='|'
for NAME in $NAMES; do
  [ -d "$SRC/$NAME.app" ] || { echo "warning: $SRC has no $NAME.app, left as it was" >&2; continue; }
  rm -rf "$DIR/.$NAME.app.new"
  ditto "$SRC/$NAME.app" "$DIR/.$NAME.app.new"
  rm -rf "$DIR/$NAME.app"
  mv "$DIR/.$NAME.app.new" "$DIR/$NAME.app"
done
unset IFS
[ -n "$STAGED" ] && rm -rf "$STAGED"
# UPDATE finds this clone through a local pref (not the bundle, so a shared copy carries no path).
# A scratch install (INSTALL_DIR) leaves the real prefs alone.
if [ -z "${INSTALL_DIR:-}" ]; then
  IFS='|'
  for NAME in $NAMES; do
    ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$DIR/$NAME.app/Contents/Info.plist" 2>/dev/null) || continue
    defaults write "$ID" BossRepoPath "$(pwd -P)"
  done
  unset IFS
fi
DEST="$DIR/Claude Boss.app"

# Optional modules (modules/<name>): keep installed ones current. Only a module whose installed
# .module-version differs from the repo's is re-run, with --yes (it never rewrites the user's config).
# A failing module only warns: the app is already installed. Modules live in ~/.claude/automation and
# run on the work account only (Home has none): never let a shell's CLAUDE_CONFIG_DIR (direnv) reach them.
# A scratch install (INSTALL_DIR: tests, test instances) never touches the real ~/.claude.
[ -n "${INSTALL_DIR:-}" ] || for M in modules/*/; do
  M=${M%/}; N=${M#modules/}
  V="$HOME/.claude/automation/$N/.module-version"
  [ -f "$V" ] && [ -f "$M/VERSION" ] || continue
  [ "$(cat "$V")" = "$(cat "$M/VERSION")" ] && continue
  echo "Updating module $N to $(cat "$M/VERSION")"
  env -u CLAUDE_CONFIG_DIR "$M/install.sh" --yes </dev/null || echo "warning: module $N update failed; run $M/install.sh yourself" >&2
done

echo ""
echo "Installed: $DEST"
case "$NAMES" in *Home*) echo "           $DIR/Claude Boss Home.app (Home Edition: personal account in ~/.claude-personal)" ;; esac
cat <<EOF

Next steps:
  1. Open it:  open "$DEST"
  2. First launch shows SETUP: your name, a workspace folder (Tasks.md, Rules.md,
     Logs/) and your projects folder. SETTINGS in the top bar reopens it later.
     START launches the manager on your Claude plan; an empty Tasks.md is safe.
  3. Built from source, so it opens with no Gatekeeper prompt. A copy sent to
     another Mac (zip, AirDrop) is quarantined: click Done, then System Settings >
     Privacy & Security > Open Anyway. Right-click > Open no longer works.
EOF
