import SwiftUI
import TrackerCore

@main @MainActor
enum EntryPoint {
    static func main() {
        #if DEBUG
        let checkDomains = CommandLine.arguments.contains("--check-categories")
        if checkDomains || CommandLine.arguments.contains("--check-summary") {
            Task {
                do {
                    if checkDomains { try await PreviewChecks.checkCategories() }
                    else { try await PreviewChecks.checkSummary() }
                    exit(0)
                } catch { print("On-device check failed", error); exit(1) }
            }
            RunLoop.main.run()
            return
        }
        if CommandLine.arguments.contains("--check-timer") {
            PreviewChecks.checkTimer()
            return
        }
        if CommandLine.arguments.contains("--check-tracking") {
            PreviewChecks.checkTracking()
            return
        }
        if CommandLine.arguments.contains("--check-preview") {
            PreviewChecks.run()
            return
        }
        #endif
        // A downloaded update and a local build share the same activity store.
        // Keep a second copy from starting a second recorder.
        if Bundle.main.bundleURL.pathExtension == "app", let id = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first(where: { !$0.isTerminated && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            other.activate(options: [])
            return
        }
        TrackerApp.main()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var menuBar: TrackerMenuBar?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@MainActor
struct TrackerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = TrackerModel()
    @State private var example: TrackerModel?
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Tracker", id: "dashboard") {
            Dashboard(model: example ?? model, toggleExample: toggleExample)
                .id(example != nil)
                .environment(\.locale, Locale(identifier: "en_US"))
                .modifier(InstallMenuBar(delegate: delegate, model: model))
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    NotificationCenter.default.post(name: .trackerSettings, object: nil)
                }.keyboardShortcut(",").disabled(example != nil)
            }
            CommandMenu("Go") {
                let shown = example ?? model
                let unit = shown.period.rawValue
                Button("Activity") { go { $0.showInsights = false } }.keyboardShortcut("1").disabled(shown.showsWelcome)
                Button("Insights") { go { $0.showInsights = true } }.keyboardShortcut("2").disabled(shown.showsWelcome)
                Divider()
                Button("Previous \(unit)") { go { $0.step(-1) } }.keyboardShortcut("[").disabled(shown.showsWelcome)
                Button("Next \(unit)") { go { $0.step(1) } }.keyboardShortcut("]").disabled(!shown.canAdvance)
                Button("Today") { go { $0.navigate(to: Date()) } }.keyboardShortcut("t").disabled(shown.isToday || shown.sample)
            }
            CommandMenu("Tracking") {
                Button("Today’s overview") { delegate.menuBar?.toggle() }
                    .keyboardShortcut("j", modifiers: [.command, .shift])
                Button("Show widget here") { model.showWidgetHere() }
                    .keyboardShortcut("k", modifiers: [.command, .shift]).disabled(example != nil)
                Button("Hide widget") { model.hideWidget() }
                    .disabled(!model.shouldShowWidget || example != nil)
                Divider()
                Button(model.enabled ? "Pause tracking" : "Start tracking") { model.toggleTracking() }
                    .keyboardShortcut("t", modifiers: [.command,.shift]).disabled(example != nil)
                Button(example == nil ? "Explore demo" : "Exit demo", action: toggleExample)
                    .disabled(model.enabled || model.session != nil)
            }
        }
    }

    /// Act on the data on screen, and bring the window back if it was closed.
    private func go(_ action: (TrackerModel) -> Void) {
        action(example ?? model)
        openWindow(id: "dashboard")
    }

    private func toggleExample() {
        if example != nil {
            example = nil
            model.setDemoVisible(false)
        }
        else {
            guard !model.enabled else { return }
            if model.session != nil { model.cancelSession() }
            model.setDemoVisible(true)
            example = TrackerModel(sample: true)
        }
    }
}
