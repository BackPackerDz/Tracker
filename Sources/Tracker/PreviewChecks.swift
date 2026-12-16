#if DEBUG
import SwiftUI
import TrackerCore

/// Local integration checks, isolated from the user's history.
@MainActor
enum PreviewChecks {
    /// Explicit, short integration check. Read no titles or domains, write no rows to disk.
    static func checkTracking() {
        precondition(Bundle.main.bundleURL.pathExtension != "app")
        _ = NSApplication.shared
        let tracker = TrackerModel(store: try! History(path: ":memory:"))
        precondition(tracker.blocks.isEmpty && !tracker.enabled)
        tracker.step(-1)
        tracker.toggleTracking()
        RunLoop.main.run(until: Date() + 4.5)
        precondition(tracker.blocks.isEmpty && tracker.todayReport.active > 0,
                     "The menu must keep updating while viewing yesterday.")
        tracker.toggleTracking()
        tracker.navigate(to: Date())
        let captured = Summary(tracker.blocks).active
        guard captured > 0 else {
            print("No foreground activity available. Run in an active desktop session.")
            exit(1)
        }
        precondition(tracker.blocks.allSatisfy { $0.activity.domain.isEmpty })
        RunLoop.main.run(until: Date() + 3.2)
        precondition(!tracker.enabled && Summary(tracker.blocks).active == captured && tracker.todayReport.active == captured)
        tracker.toggleTracking()
        tracker.startSession(.rest)
        let beforeBreak = Summary(tracker.blocks).active
        RunLoop.main.run(until: Date() + 1.2)
        precondition(tracker.current == nil && Summary(tracker.blocks).active == beforeBreak)
        tracker.cancelSession()
        precondition(tracker.current != nil, "Activity must resume before the next heartbeat.")
        RunLoop.main.run(until: Date() + 1)
        tracker.toggleTracking()
        precondition(Summary(tracker.blocks).active > beforeBreak)
        tracker.clear()
        precondition(tracker.blocks.isEmpty)
        print("Captured \(Int(captured)) s in memory. Pause, break cancellation and deletion passed.")
    }

    /// Exercise real run-loop timers from the bare debug binary without requesting notifications.
    static func checkTimer() {
        precondition(Bundle.main.bundleURL.pathExtension != "app")
        _ = NSApplication.shared
        let model = TrackerModel(store: try! History(path: ":memory:"))
        model.update { $0.focusMinutes = 1; $0.breakMinutes = 1 }
        for kind in [Session.focus, .rest] {
            model.startSession(kind)
            precondition(model.remaining == 60 && model.session == kind && model.finished == nil)
            RunLoop.main.run(until: Date() + 2.5)
            precondition((56...59).contains(model.remaining) && !model.running)
            RunLoop.main.run(until: Date() + 60)
            precondition(model.remaining == 0 && model.session == nil && model.finished == kind)
            print("\(kind.rawValue) completed, tracking stayed off.")
        }
        precondition(model.blocks.isEmpty && !model.enabled)
    }

    static func checkCategories() async throws {
        _ = NSApplication.shared
        guard LocalIntelligence.available else {
            print("On-device model unavailable. Skipped domain classification.")
            return
        }
        let db = try History(path: ":memory:")
        let today = Calendar.current.startOfDay(for: Date())
        let hosts = ["swift.org", "vimeo.com", "careers.apple.com", "github.com", "localhost", "test-unassigned-fq37.org"]
        for (index, host) in hosts.enumerated() {
            let instant = today + Double(index * 20)
            try db.append(Block(start: instant, end: instant + 10, activity: Activity(app: "Browser", domain: host)))
        }
        let model = TrackerModel(store: db)
        model.update { $0.classifyDomains = true }
        await model.classificationTask?.value
        let saved = try db.inferredDomains()
        precondition(saved.count == 4 && saved["github.com"] == nil && saved["localhost"] == nil,
                     "Expected four responses and no calls for known or local domains.")
        for (host, category) in saved.sorted(by: { $0.key < $1.key }) { print(host, category.rawValue) }
        model.clear()
        let empty = try db.inferredDomains().isEmpty
        precondition(empty && model.categories.isEmpty)
    }

