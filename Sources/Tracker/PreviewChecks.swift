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
        Ink.still = true
        let crowded = try! History(path: ":memory:")
        for block in SampleData.denseDay(starting: Calendar.current.startOfDay(for: Date())) { try! crowded.append(block) }
        let busy = TrackerModel(store: crowded, activitySource: { _ in nil })
        print("Crowded day has \(busy.blocks.count) entries")
        dashboard(busy, "crowded", dark: true)
        let welcome = TrackerModel(store: try! History(path: ":memory:"), activitySource: { _ in nil })
        precondition(welcome.showsWelcome && !welcome.shouldShowWidget)
        dashboard(welcome, "welcome", width: 910, height: 640)
        dashboard(welcome, "welcome-dark", dark: true)
        let model = TrackerModel(sample: true)
        precondition(model.failure == nil && !model.enabled)
        model.navigate(to: SampleData.week.start)
        let unassigned = model.blocks.filter { $0.activity.project.isEmpty }.map(\.id)
        let before = Summary(model.blocks)
        precondition(before.active > 0 && before.unassigned == 50 * 60)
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
        menuModel.suggestion = .rest
        let reminder = NSHostingView(rootView: panel).fittingSize
        snapshot(panel, "menu-reminder", dark: true, width: reminder.width, height: reminder.height)
        menuModel.suggestion = nil
        menuModel.startSession(.focus)
        snapshot(WidgetView(model: menuModel) {}, "widget-timer", dark: true, width: 310, height: 70)
        snapshot(ShieldView(model: menuModel), "shield", dark: true, width: 900, height: 560)
        snapshot(ShieldView(model: menuModel), "shield-small", width: 350, height: 212)
        menuModel.update { $0.projects = SampleData.projects }
        dashboard(menuModel, "today", dark: true)
        menuModel.cancelSession()
        menuModel.toggleTracking()
        dashboard(model, "day")
        dashboard(model, "day-dark", dark: true)
        model.show(only: SampleData.projects[0], byProject: true)
        dashboard(model, "filter", dark: true)
        model.filter = nil
        model.select(unassigned)
        precondition(model.selection == unassigned)
        dashboard(model, "selection")
        dashboard(model, "selection-compact", dark: true, width: 910, height: 640)
        model.showInsights = true
        dashboard(model, "insights")
        dashboard(model, "insights-dark", dark: true)
        dashboard(model, "insights-compact", width: 910, height: 640)
        model.showInsights = false
        model.assign(unassigned, to: model.preferences.projects[0])
        precondition(Summary(model.blocks).unassigned == 0 && model.selection.isEmpty)
        dashboard(model, "compact", width: 910, height: 640)
        model.changePeriod(.week)
        precondition(Summary(model.blocks).active >= before.active)
        dashboard(model, "week")
        dashboard(model, "week-dark", dark: true)
        model.showInsights = true
        dashboard(model, "comparison", dark: true)
        model.update {
            $0.schedule = WorkSchedule()
            $0.reminders = true
        }
        let pages = [(0, "tracking", true), (3, "automation", false), (4, "connections", true), (1, "rules", false), (2, "privacy", false)]
        for (page, name, dark) in pages {
            snapshot(PreferencesView(model: model, page: page), name, dark: dark, width: PreferencesView.size.width, height: PreferencesView.size.height)
        }
        precondition(!model.enabled)
        model.clear()
        precondition(model.blocks.isEmpty)
        let idle = Capture.idle
        precondition(idle.isFinite && idle >= 0)
        print("In-memory day, reassignment, week, deletion and idle API passed")
    }

    static func dashboard(_ model: TrackerModel, _ name: String, dark: Bool = false,
                          width: CGFloat = 1180, height: CGFloat = 760) {
        snapshot(Dashboard(model: model) {}, name, dark: dark, width: width, height: height, titled: true)
    }

    static func snapshot<V: View>(_ view: V, _ name: String, dark: Bool = false,
                                  width: CGFloat = 1180, height: CGFloat = 760, titled: Bool = false) {
        let root = view.frame(width: width,height: height).environment(\.locale,Locale(identifier:"en_US"))
            .environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: root)
        let rect = NSRect(x: 0,y: 0,width:width,height:height)
        // The same window as the hidden title bar style, never ordered on screen.
        let window = NSWindow(contentRect: rect, styleMask: titled ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.borderless],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.frame = rect
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date()+0.2)
        let canvas = titled ? host.superview ?? host : host
        let rep = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds)!
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        if titled {
            // Cut the corners like the window server does, so the image fits any background.
            let corners = NSBezierPath(rect: canvas.bounds)
            corners.append(NSBezierPath(roundedRect: canvas.bounds, xRadius: 10, yRadius: 10))
            corners.windingRule = .evenOdd
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSGraphicsContext.current?.compositingOperation = .clear
            corners.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        let file = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/preview-\(name).png")
        try! rep.representation(using:.png,properties:[:])!.write(to: file)
    }
}
#endif
