import Foundation
import TrackerCore

/// Fictional, deterministic activity for the demo and the preview checks.
/// Real days are made of hundreds of short visits. The sample has to look the
/// same, or it hides the problems the timeline exists to solve.
enum SampleData {
    static let projects = ["Atlas Mobile", "North Studio", "Orbit Web"]

    /// The last complete week, so the demo never shows activity in the future.
    static var week: DateInterval { Period.week.interval(for: Period.week.interval(for: Date()).start - 1) }

    private enum Task {
        case build, web, design, call, review, scroll, chat, research

        /// The first entry is where most of the time goes. The rest are short detours.
        var sources: [Activity] {
            switch self {
            case .build: return [app("Android Studio"), site("github.com"), app("Terminal"), site("developer.android.com"), app("Slack")]
            case .web: return [app("Code"), site("localhost"), app("Terminal"), site("github.com"), app("Slack")]
            case .design: return [app("Figma"), app("Notes"), app("Slack"), site("figma.com")]
            case .call: return [app("Zoom"), app("Notes"), app("Slack")]
            case .review: return [site("github.com"), app("Slack"), site("linear.app"), app("Terminal")]
            case .scroll: return [site("reddit.com"), site("youtube.com")]
            case .chat: return [app("Slack"), app("Mail"), site("linear.app"), site("calendar.google.com")]
            case .research: return [site("developer.android.com"), site("claude.ai"), app("Notes"), site("github.com")]
            }
        }

        /// Average minutes on the main source before a detour.
        var stretch: Double {
            switch self {
            case .call: return 9
            case .build, .web, .design: return 5
            case .scroll: return 3
            default: return 2.4
            }
        }
    }

    private static let bundles = [
        "Android Studio": "com.google.android.studio", "Code": "com.microsoft.VSCode", "Figma": "com.figma.Desktop",
        "Terminal": "com.apple.Terminal", "Slack": "com.tinyspeck.slackmacgap", "Zoom": "us.zoom.xos",
        "Notes": "com.apple.Notes", "Mail": "com.apple.mail", "Google Chrome": "com.google.Chrome"
    ]
    private static func app(_ name: String) -> Activity { Activity(app: name, bundle: bundles[name] ?? name) }
    private static func site(_ host: String) -> Activity {
        Activity(app: "Google Chrome", bundle: bundles["Google Chrome"]!, domain: host)
    }

    /// Start minute, duration, task and project index. A missing project stays unassigned.
    private static let plans: [[(Int, Int, Task, Int?)]] = [
        [(540, 84, .build, 0), (638, 57, .design, 1), (695, 22, .call, 1), (717, 8, .scroll, nil),
         (780, 42, .review, nil), (822, 30, .build, 0), (852, 48, .web, 2), (915, 63, .web, 2), (978, 42, .build, 0)],
        [(556, 24, .chat, nil), (580, 95, .web, 2), (690, 38, .call, 2), (790, 72, .web, 2), (862, 14, .scroll, nil),
         (890, 66, .build, 0), (970, 40, .review, 0)],
        [(528, 118, .build, 0), (660, 45, .research, 0), (705, 20, .chat, nil), (785, 104, .build, 0),
         (900, 34, .call, 1), (934, 52, .design, 1), (1000, 31, .review, nil)],
        [(565, 46, .design, 1), (611, 30, .call, 1), (655, 62, .design, 1), (717, 17, .scroll, nil),
         (800, 41, .chat, nil), (850, 88, .web, 2)],
        [(535, 76, .build, 0), (611, 25, .review, 0), (650, 74, .web, 2), (775, 58, .build, 0),
         (833, 11, .scroll, nil), (860, 47, .research, 2), (920, 55, .web, 2)]
    ]

    /// A weekday of the sample. `weekday` starts at zero on Monday.
    static func day(_ weekday: Int, starting midnight: Date, week: Int = 0) -> [Block] {
        guard plans.indices.contains(weekday) else { return [] }
        var random = Generator(seed: UInt64(weekday * 31 + week * 977 + 7))
        // Vary the earlier week so that comparisons have something to show.
        let plan = week == 0 ? plans[weekday] : plans[(weekday + 2) % plans.count].dropLast()
        var blocks: [Block] = []
        for (minute, duration, task, project) in plan {
            let start = midnight.addingTimeInterval(Double(minute * 60))
            blocks += visits(to: task, from: start, seconds: Double(duration * 60), project: project.map { projects[$0] } ?? "",
                             fragmentation: 1, random: &random)
        }
        return blocks
    }

    /// The hard case. A long day of very short visits, no projects and few breaks.
    static func denseDay(starting midnight: Date) -> [Block] {
        var random = Generator(seed: 41)
        let plan: [(Int, Int, Task)] = [
            (547, 31, .chat), (578, 64, .build), (642, 9, .scroll), (651, 58, .review), (716, 47, .call), (763, 13, .scroll),
            (828, 70, .build), (898, 22, .chat), (920, 51, .research), (984, 66, .build), (1050, 12, .scroll), (1062, 44, .review)
        ]
        return plan.flatMap { minute, duration, task in
            visits(to: task, from: midnight.addingTimeInterval(Double(minute * 60)), seconds: Double(duration * 60),
                   project: "", fragmentation: 8, random: &random)
        }
    }

    private static func visits(to task: Task, from start: Date, seconds: TimeInterval, project: String,
                               fragmentation: Double, random: inout Generator) -> [Block] {
        let end = start + seconds
        let sources = task.sources
        var time = start
        var blocks: [Block] = []
        var detour = false
        while time < end {
            var activity = detour ? sources[1 + Int(random.next(upTo: Double(sources.count - 1)))] : sources[0]
            activity.project = project
            let average = detour ? 70 : task.stretch * 60
            // Whole seconds keep the sample totals exact.
            let length = max(3, (average / fragmentation * (0.25 + random.next(upTo: 1.9))).rounded())
            let next = min(end, time + length)
            blocks.append(Block(start: time, end: next, activity: activity))
            time = next
            detour.toggle()
        }
        return blocks
    }

    private struct Generator {
        var state: UInt64
        init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 }
        mutating func next(upTo limit: Double) -> Double {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53) * limit
        }
    }
}
