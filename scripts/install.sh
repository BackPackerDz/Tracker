#!/bin/bash
# Build a copy for the current user. No sudo, changes to system settings or launch at login.
set -euo pipefail
cd "$(dirname "$0")/.."
destination="${TRACKER_INSTALL_DIR:-$HOME/Applications}"
mkdir -p "$destination"
target="$destination/Tracker.app"
if [[ -L "$target" || -e "$target" ]]; then
    if [[ -L "$target" || "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist" 2>/dev/null || true)" != local.tracker.desktop ]]; then
        echo "An unrelated item already exists at $target. Nothing was changed." >&2
        exit 1
    fi
    if lsof -t "$target/Contents/MacOS/Tracker" >/dev/null 2>&1; then
        echo "Quit Tracker from its menu bar before updating." >&2
        exit 1
    fi
fi
stage="$(mktemp -d "$destination/.tracker-install.XXXXXXXX")"
trap 'if [[ ! -e "$stage/previous.app" ]]; then rm -rf -- "$stage"; fi' EXIT
TRACKER_OUTPUT_DIR="$stage" ./scripts/build.sh release
if [[ -e "$target" ]]; then mv "$target" "$stage/previous.app"; fi
if ! mv "$stage/Tracker.app" "$target"; then
    if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$target"; fi
    exit 1
fi
if [[ -d "$stage/previous.app" ]]; then rm -rf -- "$stage/previous.app"; fi
printf 'Installed Tracker in %s\nQuit any earlier copy, then open Tracker from Applications.\n' "$destination"