    static func checkSummary() async throws {
        _ = NSApplication.shared
        let demo = TrackerModel(sample: true)
        let summary = LocalSummary(report: Productivity(demo.blocks), period: .day)
        print(summary.fallback)
        if let text = try await summary.generate() {
            precondition(!text.isEmpty)
            print(text)
        } else {
            print("On-device model unavailable. Used the local numbers only.")
        }
    }

    static func run() {
        _ = NSApplication.shared
        // Validate installed scripting dictionaries without executing a browser command.
        for browser in Browser.allCases {
            guard let source = browser.script,
                  NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.rawValue) != nil else { continue }
            var error: NSDictionary?
            let valid = NSAppleScript(source: source)?.compileAndReturnError(&error)
            precondition(valid == true, "Could not compile \(browser.name) script: \(String(describing: error))")
            print("Compiled \(browser.name) integration without reading an active tab.")
        }
        let welcome = TrackerModel(store: try! History(path: ":memory:"), activitySource: { _ in nil })
        precondition(welcome.showsWelcome && !welcome.shouldShowWidget)
        snapshot(Dashboard(model: welcome) {}, "welcome", width: 910, height: 640)
        let model = TrackerModel(sample: true)
        precondition(model.failure == nil && !model.enabled)
        model.navigate(to: Period.week.interval(for: Date()).start)
        let selected = model.blocks.first { $0.activity.project.isEmpty }!
        model.selectedID = selected.id
        let before = Summary(model.blocks)
        precondition(before.active > 0 && before.unassigned == 42 * 60)
        let store = try! History(path: ":memory:")
        let offset = Calendar.current.startOfDay(for: Date()).timeIntervalSince(model.range.start)
        for block in model.blocks {
            try! store.append(Block(start: block.start + offset, end: block.end + offset, activity: block.activity))
        }
        let menuModel = TrackerModel(store: store, activitySource: { _ in nil })
        menuModel.toggleTracking()
        let panel = TodayPanel(model: menuModel) {}
        let size = NSHostingView(rootView: panel).fittingSize
        precondition(size.width == 348 && size.height < 600)
        snapshot(panel, "menu", width: size.width, height: size.height)
        snapshot(panel, "menu-dark", dark: true, width: size.width, height: size.height)
        snapshot(WidgetView(model: menuModel) {}, "widget", dark: true, width: 310, height: 70)
        menuModel.toggleTracking()
        snapshot(Dashboard(model: model) {}, "day")
        model.showInsights = true
        snapshot(Dashboard(model: model) {}, "insights")
        snapshot(Dashboard(model: model) {}, "compact", width: 910, height: 640)
        model.showInsights = false
        model.assign(selected.id, to: model.preferences.projects[0])
        precondition(Summary(model.blocks).unassigned == 0)
        model.changePeriod(.week)
        precondition(Summary(model.blocks).active >= before.active)
        model.byProject = false
        snapshot(Dashboard(model: model) {}, "week", dark: true)
        model.showInsights = true
        snapshot(Dashboard(model: model) {}, "comparison", dark: true)
        model.update {
            $0.schedule = WorkSchedule()
            $0.reminders = true
        }
        snapshot(PreferencesView(model: model, page: 3), "automation", width: 610, height: 560)
        snapshot(PreferencesView(model: model, page: 4), "connections", width: 610, height: 560)
        snapshot(PreferencesView(model: model, page: 2), "privacy", width: 610, height: 560)
        precondition(!model.enabled)
        model.clear()
        precondition(model.blocks.isEmpty)
        let idle = Capture.idle
        precondition(idle.isFinite && idle >= 0)
        print("In-memory day, reassignment, week, deletion and idle API passed")
    }

    static func snapshot<V: View>(_ view: V, _ name: String, dark: Bool = false,
                                  width: CGFloat = 1080, height: CGFloat = 730) {
        let root = view.frame(width: width,height: height).environment(\.locale,Locale(identifier:"en_US"))
            .environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: root)
        let rect = NSRect(x: 0,y: 0,width:width,height:height)
        let window = NSWindow(contentRect: rect,styleMask: [.borderless],backing:.buffered,defer:false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.frame = rect
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date()+0.2)
        let rep = host.bitmapImageRepForCachingDisplay(in: rect)!
        host.cacheDisplay(in: rect, to: rep)
        let file = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/preview-\(name).png")
        try! rep.representation(using:.png,properties:[:])!.write(to: file)
    }
}
#endif
