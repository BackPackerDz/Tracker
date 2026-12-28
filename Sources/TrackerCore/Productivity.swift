import Foundation

public enum ActivityCategory: String, CaseIterable, Codable, Sendable {
    case development, writing, design, research, communication, meetings, planning, career, social, entertainment, other

    public enum Kind { case focus, neutral, distraction }
    public var kind: Kind {
        switch self {
        case .development, .writing, .design, .research: return .focus
        case .social, .entertainment: return .distraction
        default: return .neutral
        }
    }

    private static let apps: [String: Self] = [
        "linear": .planning,
        "android studio": .development, "xcode": .development, "visual studio code": .development,
        "code": .development, "cursor": .development, "terminal": .development, "iterm2": .development,
        "warp": .development, "intellij idea": .development, "sublime text": .development,
        "codex": .development, "github desktop": .development, "zed": .development,
        "pages": .writing, "notes": .writing, "obsidian": .writing, "notion": .writing,
        "microsoft word": .writing, "keynote": .writing, "numbers": .writing, "textedit": .writing,
        "figma": .design, "sketch": .design, "adobe photoshop": .design, "blender": .design,
        "chatgpt": .research, "claude": .research, "preview": .research, "aperçu": .research,
        "slack": .communication, "mail": .communication, "messages": .communication,
        "discord": .communication, "telegram": .communication, "whatsapp": .communication,
        "microsoft teams": .communication, "microsoft outlook": .communication,
        "zoom": .meetings, "zoom.us": .meetings, "facetime": .meetings,
        "instagram": .social, "tiktok": .social, "reddit": .social,
        "netflix": .entertainment, "youtube": .entertainment, "tv": .entertainment
    ]
    private static let domains: [String: Self] = [
        "linear.app": .planning, "calendar.google.com": .planning, "trello.com": .planning,
        "asana.com": .planning, "jira.com": .planning, "atlassian.net": .planning,
        "linkedin.com": .career, "indeed.com": .career, "jobs.lever.co": .career,
        "boards.greenhouse.io": .career, "job-boards.greenhouse.io": .career, "jobs.ashbyhq.com": .career,
        "github.com": .development, "gitlab.com": .development, "localhost": .development,
        "developers.facebook.com": .development,
        "bitbucket.org": .development, "stackoverflow.com": .development,
        "platform.openai.com": .development, "developers.openai.com": .development,
        "platform.claude.com": .development, "code.claude.com": .development,
        "console.anthropic.com": .development, "docs.anthropic.com": .development,
        "aistudio.google.com": .development, "developers.google.com": .development,
        "console.cloud.google.com": .development, "firebase.google.com": .development,
        "appstoreconnect.apple.com": .development, "dash.cloudflare.com": .development,
        "vercel.com": .development, "railway.com": .development, "sentry.io": .development,
        "docs.google.com": .writing, "notion.so": .writing, "figma.com": .design, "canva.com": .design,
        "wikipedia.org": .research, "chatgpt.com": .research, "claude.ai": .research,
        "gemini.google.com": .research, "perplexity.ai": .research, "scholar.google.com": .research,
        "developer.apple.com": .research, "developer.android.com": .research, "developer.mozilla.org": .research,
        "mail.google.com": .communication, "slack.com": .communication, "web.whatsapp.com": .communication,
        "outlook.office.com": .communication, "outlook.live.com": .communication,
        "discord.com": .communication, "meet.google.com": .meetings, "zoom.us": .meetings,
        "instagram.com": .social, "facebook.com": .social, "reddit.com": .social, "x.com": .social,
        "twitter.com": .social, "tiktok.com": .social, "youtube.com": .entertainment,
        "netflix.com": .entertainment, "twitch.tv": .entertainment
    ]

    public static func key(for activity: Activity) -> String {
        if !activity.domain.isEmpty { return "web:" + activity.domain.lowercased() }
        return "app:" + (activity.bundle.isEmpty ? activity.app : activity.bundle).lowercased()
    }

    public static func detect(_ activity: Activity, overrides: [String: Self] = [:]) -> Self {
        if let override = overrides[key(for: activity)] { return override }
        if activity.domain.isEmpty { return apps[activity.app.lowercased()] ?? .other }
        return knownDomain(activity.domain) ?? .other
    }

