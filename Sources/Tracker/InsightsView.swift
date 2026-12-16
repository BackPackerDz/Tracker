import SwiftUI
import TrackerCore

extension ActivityCategory {
    var label: String {
        switch self {
        case .planning: return "Planning"
        case .development: return "Development"
        case .design: return "Design"
        case .research: return "Research"
        case .writing: return "Writing"
        case .communication: return "Communication"
        case .meetings: return "Meetings"
        case .career: return "Career"
        case .social: return "Social media"
        case .entertainment: return "Entertainment"
        case .other: return "Other"
        }
    }
}

extension ReminderEngine.Suggestion {
    var message: String {
        self == .rest ? "You’ve been focusing for a while. Time for a break?"
            : "You’ve spent some time on a distraction. Ready to refocus?"
    }
}

struct CategoryPicker: View {
    let model: TrackerModel
    let activity: Activity

    var body: some View {
        let key = ActivityCategory.key(for: activity)
        let automatic = model.inferred[key].map { "AI · " + $0.label }
            ?? "Auto · " + ActivityCategory.detect(activity).label
        Picker("Category", selection: Binding<ActivityCategory?>(
            get: { model.preferences.categories?[key] }, set: { model.categorize(activity, as: $0) }
        )) {
            Text(automatic).tag(ActivityCategory?.none)
            Divider()
            ForEach(ActivityCategory.allCases, id: \.self) { category in
                Text(category.label).tag(Optional(category))
            }
        }.labelsHidden().frame(maxWidth: 200)
            .help("Applies to all activity from this source. Your project stays the same.")
    }
}

private enum Tone {
    static let focus = Ink.color(0x347663, 0x94C9AF)
    static let neutral = Ink.color(0x8D9FB9, 0x8298BB)
    static let distraction = Ink.color(0xC36A4E, 0xE8A17D)
    static func fill(_ category: ActivityCategory) -> Color {
        switch category.kind {
        case .focus: return focus
        case .neutral: return neutral
        case .distraction: return distraction
        }
    }
}

struct InsightsView: View {
    let model: TrackerModel
    @State private var explain = false
    @State private var showSummary = false

