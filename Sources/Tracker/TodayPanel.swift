import SwiftUI
import TrackerCore

/// Today at a glance from the menu bar, whatever the dashboard shows.
struct TodayPanel: View {
    let model: TrackerModel
    let openDashboard: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.leading, 18).padding(.trailing, 12).frame(height: 50)
            Ink.line.frame(height: 1)
            if model.showingDemo {
                Text("Exit the demo to see your day.").foregroundStyle(Ink.secondary)
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                if let message = model.failure ?? model.storageWarning ?? model.warning {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 12)).foregroundStyle(Ink.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18).padding(.top, 12)
                }
                today.padding(18)
            }
            Ink.line.frame(height: 1)
            footer.padding(.horizontal, 8).frame(height: 44)
        }
        .font(.system(size: 13)).foregroundStyle(Ink.primary).tint(Ink.accent)
        .frame(width: 348).fixedSize(horizontal: false, vertical: true)
        .background(Ink.paper.ignoresSafeArea())
    }

    private var header: some View {
        HStack(spacing: 8) {
            BrandMark(height: 16)
            Text("Tracker").font(.system(size: 14, weight: .semibold))
            Spacer()
            if model.showingDemo {
                Text("Demo").foregroundStyle(Ink.secondary).padding(.trailing, 6)
            } else {
                StatusDot(model: model)
                Text(model.status).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.secondary)
                if model.enabled {
                    Button { model.toggleTracking() } label: { Label("Pause tracking", systemImage: "pause.fill") }
                        .buttonStyle(IconButton()).help("Pause tracking")
                } else {
                    Button { model.toggleTracking() } label: { Label("Start", systemImage: "play.fill") }
                        .buttonStyle(TrackerButton(filled: true)).disabled(!model.ready)
                        .help("Start tracking").accessibilityLabel("Start tracking").padding(.leading, 4)
                }
            }
        }
    }

    private var today: some View {
        let categories = CategoryIndex(model.categories)
        let report = Productivity(model.todayBlocks, categories: categories)
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Active today").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.secondary)
                    DurationText(seconds: report.active, size: 38)
                }
                Spacer()
                ScoreRing(score: report.score, size: 62)
                    .help("Focus score out of 100, available after 15 active minutes.")
            }
            goals(report)
            if report.active > 0 {
                wave(categories)
                HStack(spacing: 0) {
                    ForEach([(ActivityCategory.Kind.focus, report.focused), (.neutral, report.other), (.distraction, report.distracted)], id: \.0) { kind, seconds in
                        KindFigure(kind: kind, seconds: seconds, size: 18).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                ranking(report)
            } else {
                Text(model.enabled ? "Your first activities will appear here." : "Start tracking to measure your day.")
                    .foregroundStyle(Ink.secondary)
            }
            if !model.meetingCalendar.slots.isEmpty { meeting }
            if model.hasNotice { Notices(model: model) }
            TimerControls(model: model, roomy: true)
        }
    }

    private func goals(_ report: Productivity) -> some View {
        let active = Double(model.preferences.activeGoal * 60)
        let left = Double(model.preferences.focusGoal * 60) - report.focused
        return VStack(alignment: .leading, spacing: 8) {
            GoalMeter(report: report, preferences: model.preferences)
            HStack {
                Text(Fmt.share(report.active, of: active) + " of your \(Fmt.goal(model.preferences.activeGoal)) goal")
                Spacer()
                Text(left > 0 ? Fmt.duration(left) + " to focus goal" : "Focus goal reached")
            }.font(.system(size: 12)).foregroundStyle(Ink.secondary).monospacedDigit()
        }
    }

    private func wave(_ categories: CategoryIndex) -> some View {
        let range = TimelineScale(blocks: model.todayBlocks, day: Period.day.interval(for: Date())).interval
        let count = 58
        return VStack(spacing: 7) {
            PulseBars(pulses: Pulse.slices(model.todayBlocks, in: range, count: count, categories: categories),
                      slice: range.duration / Double(count)).frame(height: 38).help(DayTimeline.explanation)
            HStack {
                Text(Fmt.clock(range.start))
                Spacer()
                Text(Fmt.clock(range.end))
            }.font(.system(size: 10)).foregroundStyle(Ink.tertiary).monospacedDigit()
        }
        .padding(.horizontal, 11).padding(.top, 11).padding(.bottom, 8)
        .background(Ink.rail, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func ranking(_ report: Productivity) -> some View {
        let rows = CategoryRow.ranked(report)
        return VStack(spacing: 7) {
            ForEach(rows.prefix(4), id: \.category) { CategoryRow(category: $0.category, seconds: $0.seconds, peak: rows[0].seconds) }
        }
    }

    private var meeting: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let event = model.todayMeetings.currentOrNext(at: context.date) {
                let live = event.start <= context.date
                Label(live ? "Scheduled meeting until \(Fmt.clock(event.end))" : "Next meeting at \(Fmt.clock(event.start))",
                      systemImage: "calendar")
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 2) {
            link("Open Tracker", "macwindow", action: openDashboard)
            if !model.showingDemo {
                link("Insights", "chart.bar.xaxis") {
                    model.changePeriod(.day)
                    model.navigate(to: Date())
                    model.showInsights = true
                    openDashboard()
                }
            }
            Spacer()
            Button { NSApp.terminate(nil) } label: { Label("Quit Tracker", systemImage: "power") }
                .buttonStyle(IconButton()).help("Quit Tracker")
        }
    }

    private func link(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.secondary)
                .padding(.horizontal, 10).frame(height: 28)
        }.buttonStyle(RowButton())
    }
}
