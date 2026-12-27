#!/bin/bash
# Puts build/Gribouy.app in build/Gribouy.dmg. Run scripts/build-app.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
app="build/Gribouy.app"
dmg="build/Gribouy.dmg"
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
cp -R "$app" "$staging/"
ln -s /Applications "$staging/Applications"
rm -f "$dmg"
hdiutil create -quiet -volname "Gribouy" -srcfolder "$staging" -fs HFS+ -format UDZO "$dmg"
hdiutil verify -quiet "$dmg"
echo "$dmg"
