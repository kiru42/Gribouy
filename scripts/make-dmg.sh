#!/bin/bash
# Puts build/DrawPen.app in build/DrawPen.dmg. Run scripts/build-app.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
app="build/DrawPen.app"
dmg="build/DrawPen.dmg"
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
cp -R "$app" "$staging/"
ln -s /Applications "$staging/Applications"
rm -f "$dmg"
hdiutil create -quiet -volname "DrawPen" -srcfolder "$staging" -fs HFS+ -format UDZO "$dmg"
hdiutil verify -quiet "$dmg"
echo "$dmg"