    var body: some View {
        let report = Productivity(model.blocks, overrides: model.categories)
        let prior = Productivity(model.previousBlocks, overrides: model.categories)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 0) {
                    score(report)
                    Spacer()
                    metric("Active time", report.active, prior.active, prior: prior)
                    Spacer()
                    metric("Deep work", report.deepWork, prior.deepWork, prior: prior)
                    Spacer()
                    metric("Distractions", report.distracted, prior.distracted, prior: prior)
                    Spacer()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Interruptions").foregroundStyle(Ink.secondary)
                        Text(String(report.interruptions)).font(.system(size: 24, weight: .semibold))
                        Text(prior.active > 0 ? "Previous · \(prior.interruptions)" : "Previous · —")
                            .font(.callout).foregroundStyle(Ink.secondary)
                    }
                }.monospacedDigit()
                Divider()
                ActivityChart(model: model)
                connections
                HStack {
                    Text(model.period == .day ? "Compared with the full previous day" : "Compared with the full previous week")
                        .font(.callout).foregroundStyle(Ink.secondary)
                    Spacer()
                    Button { showSummary = true } label: {
                        Label("View summary", systemImage: "text.alignleft")
                    }.buttonStyle(TrackerButton())
                }
                Divider()
                HStack(alignment: .top, spacing: 24) {
                    categories(report).frame(maxWidth: .infinity)
                    Divider()
                    sessions(report).frame(maxWidth: .infinity)
                }
            }.padding(.trailing, 4).padding(.bottom, 10)
        }
        .sheet(isPresented: $showSummary) {
            SummarySheet(summary: LocalSummary(report: report, period: model.period))
        }
    }

    @ViewBuilder private var connections: some View {
        if model.preferences.meetingCalendarID != nil {
            let meetings = MeetingSummary(slots: model.meetingCalendar.slots, during: model.range, blocks: model.blocks)
            Divider()
            HStack {
                Label("Scheduled meetings", systemImage: "calendar").font(.headline)
                Spacer()
                if let message = model.meetingCalendar.message {
                    Text(message).foregroundStyle(Ink.secondary)
                } else {
                    Text("\(meetings.events.count) scheduled · \(Fmt.duration(meetings.scheduled)) planned · \(Fmt.duration(meetings.tracked)) tracked during meetings")
                        .monospacedDigit().help("Tracked activity during calendar events does not confirm attendance.")
                }
            }
        }
        let issues = LinearIssue.totals(model.blocks)
        if model.preferences.linearEnabled == true || !issues.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Label("Linear issues", systemImage: "tag").font(.headline)
                if issues.isEmpty {
                    Text("Open an issue in a tracked browser to see time by ID.").foregroundStyle(Ink.secondary)
                }
                ForEach(issues, id: \.id) { row in
                    HStack {
                        Text(row.id).fontWeight(.medium)
                        Spacer()
                        Text(Fmt.duration(row.seconds)).monospacedDigit()
                        if model.focusIssueID == row.id {
                            Text("In focus").foregroundStyle(Ink.accent)
                        } else if model.preferences.linearEnabled == true && model.session == nil && model.enabled {
                            Button("Focus on issue") { model.startSession(.focus, issueID: row.id) }
                                .help("Tag development time with this ID during focus. Detected issue IDs take priority.")
                        }
                    }
                }
            }
        }
    }

    private func score(_ report: Productivity) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(Ink.track, lineWidth: 6)
                Circle().trim(from: 0, to: CGFloat(report.score ?? 0) / 100)
                    .stroke(Tone.focus, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(report.score.map(String.init) ?? "—").font(.system(size: 21, weight: .semibold))
            }.frame(width: 62, height: 62).padding(4)
            VStack(alignment: .leading, spacing: 6) {
                Button { explain.toggle() } label: {
                    Label("Focus score", systemImage: "info.circle").fontWeight(.medium)
                }.buttonStyle(.plain)
                    .popover(isPresented: $explain) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("How scoring works").font(.headline)
                            Text("After 15 active minutes, the score out of 100 combines your focused share (60%) and deep work share (40%).")
                            Text("Development, design, research and writing count as focus. Runs of at least 15 active minutes count as deep work. Gaps of up to 30 seconds connect blocks without adding time.")
                            Text("Leaving a focus category after at least a minute counts as an interruption. Social media and entertainment count as distractions. Adjust categories in the activity log.")
                        }.frame(width: 340, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(20)
                    }
                Text(report.score == nil ? "After 15 min" : "Out of 100").foregroundStyle(Ink.secondary)
            }
        }
    }

    private func metric(_ title: String, _ value: TimeInterval, _ old: TimeInterval, prior: Productivity) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundStyle(Ink.secondary)
            Text(Fmt.duration(value)).font(.system(size: 24, weight: .semibold))
            Text("Previous · " + (prior.active > 0 ? Fmt.duration(old) : "—")).font(.callout).foregroundStyle(Ink.secondary)
        }
    }

    private func categories(_ report: Productivity) -> some View {
        let sorted = report.totals.keys.sorted {
            let a = report.totals[$0] ?? 0, b = report.totals[$1] ?? 0
            return a == b ? $0.rawValue < $1.rawValue : a > b
        }
        return VStack(alignment: .leading, spacing: 14) {
            Text("Categories").font(.system(size: 17, weight: .semibold))
            ForEach(sorted, id: \.self) { category in
                let duration = report.totals[category] ?? 0
                HStack(spacing: 10) {
                    Text(category.label).lineLimit(1).frame(width: 128, alignment: .leading)
                    GeometryReader { geo in
                        Capsule().fill(Ink.track).overlay(alignment: .leading) {
                            Capsule().fill(Tone.fill(category)).frame(width: max(2, geo.size.width * duration / max(1, report.active)))
                        }
                    }.frame(height: 7)
                    Text(Fmt.duration(duration)).monospacedDigit().frame(width: 68, alignment: .trailing)
                }
            }
            Text("Edit categories in the activity log.").font(.callout).foregroundStyle(Ink.secondary)
        }
    }

    private func sessions(_ report: Productivity) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Deep work sessions").font(.system(size: 17, weight: .semibold))
                Spacer()
                Text(String(report.sessions.count)).foregroundStyle(Ink.secondary)
            }
            if report.sessions.isEmpty {
                Text("Focus periods of 15 minutes or longer will appear here.")
                    .foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(report.sessions.reversed(), id: \.start) { run in
                HStack {
                    Circle().fill(Tone.focus).frame(width: 8, height: 8)
                    Text(Fmt.clock(run.start, weekday: model.period == .week) + " – " + Fmt.clock(run.end))
                    Spacer()
                    Text(Fmt.duration(run.seconds)).fontWeight(.semibold)
                }.monospacedDigit()
            }
        }
    }
}

