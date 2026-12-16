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
        VStack(spacing: 12) {
            Image(systemName: "scope").font(.system(size: 32)).foregroundStyle(Ink.accent)
            Text("Focus · \(model.countdown)").font(.title.bold()).monospacedDigit()
            Text(model.blockedHost ?? "").font(.headline).lineLimit(1).truncationMode(.middle)
            Text("Switch tabs to keep working.").foregroundStyle(Ink.secondary)
            HStack(spacing: 10) {
                Button("End focus") { model.cancelSession() }.buttonStyle(TrackerButton())
                Button("Allow 5 minutes") { model.allowSite() }.buttonStyle(TrackerButton(filled: true))
            }
        }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.paper)
    }
}
