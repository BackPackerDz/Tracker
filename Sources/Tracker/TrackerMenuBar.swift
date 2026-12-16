import SwiftUI
import TrackerCore
import OSLog

enum MenuMetric: String, Codable, CaseIterable {
    case active, focus, score, icon

    var label: String {
        switch self {
        case .active: "Active time"
        case .focus: "Focused time"
        case .score: "Focus score"
        case .icon: "Icon only"
        }
    }

    func title(for report: Productivity, countdown: String? = nil) -> String {
        if self == .icon { return "" }
        if let countdown { return countdown }
        if self == .score { return report.score.map { "\($0)/100" } ?? "—" }
        let seconds = Int(self == .active ? report.active : report.focused)
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)min" }
        return String(format: "%dh%02d", seconds / 3600, seconds / 60 % 60)
    }
}

// Retain the status item at app level so it survives closing and reopening the dashboard.
struct InstallMenuBar: ViewModifier {
    let delegate: AppDelegate
    let model: TrackerModel
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear {
            if delegate.menuBar == nil {
                delegate.menuBar = TrackerMenuBar(model: model) { [openWindow] in
                    openWindow(id: "dashboard")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
    }
}

@MainActor
final class TrackerMenuBar: NSObject, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let model: TrackerModel
    private var displayedSymbol: String?
    private var widget: FloatingWidget?
    private let log = Logger(subsystem: "local.tracker.desktop", category: "MenuBar")

    init(model: TrackerModel, openDashboard: @escaping () -> Void) {
        self.model = model
        super.init()
        // Suggest a spot in the right half of a crowded menu bar. AppKit owns the
        // layout and a position chosen by the user always takes precedence.
        UserDefaults.standard.register(defaults: ["NSStatusItem Preferred Position Tracker": 300])
        item.autosaveName = "Tracker"
        let button = item.button
        button?.target = self
        button?.action = #selector(toggleFromButton)
        button?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        button?.setAccessibilityLabel("Tracker")
        popover.behavior = .transient
        popover.delegate = self
        let panel = TodayPanel(model: model) { [weak self] in
            self?.popover.performClose(nil)
            openDashboard()
        }
        popover.contentViewController = NSHostingController(rootView: panel.environment(\.locale, Locale(identifier: "en_US")))
        widget = FloatingWidget(model: model) { [weak self] view in
            guard let self else { return }
            if popover.isShown { popover.performClose(nil) }
            else { popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY) }
        }
        update()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.checkPlacement() }
    }

    private func checkPlacement() {
        guard let window = item.button?.window, let screen = window.screen ?? NSScreen.main else { return }
        let area = screen.auxiliaryTopRightArea ?? screen.frame
        let fits = area.minX <= window.frame.minX && area.maxX >= window.frame.maxX && area.contains(NSPoint(x: window.frame.midX, y: window.frame.midY))
        let onscreen = window.occlusionState.contains(.visible)
        log.notice("Menu bar layout. Inside usable area = \(fits), visible = \(window.isVisible), unoccluded = \(onscreen), width = \(Int(window.frame.width)), distance to right = \(Int(screen.frame.maxX - window.frame.minX))")
    }

    @objc private func toggleFromButton() {
        toggle(fromMenuBar: true)
    }

    func toggle(fromMenuBar: Bool = false) {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        if !fromMenuBar { NSApp.activate(ignoringOtherApps: true) }
        // macOS can move a status item offscreen when the menu bar is full.
        if let button = item.button, let window = button.window,
           fromMenuBar || (window.isVisible && NSScreen.screens.contains { $0.frame.intersects(window.frame) }) {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        if !popover.isShown, let dashboard = NSApp.mainWindow?.contentView {
            let anchor = NSRect(x: dashboard.bounds.maxX - 70, y: dashboard.bounds.maxY - 45, width: 1, height: 1)
            popover.show(relativeTo: anchor, of: dashboard, preferredEdge: .minY)
        }
    }

    func popoverDidShow(_ notification: Notification) {
        guard let window = popover.contentViewController?.view.window else { return }
        window.makeKey()
        let anchored = popover.positioningRect == item.button?.bounds
        log.notice("Today panel opened. Status item anchor = \(anchored), visible = \(window.isVisible), width = \(Int(window.frame.width)), height = \(Int(window.frame.height))")
    }

    private func update() {
        guard let button = item.button else { return }
        withObservationTracking {
            let metric = model.preferences.menuMetric ?? .active
            let demo = model.showingDemo
            let countdown = model.session == nil ? nil : model.countdown
            let title = demo ? "" : metric.title(for: model.todayReport, countdown: countdown)
            let status = demo ? "Demo" : model.status
            let symbol: String
            if model.session == .rest { symbol = "cup.and.saucer.fill" }
            else if !model.running || model.idle { symbol = "pause.circle" }
            else if model.session == .focus || metric == .focus { symbol = "scope" }
            else { symbol = "waveform" }
            if displayedSymbol != symbol {
                displayedSymbol = symbol
                button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Tracker")
            }
            if button.title != title { button.title = title }
            // Keep the elapsed time readable even on displays with a camera housing.
            let compact = NSScreen.screens.contains { $0.auxiliaryTopRightArea != nil && $0.frame.width < 1700 }
            button.imagePosition = title.isEmpty ? .imageOnly : compact ? .noImage : .imageLeading
            button.appearsDisabled = compact && !title.isEmpty && (!model.running || model.idle) && model.session == nil
            let detail = model.session?.rawValue ?? metric.label
            let hint = "Tracker · \(status)" + (title.isEmpty ? "" : " · \(detail) \(title)")
            button.toolTip = hint
            button.setAccessibilityValue(hint)
        } onChange: { [weak self] in
            Task { @MainActor in self?.update() }
        }
    }
}
