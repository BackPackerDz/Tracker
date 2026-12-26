#!/bin/bash
# Check the exact disk image, including a Finder-style copy to an empty directory.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(plutil -extract CFBundleShortVersionString raw Support/Info.plist)"
build="$(plutil -extract CFBundleVersion raw Support/Info.plist)"
arch="$(uname -m)"
image="${1:-$PWD/build/v$version/Tracker-$version-macOS-$arch.dmg}"
cd "$(dirname "$image")"
file="$(basename "$image")"
shasum -a 256 -c SHA256SUMS.txt
grep -Fqx "$(shasum -a 256 "$file")" SHA256SUMS.txt
hdiutil verify "$file" >/dev/null
work="$(mktemp -d)"
mount="$work/Disk"
cleanup() {
    if [[ -e "$mount" ]]; then hdiutil detach "$mount" >/dev/null || return; fi
    rm -rf -- "$work"
}
trap cleanup EXIT
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$file" >/dev/null
test "$(readlink "$mount/Applications")" = /Applications
test -f "$mount/.DS_Store"
test -s "$mount/.background.tiff"
app="$work/Applications/Tracker.app"
mkdir -p "$work/Applications"
ditto "$mount/Tracker.app" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.tracker.desktop
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version"
test "$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")" = "$build"
for key in NSCameraUsageDescription NSMicrophoneUsageDescription; do
    if plutil -extract "$key" raw "$app/Contents/Info.plist" >/dev/null 2>&1; then
        echo "Unexpected privacy key: $key" >&2
        exit 1
    fi
done
entitlements="$(codesign -d --entitlements - "$app" 2>/dev/null)"
if grep -Eq 'com\.apple\.security\.device\.(camera|audio-input|microphone)' <<< "$entitlements"; then
    echo "Unexpected camera or microphone entitlement." >&2
    exit 1
fi
test "$(lipo -archs "$app/Contents/MacOS/Tracker")" = "$arch"
test -x "$app/Contents/MacOS/Tracker"
if LC_ALL=C grep -aq "$HOME/" "$app/Contents/MacOS/Tracker"; then
    echo "The app contains paths from this Mac. Build it with scripts/build.sh release." >&2
    exit 1
fi
# Read the entire diagnostic before matching. With pipefail, an early grep -q
# can close the pipe while codesign is still writing and cause a false failure.
signature="$(codesign -dv "$app" 2>&1)"
if spctl --assess --type execute --verbose=4 "$app"; then
    echo "Gatekeeper accepted the app."
elif [[ "${EXPECT_PREVIEW:-0}" = 1 ]] && grep -Fxq 'Signature=adhoc' <<< "$signature"; then
    echo "Preview: Gatekeeper rejected the locally signed app. This is not a notarized release."
else
    echo "Gatekeeper rejected the app." >&2
    exit 1
fi
echo "Verified Tracker $version build $build ($arch), the Applications link and the copied app bundle."
