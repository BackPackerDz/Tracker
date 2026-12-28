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
    // Optional so that V1 JSON decodes without enabling new capture sources.
    var additionalBrowsers: Set<Browser>?
    var categories: [String: ActivityCategory]?
    var classifyDomains: Bool?
    var menuMetric: MenuMetric?
    var widgetVisible: Bool?
    var activeGoalMinutes: Int?
    var focusGoalMinutes: Int?
    var linearEnabled: Bool?
    var linearTeam: String?
    var meetingCalendarID: String?
    var shieldEnabled: Bool?
    var shieldDomains: Set<String>?

    var showWidget: Bool { widgetVisible ?? true }
    var activeGoal: Int { max(15, activeGoalMinutes ?? 480) }
    var focusGoal: Int { max(15, focusGoalMinutes ?? 240) }
    var schedule: WorkSchedule?
    var trackAtLaunch: Bool?
    var reminders: Bool?
    var restAfterMinutes: Int?
    var distractionMinutes: Int?

    mutating func normalizeDomainRules() {
        for index in rules.indices where rules[index].field == .domain {
            if let host = Rule.domainPattern(rules[index].pattern) { rules[index].pattern = host }
        }
    }

    func domainsEnabled(for browser: Browser) -> Bool {
        browser == .chrome ? chromeDomains : (additionalBrowsers?.contains(browser) ?? false)
    }

    mutating func setDomains(_ enabled: Bool, for browser: Browser) {
        if browser == .chrome { chromeDomains = enabled; return }
        var browsers = additionalBrowsers ?? []
        if enabled { browsers.insert(browser) } else { browsers.remove(browser) }
        additionalBrowsers = browsers
    }
}

enum Browser: String, Codable, CaseIterable {
    case chrome = "com.google.Chrome", safari = "com.apple.Safari", firefox = "org.mozilla.firefox"
    case brave = "com.brave.Browser", arc = "company.thebrowser.Browser"

    var name: String { self == .chrome ? "Google Chrome" : String(describing: self).capitalized }

    /// An empty response can mean a private window. Only count local pages
    /// when the script has positively checked that this is a normal window.
    func trackedHost(for address: String) -> String? {
        if let host = Classification.domain(from: address), !host.isEmpty { return host }
        guard self == .chrome || self == .brave,
              let scheme = URL(string: address)?.scheme?.lowercased(),
              ["file", "chrome", "brave", "about"].contains(scheme) else { return nil }
        return ""
    }

    var script: String? {
        guard self != .firefox else { return nil }
        let guardMode = self == .chrome || self == .brave
            ? "if mode of currentWindow is not \"normal\" then return \"\"" : ""
        let tab = self == .safari ? "current tab" : "active tab"
        return """
            with timeout of 1 second
                tell application id "\(rawValue)"
                    if it is not running then return ""
                    if (count of windows) is 0 then return ""
                    set currentWindow to front window
                    \(guardMode)
                    return URL of \(tab) of currentWindow
                end tell
            end timeout
            """
    }
}

