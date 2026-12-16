#!/bin/bash
# Package the host architecture. A notarized build requires both credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(plutil -extract CFBundleShortVersionString raw Support/Info.plist)"
arch="$(uname -m)"
out="$PWD/build/v$version"
base="Tracker-$version-macOS-$arch"
dmgbuild="$PWD/.build/dmg-tools/bin/dmgbuild"
if [[ ! -x "$dmgbuild" ]]; then
    echo "Run python3 -m venv .build/dmg-tools and .build/dmg-tools/bin/pip install -r Support/dmg-requirements.txt first." >&2
    exit 1
fi
if [[ -n "${TRACKER_SIGNING_IDENTITY:-}" || -n "${TRACKER_NOTARY_PROFILE:-}" ]]; then
    : "${TRACKER_SIGNING_IDENTITY:?Set a Developer ID Application identity}"
    : "${TRACKER_NOTARY_PROFILE:?Set a notarytool keychain profile}"
fi
mkdir -p "$out"
work="$(mktemp -d "$PWD/.build/package.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
export TRACKER_OUTPUT_DIR="$work"
./scripts/build.sh release
app="$work/Tracker.app"
dmg="$work/$base.dmg"
test "$(lipo -archs "$app/Contents/MacOS/Tracker")" = "$arch"
swift Support/Installer.swift "$work"
"$dmgbuild" -s Support/dmg-settings.py -D app="$app" -D background="$work/install.png" "Tracker $version" "$dmg"
if [[ -n "${TRACKER_SIGNING_IDENTITY:-}" ]]; then
    codesign --timestamp --sign "$TRACKER_SIGNING_IDENTITY" "$dmg"
    xcrun notarytool submit "$dmg" --keychain-profile "$TRACKER_NOTARY_PROFILE" --wait
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
    spctl --assess --type open --context context:primary-signature "$dmg"
else
    echo "Preview only. No Developer ID or Apple notarization. Gatekeeper may block this build."
fi
hdiutil verify "$dmg"
mv "$dmg" "$out/"
cd "$out"
shasum -a 256 "$base.dmg" > SHA256SUMS.txt
shasum -a 256 -c SHA256SUMS.txt
printf '%s\n' "$out/$base.dmg"
