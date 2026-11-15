#!/bin/sh
# Builds "Claude Boss.app" and "Claude Boss Home.app" with Command Line Tools only (no Xcode project needed).
# One binary, two bundles: the edition comes from the BossEdition Info.plist key (see Sources/BossCore/Edition.swift).
set -eu
cd "$(dirname "$0")/.."
swift build -c release
# Icon: render once from scripts/make-icon.swift, then build every size iconutil needs.
if [ ! -f Resources/AppIcon.icns ]; then
  mkdir -p Resources
  swift scripts/make-icon.swift Resources/icon-1024.png
  SET=$(mktemp -d)/AppIcon.iconset; mkdir -p "$SET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/icon-1024.png --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) Resources/icon-1024.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o Resources/AppIcon.icns
fi
# Home's icon is generated once by scripts/make-icon-home.swift and checked in.
[ -f Resources/AppIcon-home.icns ] || { echo "missing Resources/AppIcon-home.icns (see scripts/make-icon-home.swift)" >&2; exit 1; }
# VERSION is the single source of truth; the sha tells source builds apart.
VERSION=$(tr -d '[:space:]' < VERSION)
SHA=$(git rev-parse --short HEAD 2>/dev/null || echo unknown)
[ -n "$(git status --porcelain 2>/dev/null)" ] && SHA="$SHA-dirty"
# The UPDATE button fetches the repo and compares origin/<branch>:VERSION with the bundled version.
# The repo path is a local pref written by install.sh, never in the bundle (a shared copy must not carry it).
REF=$(git rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null || echo origin/main)
SIGN=-
if security find-identity -v -p codesigning | grep -q '"Claude Boss Dev"'; then SIGN="Claude Boss Dev"
else echo "note: no \"Claude Boss Dev\" certificate, signing ad-hoc (privacy grants reset on every rebuild)"; fi

# Privacy prompts: child processes (Claude Code sessions and the tools they run) are attributed to the
# app, so macOS asks in its name and shows these lines. Claude Boss itself uses none of them except
# Documents (the default workspace) and Downloads (claude-review), which `own` says.
# Screen Recording has no Info.plist key; macOS shows its own text for it.
why() { echo "  <key>$1</key><string>A Claude Code session running in Claude Boss wants to $2. Claude Boss itself never does this; allow it only if you asked that session for it.</string>"; }
own() { echo "  <key>$1</key><string>Claude Boss keeps $3 in your $2 folder, and the Claude Code sessions it runs may read or change files there. Allow it so Claude Boss works as set up.</string>"; }
USAGE="
$(why NSAppleEventsUsageDescription "control another app (for example a script that talks to Finder, Mail or a browser)")
$(why NSMicrophoneUsageDescription "use the microphone (for example voice input or a recording tool)")
$(why NSCameraUsageDescription "use the camera")
$(own NSDocumentsFolderUsageDescription Documents "its workspace (Tasks.md and logs) by default")
$(why NSDesktopFolderUsageDescription "read or change files on your Desktop")
$(own NSDownloadsFolderUsageDescription Downloads "files for you to review (claude-review)")
$(why NSRemovableVolumesUsageDescription "read or change files on a USB drive or other removable volume")
$(why NSNetworkVolumesUsageDescription "read or change files on a network volume")
$(why NSLocalNetworkUsageDescription "connect to a device or server on your local network (for example a dev server)")
$(why NSContactsUsageDescription "read your contacts")
$(why NSCalendarsFullAccessUsageDescription "read or change your calendars")
$(why NSRemindersFullAccessUsageDescription "read or change your reminders")
$(why NSPhotoLibraryUsageDescription "read your photo library")"

# Strings: Resources/Localizable.xcstrings is the source; Command Line Tools cannot compile a
# catalog, so it becomes a classic en.lproj/Localizable.strings (fails on malformed JSON).
mkdir -p build
swift scripts/xcstrings-to-strings.swift Resources/Localizable.xcstrings en build/Localizable.strings
plutil -lint -s build/Localizable.strings

# make_app <name> <bundle id> <icns> <extra plist keys>
make_app() {
APP="build/$1.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/ClaudeBoss "$APP/Contents/MacOS/ClaudeBoss"
strip -S "$APP/Contents/MacOS/ClaudeBoss"   # debug symbols carry this checkout's absolute path
cp "$3" "$APP/Contents/Resources/AppIcon.icns"
cp CHANGELOG.md "$APP/Contents/Resources/CHANGELOG.md"
cp README.md "$APP/Contents/Resources/README.md"   # the manager answers questions about the app from it
cp scripts/daily-review.py "$APP/Contents/Resources/daily-review.py"   # FINISH DAY self-review helper (python3 stdlib)
cp scripts/login-check.py "$APP/Contents/Resources/login-check.py"   # START DAY login check (python3 stdlib)
cp -R starter "$APP/Contents/Resources/starter"   # starter kit: guides + generic skills
cp -R plugin "$APP/Contents/Resources/plugin"   # the boss plugin every session loads with --plugin-dir
sed -i '' "s/\"version\": \"0.0.0\"/\"version\": \"$VERSION\"/" "$APP/Contents/Resources/plugin/boss/.claude-plugin/plugin.json"
grep -q "\"$VERSION\"" "$APP/Contents/Resources/plugin/boss/.claude-plugin/plugin.json"
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"   # JetBrains Mono, IBM Plex (OFL 1.1, licenses inside)
mkdir -p "$APP/Contents/Resources/en.lproj"
cp build/Localizable.strings "$APP/Contents/Resources/en.lproj/Localizable.strings"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$1</string>
  <key>CFBundleDisplayName</key><string>$1</string>
  <key>CFBundleIdentifier</key><string>$2</string>$4
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string></array>
  <key>CFBundleExecutable</key><string>ClaudeBoss</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>BossGitSha</key><string>$SHA</string>
  <key>BossRef</key><string>$REF</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>$USAGE
</dict></plist>
PLIST
# A stable identity keeps macOS privacy grants across rebuilds (see scripts/make-signing-cert.sh).
codesign --force --sign "$SIGN" "$APP"
echo "built $APP"
}

make_app "Claude Boss" com.peterv.claudeboss Resources/AppIcon.icns ""
# Home Edition: personal account (CLAUDE_CONFIG_DIR), own App Support, own UserDefaults and names.
make_app "Claude Boss Home" com.peterv.claudeboss.home Resources/AppIcon-home.icns '
  <key>BossEdition</key><string>home</string>
  <key>BossClaudeConfigDir</key><string>~/.claude-personal</string>'