    /// An explicit neutral match is distinct from an unknown host eligible for AI.
    public static func knownDomain(_ domain: String) -> Self? {
        let name = domain.lowercased()
        switch name {
        case "google.com", "www.google.com", "claude.com", "www.claude.com": return .research
        // Google Play hosts both the store and the developer console. A
        // hostname alone cannot distinguish a game from release management.
        case "play.google.com", "apps.apple.com": return .other
        default: break
        }
        var host = name[...]
        if let label = host.split(separator: ".", maxSplits: 1).first,
           ["accounts", "auth", "login", "signin", "sso"].contains(label) { return .other }
        while !host.isEmpty {
            if let found = domains[String(host)] { return found }
            guard let dot = host.firstIndex(of: ".") else { break }
            host = host[host.index(after: dot)...]
        }
        return nil
    }
}

public struct FocusRun: Equatable, Sendable {
    public let start: Date
    public var end: Date
    public var seconds: TimeInterval
}

/// Input is chronological, non-overlapping activity from History. Gaps never count as active.
public struct Productivity: Sendable {
    public static let threshold: TimeInterval = 15 * 60
    public static let grace: TimeInterval = 30
    public private(set) var totals: [ActivityCategory: TimeInterval] = [:]
    public private(set) var sessions: [FocusRun] = []
    public private(set) var interruptions = 0
    public private(set) var focused: TimeInterval = 0
    public private(set) var distracted: TimeInterval = 0
    public var active: TimeInterval { totals.values.reduce(0, +) }
    /// Neither focus nor a distraction. Summing decimals must not leave a negative rest.
    public var other: TimeInterval { max(0, active - focused - distracted) }
    public var deepWork: TimeInterval { sessions.reduce(0) { $0 + $1.seconds } }
    public var score: Int? {
        guard active >= Self.threshold else { return nil }
        return Int((100 * (0.6 * focused + 0.4 * deepWork) / active).rounded())
    }

    public init(_ blocks: [Block], overrides: [String: ActivityCategory] = [:],
                calendar: Calendar = .current) {
        self.init(blocks, categories: CategoryIndex(overrides), calendar: calendar)
    }

    public init(_ blocks: [Block], categories: CategoryIndex, calendar: Calendar = .current) {
        var run: FocusRun?
        var midnight = Date.distantPast
        for block in blocks where block.seconds > 0 {
            let category = categories[block.activity]
            totals[category, default: 0] += block.seconds
            if category.kind == .distraction { distracted += block.seconds }
            let sameDay = block.start < midnight
            if !sameDay { midnight = Period.day.interval(for: block.start, calendar: calendar).end }
            if let current = run {
                let connected = sameDay && block.start.timeIntervalSince(current.end) <= Self.grace
                if !connected || category.kind != .focus {
                    if connected && current.seconds >= 60 { interruptions += 1 }
                    if current.seconds >= Self.threshold { sessions.append(current) }
                    run = nil
                }
            }
            if category.kind == .focus {
                focused += block.seconds
                // A stored block can cross midnight after a time zone change.
                var start = block.start
                while start < block.end {
                    let end = min(midnight, block.end)
                    if run == nil { run = FocusRun(start: start, end: end, seconds: 0) }
                    run?.end = end
                    run?.seconds += end.timeIntervalSince(start)
                    start = end
                    if start == midnight {
                        if let run, run.seconds >= Self.threshold { sessions.append(run) }
                        run = nil
                        if start < block.end { midnight = Period.day.interval(for: start, calendar: calendar).end }
                    }
                }
            }
        }
        if let run, run.seconds >= Self.threshold { sessions.append(run) }
    }
}

/// Live suggestions use only committed seconds. One nudge per continuous stretch.
public struct ReminderEngine {
    public enum Suggestion: String, Sendable { case rest, refocus }
    private var kind: ActivityCategory.Kind?
    private var end: Date?
    private var elapsed: TimeInterval = 0
    private var sent = false
    public init() {}

    public mutating func observe(_ block: Block, category: ActivityCategory,
                                 restAfter: TimeInterval, distractAfter: TimeInterval) -> Suggestion? {
        if kind != category.kind || (end.map { block.start.timeIntervalSince($0) > Productivity.grace } ?? true) {
            elapsed = 0
            sent = false
        }
        end = block.end
        kind = category.kind
        elapsed += block.seconds
        guard !sent else { return nil }
        switch category.kind {
        case .focus where elapsed >= restAfter:
            sent = true
            return .rest
        case .distraction where elapsed >= distractAfter:
            sent = true
            return .refocus
        default: return nil
        }
    }
}
