import SwiftUI
import TrackerCore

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

/// One category in a ranked list, here and in the menu panel.
struct CategoryRow: View {
    let category: ActivityCategory
    let seconds: TimeInterval
    let peak: TimeInterval

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: category.symbol).font(.system(size: 12)).foregroundStyle(Ink.secondary).frame(width: 20)
            Text(category.label).lineLimit(1).frame(width: 104, alignment: .leading)
            ShareBar(fraction: seconds / max(1, peak), color: category.kind.color)
            Text(Fmt.duration(seconds)).fontWeight(.medium).monospacedDigit().frame(width: 58, alignment: .trailing)
        }.font(.system(size: 13)).frame(height: 20).accessibilityElement(children: .combine)
    }

    static func ranked(_ report: Productivity) -> [(category: ActivityCategory, seconds: TimeInterval)] {
        report.totals.map { ($0.key, $0.value) }
            .sorted { $0.1 == $1.1 ? $0.0.rawValue < $1.0.rawValue : $0.1 > $1.1 }
    }
}

struct InsightsView: View {
    let model: TrackerModel
    @State private var showsAllSessions = false

    /// A day or week in progress compares with the same point of the previous one.
    private var baseline: [Block] {
        guard model.isToday else { return model.previousBlocks }
        let previous = model.period.interval(for: model.range.start - 1)
        let elapsed = min(previous.duration, Date().timeIntervalSince(model.range.start))
        let range = DateInterval(start: previous.start, duration: elapsed)
        return model.previousBlocks.compactMap { $0.clipped(to: range) }
    }

    private var comparison: String {
        let previous = model.period == .day ? "the day before" : "the week before"
        return "Compared with " + previous + (model.isToday ? ", up to the same time" : "")
    }

