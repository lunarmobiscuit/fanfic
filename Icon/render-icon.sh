#!/bin/bash
# Renders FanFic-icon.svg (the master copy of the app icon) into the app's 1024x1024 icon PNG.
# Run from this folder after editing the SVG:  ./render-icon.sh
set -e
cd "$(dirname "$0")"
tmp=$(mktemp -d)
qlmanage -t -s 1024 -o "$tmp" FanFic-icon.svg >/dev/null
# App icons must be opaque, so draw the rendering onto white.
swift flatten.swift "$tmp/FanFic-icon.svg.png" ../FicReader/Assets.xcassets/AppIcon.appiconset/AppIcon.png
rm -rf "$tmp"
echo "Updated FicReader/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
