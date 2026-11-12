#!/bin/sh
# Usage: scripts/set-icon.sh <0-6|8|0-orig|crown>  - make assets/icon/concept<n>.icns the app icon.
# 0 = the original design redrawn for a light Dock (default), 0-orig = the first render, crown = assets/icon/alt-crown. Then run scripts/install.sh.
set -eu
cd "$(dirname "$0")/.."
case "${1:-}" in
  0|1|2|3|4|5|6|8|0-orig) D=assets/icon; N=$1 ;;
  crown) D=assets/icon/alt-crown; N=7 ;;
  *) echo "usage: $0 <0-6|8|0-orig|crown>" >&2; exit 1 ;;
esac
cp "$D/concept$N.icns" Resources/AppIcon.icns
cp "$D/master$N.png" Resources/icon-1024.png
echo "icon set to $1; run scripts/install.sh to bundle it"