    var body: some View {
        let categories = CategoryIndex(model.categories)
        let report = Productivity(model.blocks, categories: categories)
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                ScoreSummary(report: report, period: model.period)
                    // Discard stale generated text when the facts sent to the model change.
                    .id("\(model.range.start) \(LocalSummary(report: report, period: model.period).facts)")
                figures(report, Productivity(baseline, categories: categories))
                ActivityChart(model: model, categories: categories)
                HStack(alignment: .top, spacing: 34) {
                    ranking(report).frame(maxWidth: .infinity)
                    sessions(report).frame(maxWidth: .infinity)
                }
                connections
            }.padding(.horizontal, 22).padding(.top, 4).padding(.bottom, 24)
        }
    }

    // MARK: Figures

    private func figures(_ report: Productivity, _ prior: Productivity) -> some View {
        let known = prior.active > 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 0) {
                figure("Active time", report.active, prior.active, known)
                figure("Focus", report.focused, prior.focused, known)
                figure("Deep work", report.deepWork, prior.deepWork, known)
                figure("Distractions", report.distracted, prior.distracted, known)
                cell("Interruptions", change: report.interruptions - prior.interruptions, String(abs(report.interruptions - prior.interruptions)), known) {
                    Text(String(report.interruptions)).font(.system(size: 22, weight: .semibold)).tracking(-0.5)
                }
            }.padding(.vertical, 14).background(Ink.rail, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            if known { Text(comparison).font(.system(size: 12)).foregroundStyle(Ink.secondary) }
        }
    }

    private func figure(_ title: String, _ value: TimeInterval, _ old: TimeInterval, _ known: Bool) -> some View {
        // Compare what the reader sees, so equal minutes never show a change.
        let change = Int(value / 60) - Int(old / 60)
        return cell(title, change: change, Fmt.duration(Double(abs(change) * 60)), known) { DurationText(seconds: value, size: 22) }
    }

    private func cell<Value: View>(_ title: String, change: Int, _ difference: String, _ known: Bool,
                                   @ViewBuilder value: () -> Value) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).foregroundStyle(Ink.secondary)
            value()
            if known {
                HStack(spacing: 4) {
                    if change != 0 { Image(systemName: change > 0 ? "arrow.up" : "arrow.down").font(.system(size: 9, weight: .bold)) }
                    Text(change == 0 ? "No change" : difference).monospacedDigit()
                }.foregroundStyle(Ink.secondary)
            }
        }
        .font(.system(size: 12)).lineLimit(1)
        .padding(.leading, 16).frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityValue(known && change != 0 ? (change > 0 ? "up " : "down ") + difference : "")
    }

    // MARK: Lists

    private func ranking(_ report: Productivity) -> some View {
        let rows = CategoryRow.ranked(report)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Categories").sectionTitle()
            ForEach(rows, id: \.category) { CategoryRow(category: $0.category, seconds: $0.seconds, peak: rows[0].seconds) }
            Text("Right-click an app in Activity to change its category.").font(.system(size: 12)).foregroundStyle(Ink.secondary)
        }
    }

    private func sessions(_ report: Productivity) -> some View {
        let peak = max(1, report.sessions.map(\.seconds).max() ?? 0)
        let runs = Array(report.sessions.reversed())
        let limit = 10
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Deep work").sectionTitle()
                Text(String(report.sessions.count)).font(.system(size: 12)).foregroundStyle(Ink.tertiary).monospacedDigit()
            }
            if report.sessions.isEmpty {
                Text("Stay focused for 15 minutes without an interruption and the session appears here.")
                    .font(.system(size: 13)).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(showsAllSessions ? runs : Array(runs.prefix(limit)), id: \.start) { run in
                HStack(spacing: 10) {
                    Text(Fmt.clock(run.start, weekday: model.period == .week) + " – " + Fmt.clock(run.end)).foregroundStyle(Ink.secondary)
                        .frame(width: model.period == .week ? 120 : 92, alignment: .leading)
                    ShareBar(fraction: run.seconds / peak, color: Ink.focus)
                    Text(Fmt.duration(run.seconds)).fontWeight(.medium).frame(width: 58, alignment: .trailing)
                }.font(.system(size: 13)).monospacedDigit().frame(height: 20).accessibilityElement(children: .combine)
            }
            if runs.count > limit {
                Button(showsAllSessions ? "Show fewer" : "Show all \(runs.count)") { showsAllSessions.toggle() }.buttonStyle(TrackerButton())
            }
        }
    }

    // MARK: Connections

    @ViewBuilder private var connections: some View {
        if model.preferences.meetingCalendarID != nil {
            let meetings = MeetingSummary(slots: model.meetingCalendar.slots, during: model.range, blocks: model.blocks)
            VStack(alignment: .leading, spacing: 8) {
                Text("Scheduled meetings").sectionTitle()
                Text(model.meetingCalendar.message
                     ?? "\(meetings.events.count) scheduled, \(Fmt.duration(meetings.scheduled)) planned and \(Fmt.duration(meetings.tracked)) tracked during meetings")
                    .font(.system(size: 13)).foregroundStyle(Ink.secondary).monospacedDigit()
                    .help("Tracked activity during calendar events does not confirm attendance.")
            }
        }
        let issues = LinearIssue.totals(model.blocks)
        if model.preferences.linearEnabled == true || !issues.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Linear issues").sectionTitle()
                if issues.isEmpty {
                    Text("Open an issue in a tracked browser to see time by ID.").font(.system(size: 13)).foregroundStyle(Ink.secondary)
                }
                ForEach(issues, id: \.id) { row in
                    HStack(spacing: 10) {
                        Text(row.id).fontWeight(.medium).frame(width: 110, alignment: .leading)
                        ShareBar(fraction: row.seconds / max(1, issues[0].seconds), color: Ink.focus)
                        Text(Fmt.duration(row.seconds)).fontWeight(.medium).frame(width: 58, alignment: .trailing)
                        if model.focusIssueID == row.id {
                            Text("In focus").foregroundStyle(Ink.accent)
                        } else if model.preferences.linearEnabled == true && model.session == nil && model.enabled {
                            Button("Focus on issue") { model.startSession(.focus, issueID: row.id) }.buttonStyle(TrackerButton())
                                .help("Tag development time with this ID during focus. Detected issue IDs take priority.")
                        }
                    }.font(.system(size: 13)).monospacedDigit().frame(minHeight: 20)
                }
            }
        }
    }
}