private struct ActivityChart: View {
    let model: TrackerModel

    private struct Bucket: Identifiable {
        let id: Date
        let report: Productivity
    }

    private var buckets: [Bucket] {
        let calendar = Calendar.current
        let unit: Calendar.Component = model.period == .day ? .hour : .day
        var start = model.range.start
        var result = [Bucket]()
        while start < model.range.end, let end = calendar.date(byAdding: unit, value: 1, to: start), end > start {
            let range = DateInterval(start: start, end: end)
            let blocks = model.blocks.compactMap { $0.clipped(to: range) }
            result.append(Bucket(id: start, report: Productivity(blocks, overrides: model.categories)))
            start = end
        }
        return result
    }

    var body: some View {
        let values = buckets
        let peak = max(1, values.map(\.report.active).max() ?? 0)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Text(model.period == .day ? "Hourly activity" : "Daily activity")
                    .font(.system(size: 17, weight: .semibold))
                Spacer()
                legend("Focus", Tone.focus)
                legend("Other activity", Tone.neutral)
                legend("Distractions", Tone.distraction)
            }
            HStack(spacing: model.period == .day ? 5 : 14) {
                ForEach(values) { bin in
                    let data = bin.report
                    VStack(spacing: 7) {
                        if model.period == .week {
                            Text(Fmt.duration(data.active)).monospacedDigit().font(.callout)
                        }
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Rectangle().fill(Tone.distraction).frame(height: 100 * data.distracted / peak)
                            Rectangle().fill(Tone.neutral).frame(height: 100 * max(0, data.active - data.focused - data.distracted) / peak)
                            Rectangle().fill(Tone.focus).frame(height: 100 * data.focused / peak)
                        }.frame(height: 100).background(Ink.rail).clipShape(RoundedRectangle(cornerRadius: 5))
                        Text(Fmt.date(bin.id, model.period == .day ? "HH" : "EEE d"))
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(Fmt.duration(data.active)) · Focus \(Fmt.duration(data.focused)) · Distractions \(Fmt.duration(data.distracted))")
                    .accessibilityElement(children: .combine)
                    .accessibilityValue("Focus \(Fmt.duration(data.focused)), distractions \(Fmt.duration(data.distracted))")
                }
            }
        }
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(title).font(.callout).foregroundStyle(Ink.secondary)
        }
    }
}

private struct SummarySheet: View {
    @State private var snapshot: LocalSummary
    @State private var result: String?
    @State private var working = false
    @State private var failed = false
    @State private var task: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss

    init(summary: LocalSummary) { _snapshot = State(initialValue: summary) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(snapshot.period == .day ? "Daily summary" : "Weekly summary")
                .font(.system(size: 23, weight: .semibold, design: .serif))
            Text(snapshot.fallback).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Divider()
            if let result {
                Label("Apple Intelligence · Check for accuracy", systemImage: "sparkles").font(.headline)
                ScrollView { Text(result).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 120)
            } else if working {
                ProgressView("Summarizing on this Mac…").controlSize(.small)
            } else if !LocalIntelligence.available {
                Text("AI summaries require macOS 26 and Apple Intelligence on this Mac.").foregroundStyle(Ink.secondary)
            } else if snapshot.report.active < 60 {
                Text("AI summaries become available after one active minute.").foregroundStyle(Ink.secondary)
            } else {
                Text(failed ? "AI summary unavailable. Your statistics are still available." :
                        "The summary only uses durations and counts. App and project names stay private.")
                    .foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Generate on-device summary") {
                    working = true
                    task = Task {
                        let text = try? await snapshot.generate()
                        guard !Task.isCancelled else { return }
                        result = text
                        failed = text == nil
                        working = false
                    }
                }.buttonStyle(TrackerButton(filled: true))
            }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width: 510).onDisappear { task?.cancel() }
    }
}
