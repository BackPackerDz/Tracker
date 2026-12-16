import SwiftUI
import TrackerCore

struct TodayPanel: View {
    let model: TrackerModel
    let openDashboard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.horizontal, 18).frame(height: 51)
            Divider()
            if model.showingDemo {
                Text("Close the demo to see your day.")
                    .foregroundStyle(Ink.secondary).padding(18)
            } else {
                let report = model.todayReport
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Active time today").foregroundStyle(Ink.secondary)
                            Text(Fmt.duration(report.active))
                                .font(.system(size: 35, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        Spacer()
                        score(report)
                    }
                    HStack(spacing: 0) {
                        metric("Focus", report.focused)
                        Divider().frame(height: 28)
                        metric("Deep work", report.deepWork)
                        Divider().frame(height: 28)
                        metric("Distractions", report.distracted)
                    }.padding(.vertical, 11)
                        .background(Ink.rail, in: RoundedRectangle(cornerRadius: 12))
                    GoalProgress(report: report, preferences: model.preferences)
                    if !model.meetingCalendar.slots.isEmpty {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            if let event = model.todayMeetings.currentOrNext(at: context.date) {
                                let live = event.start <= context.date
                                Label(live ? "Scheduled meeting until \(Fmt.clock(event.end))" : "Next meeting at \(Fmt.clock(event.start))",
                                      systemImage: "calendar").font(.callout)
                            }
                        }
                    }
                    if report.active > 0 {
                        breakdown(report)
                    } else {
                        Text(model.enabled ? "Your first activities will appear here." : "Start tracking to measure your day.")
                            .foregroundStyle(Ink.secondary).font(.callout)
                    }
                    if let message = model.failure ?? model.warning {
                        Label(message, systemImage: "exclamationmark.triangle").font(.callout)
                    } else if let reminder = model.suggestion {
                        HStack {
                            Text(reminder.message).font(.callout)
                            Spacer()
                            Button("Dismiss") { model.suggestion = nil }.buttonStyle(.borderless)
                        }
                    }
                    timerControls
                }.padding(18)
            }
            Divider()
            HStack(spacing: 16) {
                Button(action: openDashboard) {
                    Label("Open Tracker", systemImage: "macwindow")
                }
                if !model.showingDemo {
                    Button {
                        model.changePeriod(.day)
                        model.navigate(to: Date())
                        model.showInsights = true
                        openDashboard()
                    } label: { Label("Insights", systemImage: "chart.bar") }
                }
                Spacer()
                Button { NSApp.terminate(nil) } label: {
                    Image(systemName: "power").frame(width: 24, height: 24)
                }.help("Quit Tracker").accessibilityLabel("Quit Tracker")
            }.buttonStyle(.plain).foregroundStyle(Ink.secondary).font(.callout)
                .padding(.horizontal, 18).frame(height: 44)
        }
        .frame(width: 348)
        .fixedSize(horizontal: false, vertical: true)
        .background(Ink.paper.ignoresSafeArea())
        .tint(Ink.accent)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform").foregroundStyle(Ink.accent)
            Text("Tracker").font(.system(size: 15, weight: .semibold))
            Spacer()
            if model.showingDemo {
                Text("Demo").foregroundStyle(Ink.secondary)
            } else {
                Circle().fill(model.running && !model.idle ? Ink.palette[0] : Ink.empty)
                    .frame(width: 7, height: 7)
                Text(model.status).font(.callout).foregroundStyle(Ink.secondary)
                Button { model.toggleTracking() } label: {
                    Image(systemName: model.enabled ? "pause.fill" : "play.fill")
                        .font(.system(size: 11)).frame(width: 26, height: 26)
                        .background(Ink.track, in: Circle())
                }.buttonStyle(.plain).disabled(!model.ready)
                    .accessibilityLabel(model.enabled ? "Pause tracking" : "Start tracking")
                    .help(model.enabled ? "Pause tracking" : "Start tracking")
            }
        }
    }

    private func score(_ report: Productivity) -> some View {
        ZStack {
            Circle().stroke(Ink.track, lineWidth: 5)
            Circle().trim(from: 0, to: CGFloat(report.score ?? 0) / 100)
                .stroke(Ink.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(report.score.map(String.init) ?? "—").font(.system(size: 19, weight: .semibold, design: .rounded))
                Text("Score").foregroundStyle(Ink.secondary).font(.system(size: 10))
            }
        }.frame(width: 59, height: 59).padding(3)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Focus score")
            .accessibilityValue(report.score.map { "\($0) out of 100" } ?? "Available after 15 minutes")
            .help("Focus score out of 100, available after 15 active minutes.")
    }

    private func metric(_ label: String, _ seconds: TimeInterval) -> some View {
        VStack(spacing: 4) {
            Text(label).font(.system(size: 11)).foregroundStyle(Ink.secondary)
            Text(Fmt.duration(seconds)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }

    private func breakdown(_ report: Productivity) -> some View {
        let rows = report.totals.sorted {
            $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value
        }
        let shown = Array(rows.prefix(model.meetingCalendar.slots.isEmpty ? 5 : 4))
        let remaining = rows.dropFirst(shown.count)
        let rest = remaining.reduce(0) { $0 + $1.value }
        return VStack(alignment: .leading, spacing: 9) {
            Text("Breakdown").fontWeight(.semibold)
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    ForEach(shown.indices, id: \.self) { i in
                        Ink.palette[i].frame(width: proxy.size.width * shown[i].value / report.active)
                    }
                    if rest > 0 { Ink.empty }
                }.clipShape(Capsule())
            }.frame(height: 7).accessibilityHidden(true)
            ForEach(shown.indices, id: \.self) { i in
                row(shown[i].key.label, seconds: shown[i].value, color: Ink.palette[i])
            }
            if let next = remaining.first {
                row(remaining.count == 1 ? next.key.label : "+ \(remaining.count) categories", seconds: rest, color: Ink.empty)
            }
        }
    }

    private func row(_ label: String, seconds: TimeInterval, color: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
            Spacer()
            Text(Fmt.duration(seconds)).monospacedDigit().fontWeight(.medium)
        }.accessibilityElement(children: .combine)
    }

    @ViewBuilder private var timerControls: some View {
        if let session = model.session {
            HStack {
                Label("\(session.rawValue) · \(model.countdown)", systemImage: "timer")
                    .monospacedDigit().fontWeight(.medium)
                Spacer()
                Button("Stop timer") { model.cancelSession() }.buttonStyle(TrackerButton())
            }
        } else {
            HStack(spacing: 9) {
                Button { model.startSession(.focus) } label: {
                    Label("Focus · \(model.preferences.focusMinutes) min", systemImage: "scope")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(TrackerButton(filled: true))
                Button { model.startSession(.rest) } label: {
                    Label("Break · \(model.preferences.breakMinutes) min", systemImage: "cup.and.saucer")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(TrackerButton())
            }
        }
    }
}
