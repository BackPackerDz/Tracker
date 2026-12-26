#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
config="${1:-release}"
case "$config" in debug|release) ;; *) echo 'Usage: scripts/build.sh [debug|release]' >&2; exit 2;; esac
swift build -c "$config"
bin="$(swift build -c "$config" --show-bin-path)"
app="${TRACKER_OUTPUT_DIR:-$PWD/build}/Tracker.app"
icons="$PWD/.build/Tracker.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
swift Support/Icon.swift "$icons"
iconutil -c icns "$icons" -o "$app/Contents/Resources/Tracker.icns"
cp Support/Info.plist "$app/Contents/Info.plist"
install -m 755 "$bin/Tracker" "$app/Contents/MacOS/Tracker"
# Release builds carry no debug symbols or build paths.
if [[ "$config" = release ]]; then strip -S "$app/Contents/MacOS/Tracker"; fi
plutil -lint "$app/Contents/Info.plist"
if [[ -n "${TRACKER_SIGNING_IDENTITY:-}" ]]; then
    codesign --force --options runtime --timestamp --entitlements Support/Tracker.entitlements \
        --sign "$TRACKER_SIGNING_IDENTITY" "$app"
else
    codesign --force --entitlements Support/Tracker.entitlements --sign - "$app"
fi
codesign --verify --deep --strict "$app"
echo "$app"
