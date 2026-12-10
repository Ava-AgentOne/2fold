#!/bin/bash
# Draw the app icon and pack it into Resources/AppIcon.icns.
#   Design/build-icon.sh
set -euo pipefail
cd "$(dirname "$0")/.."
swift Design/draw_icon.swift Design/icon-1024.png
SET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$SET"
for n in 16 32 128 256 512; do
  sips -s format png -z $n $n Design/icon-1024.png --out "$SET/icon_${n}x${n}.png" >/dev/null
  sips -s format png -z $((n * 2)) $((n * 2)) Design/icon-1024.png --out "$SET/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
rm -rf "$(dirname "$SET")"
echo "wrote Resources/AppIcon.icns"
