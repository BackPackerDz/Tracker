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
        tracker.toggleTracking()
        RunLoop.main.run(until: Date() + 4.5)
        tracker.toggleTracking()
        let captured = Summary(tracker.blocks).active
        guard captured > 0 else {
            print("No foreground activity available. Run in an active desktop session.")
            exit(1)
        }
        precondition(tracker.blocks.allSatisfy { $0.activity.domain.isEmpty })
        RunLoop.main.run(until: Date() + 3.2)
        precondition(!tracker.enabled && Summary(tracker.blocks).active == captured)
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

    static func run() {
        _ = NSApplication.shared
        let model = TrackerModel(sample: true)
        precondition(model.failure == nil && !model.enabled)
        model.navigate(to: Period.week.interval(for: Date()).start)
        let selected = model.blocks.first { $0.activity.project.isEmpty }!
        model.selectedID = selected.id
        let before = Summary(model.blocks)
        precondition(before.active > 0 && before.unassigned == 42 * 60)
        snapshot(Dashboard(model: model) {}, "day")
        model.assign(selected.id, to: model.preferences.projects[0])
        precondition(Summary(model.blocks).unassigned == 0)
        model.changePeriod(.week)
        precondition(Summary(model.blocks).active >= before.active)
        model.byProject = false
        snapshot(Dashboard(model: model) {}, "week", dark: true)
        model.clear()
        precondition(model.blocks.isEmpty)
        let idle = Capture.idle
        precondition(idle.isFinite && idle >= 0)
        print("In-memory day, reassignment, week, deletion and idle API passed")
    }

    static func snapshot<V: View>(_ view: V, _ name: String, dark: Bool = false) {
        let root = view.frame(width: 1080,height: 730).environment(\.locale,Locale(identifier:"fr_FR"))
            .environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: root)
        let rect = NSRect(x: 0,y: 0,width:1080,height:730)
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
