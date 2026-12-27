#!/bin/bash
# Rebuilds every icon from design/*.svg. Needs librsvg: brew install librsvg
set -euo pipefail
cd "$(dirname "$0")/.."
resources="Sources/Gribouy/Resources"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
set="$work/AppIcon.iconset"
mkdir "$set"
for size in 16 32 128 256 512; do
  rsvg-convert -w "$size" -h "$size" design/logo.svg -o "$set/icon_${size}x${size}.png"
  rsvg-convert -w "$((size * 2))" -h "$((size * 2))" design/logo.svg -o "$set/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$set" -o "$resources/AppIcon.icns"
rsvg-convert -w 32 -h 32 design/menu-bar.svg -o "$resources/trayIconTemplate@2x.png"
# The website: the icon without the margin macOS wants.
sed 's/viewBox="0 0 1024 1024"/viewBox="100 100 824 824"/' design/logo.svg > site/public/logo.svg
rsvg-convert -f pdf site/public/logo.svg -o "$resources/Logo.pdf"
rsvg-convert -w 180 -h 180 site/public/logo.svg -o site/public/icon.png
rsvg-convert -w 1200 -h 630 design/share.svg -o site/public/share.png
