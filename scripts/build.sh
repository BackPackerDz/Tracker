#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
config="${1:-release}"
case "$config" in debug|release) ;; *) echo 'Usage: scripts/build.sh [debug|release]' >&2; exit 2;; esac
swift build -c "$config"
bin="$(swift build -c "$config" --show-bin-path)"
app="$PWD/build/Tracker.app"
icons="$PWD/.build/Tracker.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
swift Support/Icon.swift "$icons"
iconutil -c icns "$icons" -o "$app/Contents/Resources/Tracker.icns"
cp Support/Info.plist "$app/Contents/Info.plist"
install -m 755 "$bin/Tracker" "$app/Contents/MacOS/Tracker"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app"
