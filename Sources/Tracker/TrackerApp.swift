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
        TrackerApp.main()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@MainActor
struct TrackerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = TrackerModel()
    @State private var example: TrackerModel?

    var body: some Scene {
        Window("Tracker", id: "dashboard") {
            Dashboard(model: example ?? model, toggleExample: toggleExample)
                .id(example != nil)
                .environment(\.locale, Locale(identifier: "fr_FR"))
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 730)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Réglages…") {
                    NotificationCenter.default.post(name: .trackerSettings, object: nil)
                }.keyboardShortcut(",").disabled(example != nil)
            }
            CommandMenu("Suivi") {
                Button(model.enabled ? "Mettre en pause" : "Démarrer le suivi") { model.toggleTracking() }
                    .keyboardShortcut("t", modifiers: [.command,.shift]).disabled(example != nil)
                Button(example == nil ? "Explorer la démo" : "Quitter la démo", action: toggleExample)
                    .disabled(model.enabled || model.session != nil)
            }
        }
        MenuBarExtra {
            StatusMenu(model: model, demo: example != nil)
        } label: {
            Image(systemName: model.running && !model.idle ? "waveform" : "pause.circle")
            if model.session != nil { Text(model.countdown).monospacedDigit() }
        }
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

struct StatusMenu: View {
    let model: TrackerModel
    let demo: Bool
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Text("Tracker · " + model.status)
        Button("Ouvrir Tracker") {
            openWindow(id: "dashboard")
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        if !demo {
            if let suggestion = model.suggestion {
                Text(suggestion.message)
                Button("Ignorer le rappel") { model.suggestion = nil }
            }
            Button(model.enabled ? "Mettre en pause" : "Démarrer le suivi") { model.toggleTracking() }
            if model.session != nil {
                Button("Arrêter le minuteur") { model.cancelSession() }
            } else {
                Button("Focus · " + String(model.preferences.focusMinutes) + " min") { model.startSession(.focus) }
                Button("Pause · " + String(model.preferences.breakMinutes) + " min") { model.startSession(.rest) }
            }
            Divider()
        }
        Button("Quitter Tracker") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