/// On-device metadata only. Never serialize a title or a URL.
@MainActor
final class Capture {
    private var scripts: [Browser: NSAppleScript] = [:]
    private var browserWarnings: [Browser: String] = [:]
    private var titleWarning: String?
    var warning: String? { titleWarning ?? Browser.allCases.compactMap { browserWarnings[$0] }.first }

    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static var idle: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
    }

    func read(_ preferences: Preferences) -> Activity? {
        browserWarnings = browserWarnings.filter { preferences.domainsEnabled(for: $0.key) }
        if !preferences.titleRules { titleWarning = nil }
        guard let app = NSWorkspace.shared.frontmostApplication, let name = app.localizedName,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let bundle = app.bundleIdentifier ?? name
        guard !["com.apple.loginwindow", "com.apple.ScreenSaver.Engine", "com.apple.Passwords",
                "com.agilebits.onepassword7", "com.1password.1password"].contains(bundle) else { return nil }
        var activity = Activity(app: name, bundle: bundle)
        let rules = preferences.rules
        guard Classification.classify(activity, rules: rules) != nil else { return nil }
        var title: String?
        let browser = Browser(rawValue: bundle)
        let team = preferences.linearTeam ?? ""
        if let browser, preferences.domainsEnabled(for: browser) {
            guard let url = activeURL(for: browser, pid: app.processIdentifier),
                  let host = browser.trackedHost(for: url) else { return nil }
            browserWarnings[browser] = nil
            if host.isEmpty, preferences.titleRules,
               rules.contains(where: { $0.field == .title && $0.exclude }) { return nil }
            activity.domain = host
            if preferences.linearEnabled == true {
                activity.issueID = LinearIssue.fromURL(url, team: team)
            }
        }
        let matchIssueTitle = preferences.linearEnabled == true && !team.isEmpty &&
            (name == "Linear" || ActivityCategory.detect(activity) == .development)
        if preferences.titleRules, matchIssueTitle || rules.contains(where: { $0.field == .title }),
           browser == nil || !activity.domain.isEmpty {
            if AXIsProcessTrusted() {
                titleWarning = nil
                title = windowTitle(pid: app.processIdentifier)
            } else {
                titleWarning = "Allow Tracker in Accessibility to use window title rules."
            }
            if title == nil && rules.contains(where: { $0.field == .title && $0.exclude }) { return nil }
            if matchIssueTitle, activity.issueID == nil, let title {
                activity.issueID = LinearIssue.firstID(in: title, team: team)
            }
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return nil }
        return Classification.classify(activity, title: title, rules: rules)
    }

    private func activeURL(for browser: Browser, pid: pid_t) -> String? {
        if browser == .firefox {
            guard AXIsProcessTrusted(), let url = firefoxURL(pid: pid) else {
                browserWarnings[browser] = "Firefox tracking paused. Check Accessibility or disable Firefox website tracking."
                return nil
            }
            return url
        }
        if scripts[browser] == nil, let source = browser.script {
            scripts[browser] = NSAppleScript(source: source)
        }
        var error: NSDictionary?
        let value = scripts[browser]?.executeAndReturnError(&error).stringValue
        guard error == nil, let value else {
            browserWarnings[browser] = "\(browser.name) tracking paused. Check Automation in System Settings."
            return nil
        }
        return value
    }

    private func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private func element(_ name: String, of parent: AXUIElement) -> AXUIElement? {
        guard let value = attribute(name, of: parent), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func focusedWindow(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        guard let window = element(kAXFocusedWindowAttribute, of: app) else { return nil }
        AXUIElementSetMessagingTimeout(window, 0.2)
        return window
    }

    private func windowTitle(pid: pid_t) -> String? {
        guard let window = focusedWindow(pid: pid) else { return nil }
        return attribute(kAXTitleAttribute, of: window) as? String
    }

    // Firefox does not provide the Safari/Chromium scripting dictionary. Read
    // only document metadata, never a text field, page contents or typed query.
    private func firefoxURL(pid: pid_t) -> String? {
        guard let window = focusedWindow(pid: pid) else { return nil }
        if let document = attribute(kAXDocumentAttribute, of: window) as? String {
            return document
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var node = element(kAXFocusedUIElementAttribute, of: app)
        var document: String?
        let deadline = ProcessInfo.processInfo.systemUptime + 0.15
        for _ in 0..<32 {
            guard let current = node, ProcessInfo.processInfo.systemUptime < deadline else { break }
            if CFEqual(current, window) { return document }
            AXUIElementSetMessagingTimeout(current, 0.1)
            if attribute(kAXRoleAttribute, of: current) as? String == "AXWebArea",
               let value = attribute(kAXURLAttribute, of: current) {
                document = (value as? URL)?.absoluteString ?? (value as? String)
            }
            node = element(kAXParentAttribute, of: current)
        }
        return nil
    }
}
