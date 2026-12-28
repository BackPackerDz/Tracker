import Foundation

public struct Activity: Equatable, Codable, Sendable {
    public var app: String
    public var bundle: String
    public var domain: String
    public var project: String
    public var issueID: String?

    public init(app: String, bundle: String = "", domain: String = "", project: String = "", issueID: String? = nil) {
        self.app = app
        self.bundle = bundle
        self.domain = domain
        self.project = project
        self.issueID = issueID
    }

    public var source: String { domain.isEmpty ? app : domain }
}

public struct Block: Identifiable, Equatable, Sendable {
    public let id: Int64
    public var start: Date
    public var end: Date
    public var activity: Activity

    public init(id: Int64 = 0, start: Date, end: Date, activity: Activity) {
        self.id = id
        self.start = start
        self.end = end
        self.activity = activity
    }

    public var seconds: TimeInterval { end.timeIntervalSince(start) }

    public func clipped(to range: DateInterval) -> Block? {
        guard start < range.end, end > range.start else { return nil }
        return Block(id: id, start: max(start, range.start), end: min(end, range.end), activity: activity)
    }
}

public struct Rule: Identifiable, Codable, Equatable, Sendable {
    public enum Field: String, Codable, CaseIterable, Sendable { case app, domain, title }
    public var id = UUID()
    public var field: Field
    public var pattern: String
    public var project: String
    public var exclude: Bool

    public init(field: Field, pattern: String, project: String = "", exclude: Bool = false) {
        self.field = field
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        self.pattern = field == .domain ? Self.domainPattern(trimmed) ?? trimmed : trimmed
        self.project = project
        self.exclude = exclude
    }

    /// Accept a hostname or pasted web address. Never turn user info into a rule.
    public static func domainPattern(_ input: String) -> String? {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("*.") { value.removeFirst(2) }
        guard !value.isEmpty, !value.contains("\\") else { return nil }
        let address = value.contains("://") ? value : "https://" + value
        guard let url = URL(string: address), url.user == nil, url.password == nil,
              let host = Classification.domain(from: address) else { return nil }
        return FocusPolicy.hostname(host, allowLocal: true)
    }

    func matches(_ activity: Activity, title: String?) -> Bool {
        let key = pattern.lowercased()
        guard !key.isEmpty else { return false }
        switch field {
        case .app: return activity.app.lowercased() == key || activity.bundle.lowercased() == key
        case .domain:
            let host = activity.domain.lowercased()
            return host == key || host.hasSuffix("." + key)
        case .title: return title?.localizedCaseInsensitiveContains(pattern) == true
        }
    }
}

public enum Classification {
    // The path, query, credentials and fragment never enter the Activity model.
    public static func domain(from urlString: String) -> String? {
        guard let url = URL(string: urlString), ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return host.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    public static func classify(_ activity: Activity, title: String? = nil, rules: [Rule]) -> Activity? {
        let hits = rules.filter { $0.matches(activity, title: title) }
        guard !hits.contains(where: \.exclude) else { return nil }
        var result = activity
        // Prefer precise evidence over a general app rule. New rules are inserted first.
        for field in [Rule.Field.title, .domain, .app] {
            if let rule = hits.first(where: { $0.field == field }) {
                result.project = rule.project
                break
            }
        }
        return result
    }
}

/// Attribute a short interval to its *previous* owner. Drop unobserved gaps,
/// including sleep, process suspension and wall-clock jumps.
public struct Recorder {
    public private(set) var current: Activity?
    private var previous: Date?
    public init() {}

    public mutating func reset() { current = nil; previous = nil }

    public mutating func observe(_ next: Activity?, at now: Date, idleFor: TimeInterval = 0,
                                 threshold: TimeInterval = 300) -> Block? {
        // Reject late responses inside the sample window. A larger correction
        // starts a new interval, without billing the discontinuity.
        if let previous, now < previous {
            guard previous.timeIntervalSince(now) > 12 else { return nil }
            reset()
        }
        let idle = idleFor >= threshold
        defer {
            current = idle ? nil : next
            previous = now
        }
        guard let start = previous, let current, now > start, now.timeIntervalSince(start) <= 12 else { return nil }
        let end = idle ? now.addingTimeInterval(threshold - idleFor) : now
        guard end > start else { return nil }
        return Block(start: start, end: end, activity: current)
    }
}

public enum Period: String, CaseIterable, Sendable {
    case day = "Day", week = "Week"

    public func interval(for date: Date, calendar: Calendar = .current) -> DateInterval {
        var c = calendar
        c.firstWeekday = 2
        return c.dateInterval(of: self == .day ? .day : .weekOfYear, for: date)!
    }
}

public struct Summary {
    public var active: TimeInterval = 0
    public var unassigned: TimeInterval = 0
    public var projects: [String: TimeInterval] = [:]
    public var sources: [String: TimeInterval] = [:]

    public init(_ blocks: [Block]) {
        for b in blocks {
            active += b.seconds
            if b.activity.project.isEmpty { unassigned += b.seconds }
            projects[b.activity.project, default: 0] += b.seconds
            sources[b.activity.source, default: 0] += b.seconds
        }
    }
}
