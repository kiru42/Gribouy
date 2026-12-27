#!/bin/bash
# Builds build/Gribouy.app. Usage: scripts/build-app.sh [debug|release]
# Set SIGN_IDENTITY to sign with a Developer ID; without it the app is signed for this Mac only.
# Set VERSION to override the version of Info.plist.
# Set UNIVERSAL=1 to build for Apple silicon and Intel.
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-release}"
flags=(-c "$configuration" --product Gribouy)
[[ "${UNIVERSAL:-0}" == 1 ]] && flags+=(--arch arm64 --arch x86_64)

swift build "${flags[@]}"
binary="$(swift build "${flags[@]}" --show-bin-path)/Gribouy"

app="build/Gribouy.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Gribouy"
resources="Sources/Gribouy/Resources"
cp "$resources/Info.plist" "$app/Contents/Info.plist"
if [[ -n "${VERSION:-}" ]]; then
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "${BUILD_NUMBER:-1}" "$app/Contents/Info.plist"
fi
cp -R "$resources/AppIcon.icns" "$resources/Logo.pdf" "$resources/Excalifont-Regular.woff2" "$resources/trayIconTemplate@2x.png" \
  "$resources/en.lproj" "$resources/fr.lproj" "$resources/es.lproj" "$app/Contents/Resources/"
cp LICENSE THIRD_PARTY_LICENSES.md "$app/Contents/Resources/"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$app"
else
  codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"
echo "$app"
