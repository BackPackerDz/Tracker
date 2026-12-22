import SwiftUI
import TrackerCore

/// Only cover the foreground browser while the opted-in focus timer is running.
/// Keep the tab strip available. Never change a tab, audio, DNS or network access.
@MainActor
final class FocusShield {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)

    init(model: TrackerModel) {
        panel.title = "Tracker · Focus"
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let content = NSHostingView(rootView: ShieldView(model: model))
        content.sizingOptions = []
        panel.contentView = content
    }

    func hide() {
        if panel.isVisible { panel.orderOut(nil) }
    }

    func cover(_ activity: Activity) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier == activity.bundle, Browser(rawValue: activity.bundle) != nil,
              let top = NSScreen.screens.first?.frame.maxY,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]],
              let window = windows.first(where: {
                  ($0[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier &&
                  $0[kCGWindowLayer as String] as? Int == 0
              }), let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds),
              rect.width >= 350, rect.height >= 330 else { return false }
        let frame = NSRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height - 118)
        return present(in: frame)
    }

    func present(in frame: NSRect) -> Bool {
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
        return panel.isVisible
    }
}

struct ShieldView: View {
    let model: TrackerModel

    var body: some View {
        // The smallest browser window it covers leaves about 200 points.
        ViewThatFits(in: .vertical) {
            content(size: 64, roomy: true)
            content(size: 38, roomy: false)
        }
        .foregroundStyle(Ink.primary).padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.paper)
    }

    /// Going back to work needs no button here, so neither way out stands out.
    private func content(size: CGFloat, roomy: Bool) -> some View {
        VStack(spacing: 0) {
            if roomy { BrandMark(height: 40).padding(.bottom, 26) }
            Text(model.countdown).font(.system(size: size, weight: .semibold)).tracking(size * -0.025).monospacedDigit()
                .accessibilityLabel("Focus, \(model.countdown) left")
            Text((model.blockedHost ?? "This site") + " is covered until the timer ends.")
                .font(.system(size: 15, weight: .medium)).lineLimit(1).truncationMode(.middle).padding(.top, roomy ? 10 : 4)
            Text("Switch tabs to keep working.").font(.system(size: 13)).foregroundStyle(Ink.secondary).padding(.top, 4)
            HStack(spacing: 10) {
                Button("Allow 5 minutes") { model.allowSite() }
                Button("End focus") { model.cancelSession() }
            }.buttonStyle(TrackerButton()).padding(.top, roomy ? 26 : 14)
        }
    }
}
