# Releasing Tracker

Build on the target Mac architecture. Use Xcode 26 or later to include the optional Foundation Models features. The app has no Python dependencies. Only disk image packaging uses Python.

## Prepare

1. Bump both version fields in `Support/Info.plist`. Update the release tag, download and install commands in `README.md` and `docs/index.html`.
2. Run `swift test`, `swift test -c release` and `python3 scripts/check-site.py`.
3. Run `swift build` and `.build/debug/Tracker --check-preview`. Only use the generated sample screenshots on the public site.
4. Install the pinned packaging tools into the project environment.

```sh
python3 -m venv .build/dmg-tools
.build/dmg-tools/bin/pip install --only-binary=:all: -r Support/dmg-requirements.txt
```

## Local preview

With both signing variables unset, the app uses an ad hoc signature. Publish it only as an explicitly labeled preview. The opt-in verification mode below reports the Gatekeeper assessment independently of the signature and disk integrity checks.

```sh
./scripts/package.sh
EXPECT_PREVIEW=1 ./scripts/verify-dmg.sh
```

## Developer ID release

Install a Developer ID Application certificate and its matching private key in the signing Mac's keychain. Create a [notarytool keychain profile](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) interactively. Never commit credentials or certificates. Use the identity name and profile name on the signing Mac.

```sh
export TRACKER_SIGNING_IDENTITY="Developer ID Application: Your Name (TEAMID)"
export TRACKER_NOTARY_PROFILE="tracker-notary"
./scripts/package.sh
./scripts/verify-dmg.sh
```

The packaging command signs the app with hardened runtime and the Apple Events entitlement, signs the disk image, submits it to Apple, waits for the result, staples the ticket and validates it. A missing identity or profile in this mode stops the build. Review the notary log on failure. Use a new version and tag for a signed replacement.

## Publish and verify

- Check `build/v<VERSION>/` for the DMG and `SHA256SUMS.txt`. Upload both to a GitHub release at the tested commit. Leave the repository source archives intact.
- Download both files from the release into a clean directory. Pass the absolute path of that downloaded DMG to `./scripts/verify-dmg.sh`.
- On a clean Mac, download in a browser, drag the app to Applications and open it. Test the demo, tracking, idle time and a second launch. Verify the privacy prompts only appear after requesting those features. Test an upgrade with a disposable history.
- Only remove the preview warning after verifying the notarized download under normal Gatekeeper settings.
- GitHub Pages serves `main` from `/docs`. Check both public download buttons, the checksum, the source command and the mobile layout after deployment.