/// The score, what it is made of and the period in plain words.
private struct ScoreSummary: View {
    let report: Productivity
    let period: Period
    @State private var explains = false
    @State private var insight: String?
    @State private var failed = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        HStack(alignment: .center, spacing: 26) {
            ScoreRing(score: report.score, size: 112)
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(LocalSummary(report: report, period: period).fallback)
                        .font(.system(size: 15)).lineSpacing(3).textSelection(.enabled)
                    if let insight {
                        Text(insight).font(.system(size: 13)).foregroundStyle(Ink.secondary).lineSpacing(2).textSelection(.enabled)
                        Label("Apple Intelligence. Check for accuracy.", systemImage: "sparkles")
                            .font(.system(size: 11)).foregroundStyle(Ink.tertiary)
                    }
                }.fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 22) {
                    part("Focus share", report.focused, weight: 60)
                    part("Deep work share", report.deepWork, weight: 40)
                    Spacer(minLength: 0)
                    if insight == nil { generate }
                    Button { explains.toggle() } label: { Label("How scoring works", systemImage: "info.circle") }
                        .buttonStyle(IconButton()).help("How scoring works").popover(isPresented: $explains) { explanation }
                }
            }
        }.onDisappear { task?.cancel() }
    }

    private func part(_ title: String, _ seconds: TimeInterval, weight: Int) -> some View {
        let share = report.active > 0 ? seconds / report.active : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).foregroundStyle(Ink.secondary)
                Spacer(minLength: 0)
                Text(Fmt.share(seconds, of: report.active)).fontWeight(.medium).monospacedDigit()
            }.font(.system(size: 12)).lineLimit(1)
            Capsule().fill(Ink.track).frame(height: 5).overlay(alignment: .leading) {
                GeometryReader { proxy in Capsule().fill(Ink.focus).frame(width: proxy.size.width * share) }
            }
        }.frame(minWidth: 118, maxWidth: 180).help("Worth \(weight) of the 100 points")
            .accessibilityElement(children: .combine)
    }

    private var generate: some View {
        Button {
            failed = false
            let summary = LocalSummary(report: report, period: period)
            task = Task {
                let text = try? await summary.generate()
                guard !Task.isCancelled else { return }
                insight = text
                failed = text == nil
                task = nil
            }
        } label: {
            HStack(spacing: 6) {
                if task != nil { ProgressView().controlSize(.mini) } else { Image(systemName: "sparkles") }
                Text(failed ? "Try again" : "Get insight")
            }.fixedSize()
        }
        .buttonStyle(TrackerButton()).disabled(!LocalIntelligence.available || report.active < 60 || task != nil)
        .help(!LocalIntelligence.available ? "Requires macOS 26 and Apple Intelligence on this Mac."
              : failed ? "The on-device model did not return a usable answer."
              : "Runs on this Mac from durations and counts. App and project names stay private.")
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How scoring works").font(.headline)
            Text("After 15 active minutes, the score out of 100 combines your focused share (60%) and deep work share (40%).")
            Text("Development, design, research and writing count as focus. Runs of at least 15 active minutes count as deep work. Gaps of up to 30 seconds connect blocks without adding time.")
            Text("Leaving a focus category after at least a minute counts as an interruption. Social media and entertainment count as distractions. Right-click an app in Activity to change its category.")
            Divider()
            Text("Focus depth").font(.headline)
            Text(DayTimeline.explanation)
        }.font(.system(size: 13)).frame(width: 340, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(20)
    }
}

/// Time for each hour of a day or each day of a week, trimmed to the hours in use.
private struct ActivityChart: View {
    let model: TrackerModel
    let categories: CategoryIndex
    @State private var hovered: Int?

    private struct Bucket: Identifiable {
        let id: Int
        let start: Date
        let report: Productivity
    }

    private static let height: CGFloat = 132

    private var buckets: [Bucket] {
        let calendar = Calendar.current
        let daily = model.period == .day
        var start = model.range.start
        var result: [Bucket] = []
        while start < model.range.end, let end = calendar.date(byAdding: daily ? .hour : .day, value: 1, to: start), end > start {
            let range = DateInterval(start: start, end: end)
            result.append(Bucket(id: result.count, start: start,
                                 report: Productivity(model.blocks.compactMap { $0.clipped(to: range) }, categories: categories)))
            start = end
        }
        guard daily, let first = result.firstIndex(where: { $0.report.active > 0 }),
              let last = result.lastIndex(where: { $0.report.active > 0 }) else { return result }
        // Keep at least eight hours so that a short day does not turn into two huge bars.
        let end = min(result.count, max(last + 1, first + 8))
        return Array(result[max(0, min(first, end - 8))..<end])
    }

