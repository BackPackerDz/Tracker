import SwiftUI
import TrackerCore

struct DailyGoal {
    let seconds: TimeInterval
    let target: Int
    var fraction: Double { min(1, max(0, seconds / Double(max(1, target) * 60))) }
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
        panel.appearance = NSAppearance(named: .darkAqua)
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
            if model.shouldShowWidget {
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

    var body: some View {
        let categories = CategoryIndex(model.categories)
        let report = Productivity(model.todayBlocks, categories: categories)
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        HStack(spacing: 13) {
            LastHour(model: model, categories: categories).frame(width: 50, height: 62).overlay(DragGrip())
                .help("Your last hour. Drag to move the widget.")
            Button(action: open) {
                HStack(spacing: 14) {
                    metric(model.running && !model.idle ? "Today" : model.status,
                           DailyGoal(seconds: report.active, target: model.preferences.activeGoal)) {
                        DurationText(seconds: report.active, size: 18)
                    } bar: { KindBar(report) }
                    if let session = model.session {
                        let minutes = session == .focus ? model.preferences.focusMinutes : model.preferences.breakMinutes
                        metric(session.rawValue + " timer", DailyGoal(seconds: Double(model.remaining), target: minutes)) {
                            Text(model.countdown).font(.system(size: 18, weight: .semibold)).monospacedDigit()
                        } bar: { Capsule().fill(Ink.accent) }
                    } else {
                        metric("Focus", DailyGoal(seconds: report.focused, target: model.preferences.focusGoal)) {
                            DurationText(seconds: report.focused, size: 18)
                        } bar: { Capsule().fill(Ink.focus) }
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("Show today's stats")
                .accessibilityLabel("Today, \(Fmt.duration(report.active)) active, \(Fmt.duration(report.focused)) focused")
            Button(action: model.hideWidget) { Label("Hide widget", systemImage: "xmark") }
                .buttonStyle(IconButton(size: 24)).help("Hide widget · ⇧⌘K to bring it back")
        }
        .foregroundStyle(Ink.primary).padding(.leading, 13).padding(.trailing, 9).frame(width: 310, height: 70)
        .background(Ink.paper.opacity(0.98), in: shape).overlay(shape.strokeBorder(.white.opacity(0.16)))
        .environment(\.colorScheme, .dark)
    }

    private func metric<Value: View, Bar: View>(_ label: String, _ goal: DailyGoal, @ViewBuilder value: () -> Value,
                                                @ViewBuilder bar: () -> Bar) -> some View {
        let bar = bar()
        return VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.secondary).lineLimit(1)
            value().frame(height: 21)
            Capsule().fill(Ink.track).frame(height: 4).overlay(alignment: .leading) {
                GeometryReader { proxy in bar.frame(width: proxy.size.width * goal.fraction) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The last hour, five minutes per bar. It is also the handle that moves the widget.
private struct LastHour: View {
    let model: TrackerModel
    let categories: CategoryIndex

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let range = DateInterval(start: context.date - 3600, duration: 3600)
            let pulses = Pulse.slices(model.todayBlocks, in: range, count: 12, categories: categories)
            if pulses.contains(where: { $0.active > 0 }) {
                PulseBars(pulses: pulses, slice: 300, thickness: 2.6).frame(height: 36)
            } else { BrandMark(height: 24, color: model.running && !model.idle ? Ink.accent : Ink.empty) }
        }
    }
}
