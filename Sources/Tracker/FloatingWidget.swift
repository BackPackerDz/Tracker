import SwiftUI
import TrackerCore

struct DailyGoal {
    let seconds: TimeInterval
    let target: Int
    var fraction: Double { min(1, max(0, seconds / Double(max(1, target) * 60))) }
    var percent: String { "\(Int(100 * fraction)) %" }
}

struct GoalProgress: View {
    let report: Productivity
    let preferences: Preferences
    var body: some View {
        VStack(spacing: 7) {
            row("Activity", DailyGoal(seconds: report.active, target: preferences.activeGoal), Ink.accent)
            row("Focus", DailyGoal(seconds: report.focused, target: preferences.focusGoal), Ink.palette[0])
        }
    }
    private func row(_ title: String, _ goal: DailyGoal, _ color: Color) -> some View {
        HStack {
            Text("\(title) · \(Fmt.duration(Double(goal.target) * 60))").frame(width: 111, alignment: .leading)
            ProgressView(value: goal.fraction).tint(color)
            Text(goal.percent).frame(width: 42, alignment: .trailing).monospacedDigit()
        }.font(.callout).foregroundStyle(Ink.secondary).accessibilityElement(children: .combine)
    }
}

@MainActor
final class FloatingWidget: NSObject {
    private let model: TrackerModel
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 310, height: 70),
                                styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    private var positionRevision = -1
    private static let positionKey = "Tracker.widget.origin"
    private var placing = false

    init(model: TrackerModel, open: @escaping (NSView) -> Void) {
        self.model = model
        super.init()
        panel.title = "Tracker · Widget"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.contentView = NSHostingView(rootView: WidgetView(model: model) { [weak self] in
            if let view = self?.panel.contentView { open(view) }
        })
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSWindow.didMoveNotification, object: panel)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        observe()
    }

    private func observe() {
        withObservationTracking {
            let revision = model.widgetRevision
            if model.preferences.showWidget && !model.showingDemo {
                if revision != positionRevision || !panel.isVisible {
                    position(restore: revision == 0 && positionRevision < 0)
                    panel.orderFrontRegardless()
                }
            } else { panel.orderOut(nil) }
            positionRevision = revision
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    private func position(restore: Bool) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        var origin = NSPoint(x: visible.maxX - size.width - 18, y: visible.maxY - size.height - 16)
        if restore, let saved = UserDefaults.standard.string(forKey: Self.positionKey) {
            let point = NSPointFromString(saved)
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(NSRect(origin: point, size: size)) }) {
                origin = point
            }
        }
        placing = true
        panel.setFrameOrigin(origin)
        placing = false
        UserDefaults.standard.set(NSStringFromPoint(origin), forKey: Self.positionKey)
    }

    @objc private func moved() {
        if !placing && panel.isVisible {
            UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: Self.positionKey)
        }
    }
    @objc private func screensChanged() {
        if panel.isVisible && !NSScreen.screens.contains(where: { $0.visibleFrame.contains(panel.frame) }) {
            position(restore: false)
        }
    }
}

private struct DragGrip: NSViewRepresentable {
    final class Grip: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ nsView: Grip, context: Context) {}
}

struct WidgetView: View {
    let model: TrackerModel
    let open: () -> Void
    private let mint = Color(red: 0.48, green: 0.86, blue: 0.72)
    private let blue = Color(red: 0.58, green: 0.75, blue: 1)
    var body: some View {
        let report = model.todayReport
        HStack(spacing: 8) {
            Image(systemName: "waveform").font(.system(size: 19, weight: .medium))
                .foregroundStyle(model.running && !model.idle ? mint : .gray)
                .frame(width: 32, height: 62).overlay(DragGrip())
                .help("Drag to move the widget")
            Button(action: open) {
                HStack(spacing: 16) {
                    metric(model.running && !model.idle ? "Today" : model.status,
                           Fmt.duration(report.active), DailyGoal(seconds: report.active, target: model.preferences.activeGoal), mint)
                    if let session = model.session {
                        let minutes = session == .focus ? model.preferences.focusMinutes : model.preferences.breakMinutes
                        metric(session.rawValue, model.countdown, DailyGoal(seconds: Double(model.remaining), target: minutes), blue)
                    } else {
                        metric("Focus", Fmt.duration(report.focused), DailyGoal(seconds: report.focused, target: model.preferences.focusGoal), blue)
                    }
                }.contentShape(Rectangle())
            }.help("Show today's stats").accessibilityLabel("Today, \(Fmt.duration(report.active)) active, \(Fmt.duration(report.focused)) focused")
            Button(action: model.hideWidget) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7)).frame(width: 24, height: 30).contentShape(Rectangle())
            }.help("Hide widget · ⇧⌘K to bring it back").accessibilityLabel("Hide widget")
        }.buttonStyle(.plain).padding(.horizontal, 10).frame(width: 310, height: 70)
            .background(Color(red: 0.08, green: 0.11, blue: 0.15).opacity(0.98), in: RoundedRectangle(cornerRadius: 19))
            .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.18)))
            .environment(\.colorScheme, .dark)
    }

    private func metric(_ label: String, _ value: String, _ goal: DailyGoal, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).foregroundStyle(.white.opacity(0.74)).font(.system(size: 11, weight: .medium)).lineLimit(1)
            Text(value).foregroundStyle(.white).font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit()
            GeometryReader { proxy in
                Capsule().fill(.white.opacity(0.14)).overlay(alignment: .leading) {
                    Capsule().fill(color).frame(width: proxy.size.width * goal.fraction)
                }
            }.frame(height: 4)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