    var body: some View {
        let buckets = buckets
        let daily = model.period == .day
        let goal = Double(model.preferences.activeGoal * 60)
        let highest = max(buckets.map(\.report.active).max() ?? 0, daily ? 0 : goal)
        // An hour never holds more than 60 minutes. Days use an even number of hours.
        let top = daily ? 3600 : max(4, (highest / 3600 / 4).rounded(.up) * 4) * 3600
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Text(daily ? "By hour" : "By day").sectionTitle()
                Spacer()
                ForEach([ActivityCategory.Kind.focus, .neutral, .distraction], id: \.self) { KindLabel(kind: $0) }
                if !daily {
                    HStack(spacing: 6) {
                        Self.dashes(from: .zero, width: 18).frame(width: 18, height: 1.5)
                        Text("\(Fmt.goal(model.preferences.activeGoal)) goal")
                    }.font(.system(size: 12)).foregroundStyle(Ink.secondary)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .trailing) {
                    Text(daily ? "60 min" : "\(Int(top / 3600))h")
                    Spacer()
                    Text(daily ? "30" : "\(Int(top / 7200))h")
                    Spacer()
                    Text("0")
                }.font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.tertiary).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    .frame(height: Self.height + 13).offset(y: -6.5)
                VStack(spacing: 8) {
                    ZStack(alignment: .bottom) {
                        VStack(spacing: 0) {
                            Ink.line.frame(height: 1)
                            Spacer()
                            Ink.line.frame(height: 1)
                            Spacer()
                            Ink.primary.opacity(0.22).frame(height: 1)
                        }
                        if !daily { target(goal / top) }
                        HStack(alignment: .bottom, spacing: 0) {
                            ForEach(buckets) { bucket in
                                stack(bucket, top: top).opacity(hovered == nil || hovered == bucket.id ? 1 : 0.4)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                                    .contentShape(Rectangle())
                                    .onHover { inside in
                                        if inside { hovered = bucket.id } else if hovered == bucket.id { hovered = nil }
                                    }
                                    .overlay(alignment: bucket.id * 2 > (buckets.last?.id ?? 0) + (buckets.first?.id ?? 0) ? .topTrailing : .topLeading) {
                                        if hovered == bucket.id, bucket.report.active > 0 { card(bucket, daily: daily) }
                                    }
                                    .zIndex(hovered == bucket.id ? 1 : 0)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel(label(bucket, daily: daily))
                                    .accessibilityValue("Focus \(Fmt.duration(bucket.report.focused)), other \(Fmt.duration(bucket.report.other)), distractions \(Fmt.duration(bucket.report.distracted))")
                            }
                        }
                    }.frame(height: Self.height)
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(buckets) { bucket in
                            VStack(spacing: 2) {
                                Text(Fmt.date(bucket.start, daily ? "HH:mm" : "EEE d")).foregroundStyle(Ink.secondary)
                                if !daily, bucket.report.active > 0 {
                                    Text(Fmt.duration(bucket.report.active)).fontWeight(.medium)
                                }
                            }.font(.system(size: 11)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
                        }
                    }.accessibilityHidden(true)
                }
            }
        }.zIndex(1)
    }

    private func target(_ fraction: Double) -> some View {
        GeometryReader { proxy in
            Self.dashes(from: CGPoint(x: 0, y: proxy.size.height * (1 - fraction)), width: proxy.size.width)
        }.allowsHitTesting(false)
    }

    private static func dashes(from start: CGPoint, width: CGFloat) -> some View {
        Path { path in
            path.move(to: start)
            path.addLine(to: CGPoint(x: start.x + width, y: start.y))
        }.stroke(Ink.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
    }

    /// Only the top of the stack is rounded. Two points of surface separate the parts.
    private func stack(_ bucket: Bucket, top: TimeInterval) -> some View {
        let parts = [(bucket.report.distracted, Ink.distraction), (bucket.report.other, Ink.neutral), (bucket.report.focused, Ink.focus)]
            .map { (height: Self.height * $0.0 / top, color: $0.1) }.filter { $0.height >= 0.5 }
        return VStack(spacing: 2) {
            ForEach(parts.indices, id: \.self) { index in
                let radius: CGFloat = index == 0 ? min(4, parts[index].height / 2) : 0
                UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius).fill(parts[index].color)
                    .frame(height: max(1, parts[index].height - (index == parts.count - 1 ? 0 : 2)))
            }
        }.frame(width: 24)
    }

    private func label(_ bucket: Bucket, daily: Bool) -> String {
        daily ? Fmt.clock(bucket.start) + " – " + Fmt.clock(bucket.start + 3600) : Fmt.date(bucket.start, "EEEE, MMMM d")
    }

    private func card(_ bucket: Bucket, daily: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return VStack(alignment: .leading, spacing: 5) {
            Text(label(bucket, daily: daily)).font(.system(size: 12, weight: .semibold))
            Text(Fmt.duration(bucket.report.active) + " active").foregroundStyle(Ink.secondary)
            ForEach([(ActivityCategory.Kind.focus, bucket.report.focused), (.neutral, bucket.report.other), (.distraction, bucket.report.distracted)]
                .filter { $0.1 > 0 }, id: \.0) { kind, seconds in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(kind.color).frame(width: 8, height: 8)
                    Text(kind.label)
                    Spacer(minLength: 14)
                    Text(Fmt.duration(seconds)).foregroundStyle(Ink.secondary)
                }
            }
        }
        .font(.system(size: 11)).monospacedDigit().padding(.horizontal, 11).padding(.vertical, 9).fixedSize()
        .background(Ink.paper, in: shape).overlay(shape.strokeBorder(Ink.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .fixedSize().allowsHitTesting(false)
    }
}
