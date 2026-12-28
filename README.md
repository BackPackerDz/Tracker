# Tracker for macOS

[![macOS tests](https://github.com/BackPackerDz/Tracker/actions/workflows/macos.yml/badge.svg)](https://github.com/BackPackerDz/Tracker/actions/workflows/macos.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

Tracker turns time spent in Mac apps and websites into a timeline you can assign to projects. See when you had uninterrupted time, compare weeks and review your day from the menu bar. Your history stays on your Mac. Tracker works without an account, camera or microphone.

**[Visit the website](https://backpackerdz.github.io/Tracker/)** · [Download 0.8.2 for Apple silicon](https://github.com/BackPackerDz/Tracker/releases/download/v0.8.2/Tracker-0.8.2-macOS-arm64.dmg) · [Release notes and checksum](https://github.com/BackPackerDz/Tracker/releases/tag/v0.8.2) · [Build from source](#build-from-source)

**Preview build.** The DMG contains a locally signed app without Apple notarization. Gatekeeper may block it. You can [build the app locally](#build-from-source) or wait for a notarized release.

![Day view with 6 hours and 36 minutes of activity, a focus waveform above projects and apps, and a list of sessions](docs/day.png)

*All screenshots use sample data.*

## Install on your Mac

The disk image requires an Apple silicon Mac running macOS 14 or later. To verify your download, save [SHA256SUMS.txt](https://github.com/BackPackerDz/Tracker/releases/download/v0.8.2/SHA256SUMS.txt) beside the DMG and run `shasum -a 256 -c SHA256SUMS.txt` in that folder.

1. Quit any running copy of Tracker from its menu bar panel.
2. Open the downloaded DMG and drag **Tracker** to **Applications**. If you're upgrading, replace your existing copy in its original folder.
3. Eject the disk and launch Tracker. Your history, projects and settings stay on your Mac.

### What's new in 0.8.2

- **Safer exclusions.** Paste a web address into a domain rule to preview the hostname it will match. Tracker also interprets saved web addresses as hostnames. Replace any rule marked **Invalid domain**.
- **More reliable tracking.** Tracker retries short database locks, resumes after a clock correction and waits for input when a break timer ends. Live updates usually change just the last entry, even in Week view.
- **Browser coverage.** Local PDFs in normal Chrome and Brave windows count as browser time without saving the file path. Permission warnings stay visible in the dashboard and menu panel.
- **More accurate reports.** Deep work respects local midnight after a time zone change. GitHub filenames no longer count as Linear branches. Facebook’s developer portal counts as development.

## Get started

1. **Try the demo.** Choose **Explore demo** on the welcome screen to explore a sample week. Changes in the demo disappear when you exit.
2. **Start tracking.** Use the play button, switch to another app for a few seconds, then return to Tracker. It ignores its own window. Press ⇧⌘T in Tracker to pause or resume.
3. **Assign time.** Select a session or a clip on the timeline, then choose a project in the bar that appears. Drag across the timeline to select a whole stretch. Keys 1–5 assign the first five projects and Esc clears the selection. Gaps never count toward a project.
4. **Automate future entries.** In Settings, create a rule for an app, domain, or window title keyword. Exclusions take precedence, followed by title, domain, and app matches. The newest rule wins within each category.
5. **Take a break.** Start a focus or break timer from the sidebar or menu bar. When a break ends, tracking waits for your next input. Cancelling a break manually resumes an active tracker immediately. Enable notifications if you want reminders while Tracker is in the background.

Closing the window keeps Tracker in the menu bar. Quitting stops tracking. Launches start paused by default. When upgrading, quit the previous copy before opening the new one. Your existing history, projects and tracking rules stay on this Mac.

If another process temporarily locks the database, keep Tracker open while it retries. Up to 300 unsaved intervals can wait in memory. Quitting before they are saved can lose those intervals. If tracking pauses with an error, resolve the storage issue, click **Retry** and restart tracking. Overlapping entries count once and the original records stay intact.

## Read your day

- **Focus depth** rises while you stay focused and reaches full height after about 15 minutes. It falls when you switch to something else, faster for distractions. Green is focus, gray is other activity and orange is distractions.
- **Projects** and **Apps** show what you worked on below the waveform. Hatched clips have no project yet. Dots mark time without tracking. Hover over the timeline for details.
- **Sessions** groups short app switches into longer stretches of work. **All entries** lists every recorded change.

Click a project in the sidebar, or an app or site in the list, to show only that time. Click it again to see everything. Press ⌘1 for Activity, ⌘2 for Insights, ⌘[ and ⌘] to change the day or week, and ⌘T to return to today.

## Check today from the widget or menu bar

The floating widget appears below the menu bar when you start tracking for the first time. It shows your last hour next to your active and focused time. Drag the waveform to move it, click the time to see your statistics or use the × to hide it. Click the widget icon at the bottom of the sidebar or press **⇧⌘K** while Tracker is active to bring it back to the top right of your current screen. **Settings → Tracking** lets you change the daily goals of eight active hours and four focused hours.

<img src="docs/widget.png" width="310" alt="Floating widget with the last hour as a waveform, active time and focused time">

Click the **time or waveform in the macOS menu bar**. On smaller displays with a camera notch, look for a number such as **1h56**. You can also press **⇧⌘J** while Tracker is active. The panel shows today's activity even while the dashboard shows another date or a filtered list. Pause or resume tracking, start a focus or break timer, or choose **Insights** for today's full report.

<img src="docs/menu.png" width="348" alt="Menu bar panel with today's active time, goal, focus waveform, categories and timer controls">

Choose **Settings → Tracking → Menu bar** to show active time, focused time, focus score or just the icon. A running timer replaces the number until the session ends. The icon-only setting keeps the menu bar compact throughout.

## Understand your focus score

Open **Insights** for a day or week. Hover over a chart bar to see durations. For today or the current week, Tracker compares the same amount of elapsed time in the previous period. Completed days and weeks use the full preceding period.

![Weekly insights with active time, focus, deep work, distractions and the change since the week before](docs/comparison.png)

Tracker estimates focus from the apps and domains you use. To change a source’s category, right-click it under **Apps and sites** or select one of its entries. This updates past and future insights for that source without affecting its project. Choose the first item (**Auto** or **AI**) to undo a correction.

- Development, writing, design and research count as focused time. Social media and entertainment count as distractions. Other categories are neutral.
- Deep work is focused time in runs of at least 15 active minutes. Untracked gaps of up to 30 seconds can connect blocks, but never add time. Each run ends at midnight or when a different kind of activity starts.
- Switching from at least one minute of focus to a neutral or distracting activity within 30 seconds counts as one interruption.
- After 15 active minutes, the score out of 100 is 60% of the focused share plus 40% of the deep work share. An hour of focus with 30 minutes of deep work in a two-hour workday scores 40. This is a measure of app usage. It cannot tell whether a particular task was valuable.

![Daily insights with the focus score, activity by hour, time by category and deep work sessions](docs/insights.png)

A short numerical summary appears next to the score. On compatible Macs with macOS 26 and Apple Intelligence available, **Get insight** writes an English summary with the on-device model. It receives aggregate durations and counts only. Generated text may be inaccurate. The numerical summary works without AI.

### Optional website classification

On macOS 26 with Apple Intelligence available, turn on **Settings → Privacy → Classify unknown websites**. Website tracking is a separate opt-in for each browser. Tracker processes recorded domains in the displayed period and its comparison period, then checks new domains as they are recorded.

Manual choices take priority, followed by built-in rules. For example, Tracker classifies Google Calendar as **Planning**, Google AI Studio as **Development**, and Google sign-in as **Other**. It treats professional networks such as LinkedIn as **Career**, a neutral category. Google Play stays neutral because the store and the developer console share one hostname.

For remaining sites, Tracker gives the on-device model only the hostname. It never loads the website or sends the page title, path, query, project or activity log to the model. **AI** marks a prediction in the category menu. The model can be wrong and should return **Other** when it cannot identify the service.

Tracker stores predictions locally per hostname. When classification is on, Tracker revisits older predictions as you view or use those sites. It keeps the previous label until a new result is available. Turning off classification or clearing activity removes the cache and preserves your manual corrections. With no model available, built-in rules and corrections still work.

## Set a routine

In **Settings → Automation**, you can launch Tracker at login and separately choose manual tracking, tracking on launch or a weekly schedule. Keep the app running for schedules to work. Times are local. An overnight shift belongs to its starting weekday. A manual pause lasts until the next scheduled shift while the app stays open. Changing the schedule applies it immediately.

Optional reminders suggest a break after 45 minutes of focus or a return to work after two minutes of distraction. Adjust either threshold in settings. They appear in Tracker and can use system notifications when permitted. They never block apps.

**Focus shield** is a separate option in **Automation**. During a focus timer, Tracker can cover social media, entertainment and extra domains you specify, including their subdomains. It requires active tracking and website access for the foreground browser. Covered time is excluded. Switch tabs, end focus or allow the current hostname for five minutes. The overlay leaves audio, network access and keyboard shortcuts available. Excluded sites, unreadable pages and very small windows cannot be covered.

## Connect your work

Both options in **Settings → Connections** start off. They work locally without API tokens.

- **Google Calendar.** [Add Google to Calendar on your Mac](https://support.google.com/calendar/answer/99358?hl=en), click **Connect calendars** and select a calendar. macOS requires full calendar access for reading events. Tracker never edits events. The menu shows the current or next scheduled meeting. Insights compares scheduled time with tracked activity during those slots. Busy events with guests or a supported meeting link qualify. Free, canceled, declined and all-day events are skipped. Overlaps count once toward duration. Scheduled time never adds activity or implies attendance. Tracker saves the calendar identifier and keeps time slots in memory.
- **Linear.** Enable **Track issue IDs** and website tracking for your browser. Tracker extracts the issue ID from Linear issue pages. An optional team key also matches IDs in GitHub branch paths and, with title matching enabled, in Linear and development tools. Open **Insights** to see totals or choose **Focus on issue** to tag development time during a timer. Explicitly detected IDs take priority. Projects stay independent. Turning the option off stops new matches and preserves previous entries. Tracker never posts to Linear.

## Review your week

The week view lines up your days on one time scale. Each row shows the focus waveform above your projects, with the total on the right. Click a day to open it.

![Dark mode week view with a focus waveform, projects and a total for each day](docs/week.png)

## Privacy

- **Default capture** records app names, bundle identifiers, times and projects. Tracker never accesses your camera or microphone. It takes no screenshots and records no keystrokes. It pauses after five minutes of inactivity by default. The time before that threshold counts as active.
- **Website tracking** is off by default and enabled per browser under **Privacy**. Chrome, Brave, Safari and Arc use macOS Automation. Firefox support is experimental and requires Accessibility. Tracker keeps the hostname and, if enabled, the Linear issue ID. Missing permissions or unavailable page metadata can leave gaps. In normal Chrome and Brave windows, local files and recognized internal pages count as browser time unless a window title exclusion could apply.
- **Domain rules** apply to the hostname and its subdomains in browsers with website tracking enabled. For example, pasting `https://example.org/account` matches both `example.org` and `docs.example.org`. A new rule saves only the hostname. To exclude a browser regardless of its website settings, use an application rule.
- **Private browsing** requires care. With domains enabled, Chrome and Brave skip non-normal windows. Safari, Firefox and Arc may include private sites. Leave domains off to record only the browser app or exclude that browser entirely.
- **Window title rules** require Accessibility. Matching happens in memory. Tracker saves your keywords and discards window titles. The five supported browsers also require domain tracking for title rules.
- **Local storage** uses SQLite at `~/Library/Application Support/Tracker/history.sqlite`. Tracker does not separately encrypt the database. Clearing activity keeps settings, including projects, rules, schedules and category corrections that can identify apps or domains.

Times are estimates. Tracker checks for app switches and samples the foreground app every three seconds, or once a second during a timer. Brief tab changes may be missed. Dotted gaps indicate time without tracking.

## Build from source

Use Xcode with Swift 5.10 or later. Build with Xcode 26 or later for on-device AI support. The Swift package has no external dependencies. Quit Tracker before installing. These commands install the tagged version into your own Applications folder without administrator access.

```sh
git clone --depth 1 --branch v0.8.2 https://github.com/BackPackerDz/Tracker.git Tracker-0.8.2 &&
cd Tracker-0.8.2 && ./scripts/install.sh
```

Open `~/Applications/Tracker.app`. To build without installing, run `./scripts/build.sh` and open `build/Tracker.app`. Both paths build for the current Mac and sign locally. Open `Package.swift` in Xcode to work on the code. Use the bundled app for notifications, login items and optional browser access. See the [release guide](Support/RELEASING.md) for disk images and notarization.

## Run the tests

```sh
swift test
swift build
.build/debug/Tracker --check-preview
```

The preview check renders every screen with sample data in `.build/`. GitHub Actions runs the Swift tests and builds the app on macOS for pushes to main and pull requests.

Additional local checks are available.

- `.build/debug/Tracker --check-tracking` requires an unlocked desktop with another app in the foreground. It samples a few seconds in memory, checks that pausing stops the clock and ending a break resumes tracking immediately, then clears the test data. It prints no app names.
- `.build/debug/Tracker --check-timer` runs a one-minute focus timer followed by a one-minute break. It leaves tracking off and requests no notification permissions.
- `.build/debug/Tracker --check-summary` checks the numerical summary and uses the on-device model when available, with sample data only.
- `.build/debug/Tracker --check-categories` exercises classification and cache deletion in memory using sample domains. It skips inference if the on-device model is unavailable.

## Contributing

Tracking logic, classification rules, and SQLite storage live in `Sources/TrackerCore`. SwiftUI views and macOS integrations live in `Sources/Tracker`.

Include your macOS version and steps to reproduce a bug. Use the demo for screenshots. Keep personal databases, window titles, and browsing history out of reports.

## License

[MIT](LICENSE).
