# Tracker for macOS

[![macOS tests](https://github.com/BackPackerDz/Tracker/actions/workflows/macos.yml/badge.svg)](https://github.com/BackPackerDz/Tracker/actions/workflows/macos.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

Tracker shows where your time went. It follows the active app, groups activity into a timeline, and lets you assign blocks of time to projects. Everything stays on your Mac. No account or server is required.

**[Download for Apple Silicon](https://github.com/BackPackerDz/Tracker/releases/download/v0.1.0/Tracker-0.1.0-macOS-arm64.zip)** · [Release notes and checksum](https://github.com/BackPackerDz/Tracker/releases/tag/v0.1.0) · [Build from source](#build-from-source)

![Day view showing 6 hours and 47 minutes of activity, a project breakdown, and a selected GitHub entry](docs/day.png)

*The screenshots use sample data and English labels. The current app interface is in French.*

## Get started

Tracker requires macOS 14 or later. The preview build is signed locally and has not been notarized by Apple. If macOS blocks the download, you can [build it locally](#build-from-source).

1. **Try the demo.** Choose the first button on the welcome screen to explore a sample week. Changes in the demo disappear when you exit.
2. **Start tracking.** Use the play button, switch to another app for a few seconds, then return to Tracker. It ignores its own window. Press ⇧⌘T in Tracker to pause or resume.
3. **Assign time.** Select a block or an activity log entry and choose a project. Drag across the timeline to assign several blocks at once. Keys 1–5 select the first five projects. Gaps between blocks never count toward a project.
4. **Automate future entries.** In Settings, create a rule for an app, domain, or window title keyword. Exclusions take precedence, followed by title, domain, and app matches. The newest rule wins within each category.
5. **Take a break.** Start a focus or break timer from the toolbar or menu bar. Breaks pause tracking. Enable notifications if you want reminders while Tracker is in the background.

Closing the window keeps Tracker in the menu bar. Quitting stops tracking. Every launch starts paused.

## Review your week

Switch between projects and apps to see how you split your time. Select a day to inspect individual entries.

![Dark mode week view with daily totals and the time spent in each app or website](docs/week.png)

## Privacy

- **Default capture** records app names, bundle identifiers, times, and projects. Tracker takes no screenshots and records no keystrokes. It pauses after five minutes of inactivity by default. The time before that threshold counts as active.
- **Chrome domains** are optional and require macOS Automation permission. Tracker reads the active URL in a normal window and keeps only the domain. In this mode it skips private windows and internal pages. When disabled, Chrome is counted as an app regardless of window type.
- **Window title rules** require Accessibility permission. Matching happens in memory. Tracker saves the keywords you configure and discards window titles. Chrome also requires domain tracking for title rules. Other browsers do not distinguish private windows, so exclude those apps if needed.
- **Local storage** uses SQLite at `~/Library/Application Support/Tracker/history.sqlite`. Tracker does not separately encrypt the database. You can clear activity from the Privacy section of Settings at any time. This keeps your projects and rules.

Times are estimates. Tracker checks for app switches and samples the foreground app every three seconds, or once a second during a timer. Brief tab changes may be missed. Hatched gaps indicate time without tracking.

## Build from source

Use a recent version of Xcode. The Swift package has no external dependencies. Local testing used Xcode 26.6 on Apple Silicon.

```sh
git clone https://github.com/BackPackerDz/Tracker.git
cd Tracker
./scripts/build.sh
open build/Tracker.app
```

The script builds for the current Mac, generates the icon, and signs the app locally. Open `Package.swift` in Xcode to work on the code. Use the bundled app for notifications and optional Chrome access.

## Run the tests

```sh
swift test
swift build
.build/debug/Tracker --check-preview
```

The preview check renders two SwiftUI views with sample data in `.build/`. GitHub Actions runs the Swift tests and builds the app on macOS for pushes to main and pull requests.

Two additional local checks are available.

- `.build/debug/Tracker --check-tracking` requires an unlocked desktop with another app in the foreground. It samples a few seconds in memory, checks that pausing stops the clock and ending a break resumes tracking immediately, then clears the test data. It prints no app names.
- `.build/debug/Tracker --check-timer` runs a one-minute focus timer followed by a one-minute break. It leaves tracking off and requests no notification permissions.

## Contributing

Tracking logic, classification rules, and SQLite storage live in `Sources/TrackerCore`. SwiftUI views and macOS integrations live in `Sources/Tracker`.

Include your macOS version and steps to reproduce a bug. Use the demo for screenshots. Keep personal databases, window titles, and browsing history out of reports.

## License

[MIT](LICENSE).
