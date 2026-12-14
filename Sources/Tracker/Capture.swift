import AppKit
import ApplicationServices
import TrackerCore

struct Preferences: Codable {
    var idleMinutes = 5
    var chromeDomains = false
    var titleRules = false
    var projects: [String] = []
    var rules: [Rule] = []
    var focusMinutes = 25
    var breakMinutes = 5
}

/// On-device metadata only. Never serialize a title or a URL.
@MainActor
final class Capture {
    static let chromeID = "com.google.Chrome"
    private let chrome = NSAppleScript(source: """
        with timeout of 1 second
            tell application id "com.google.Chrome"
                if it is not running then return ""
                if (count of windows) is 0 then return ""
                set currentWindow to front window
                if mode of currentWindow is not "normal" then return ""
                return URL of active tab of currentWindow
            end tell
        end timeout
        """)
    private(set) var warning: String?

    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static var idle: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
    }

    func read(_ preferences: Preferences) -> Activity? {
        warning = nil
        guard let app = NSWorkspace.shared.frontmostApplication, let name = app.localizedName,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let bundle = app.bundleIdentifier ?? name
        guard !["com.apple.loginwindow", "com.apple.ScreenSaver.Engine", "com.apple.Passwords",
                "com.agilebits.onepassword7", "com.1password.1password"].contains(bundle) else { return nil }
        var activity = Activity(app: name, bundle: bundle)
        let rules = preferences.rules
        guard Classification.classify(activity, rules: rules) != nil else { return nil }
        var title: String?
        if bundle == Self.chromeID, preferences.chromeDomains {
            var error: NSDictionary?
            let value = chrome?.executeAndReturnError(&error).stringValue
            if error != nil || value == nil {
                warning = "Chrome inaccessible. Vérifiez Automatisation dans Réglages Système."
                return nil
            }
            // Skip private windows and non-web pages, even if there is an app rule.
            guard let value, let host = Classification.domain(from: value) else { return nil }
            activity.domain = host
        }
        if preferences.titleRules, rules.contains(where: { $0.field == .title }),
           bundle != Self.chromeID || preferences.chromeDomains {
            if AXIsProcessTrusted() {
                title = windowTitle(pid: app.processIdentifier)
            } else {
                warning = "Autorisez Tracker dans Accessibilité pour appliquer les règles sur les titres."
            }
            if title == nil && rules.contains(where: { $0.field == .title && $0.exclude }) { return nil }
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return nil }
        return Classification.classify(activity, title: title, rules: rules)
    }

    private func windowTitle(pid: pid_t) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        let element = window as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.2)
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title) == .success else { return nil }
        return title as? String
    }
}
