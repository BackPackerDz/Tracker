import SwiftUI
import TrackerCore

struct Dashboard: View {
    let model: TrackerModel
    var toggleExample: () -> Void
    private struct SettingsPage: Identifiable { let id: Int }
    @State private var settingsPage: SettingsPage?

    var body: some View {
        Group {
            if model.showsWelcome {
                Welcome(model: model, settings: settings, toggleExample: toggleExample)
            } else {
                HStack(spacing: 0) {
                    Sidebar(model: model, settings: settings, toggleExample: toggleExample)
                    main
                }
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Ink.paper.ignoresSafeArea())
        .foregroundStyle(Ink.primary)
        .tint(Ink.accent)
        .frame(minWidth: 910, minHeight: 640)
        .sheet(item: $settingsPage) { page in PreferencesView(model: model, page: page.id) }
        .onReceive(NotificationCenter.default.publisher(for: .trackerSettings)) { _ in settings(0) }
    }

    private func settings(_ number: Int) {
        guard !model.sample else { return }
        settingsPage = SettingsPage(id: number)
    }

    private var main: some View {
        VStack(spacing: 0) {
            header.frame(height: 30).padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 14)
            if model.hasNotice { Notices(model: model).padding(.horizontal, 22).padding(.bottom, 12) }
            if model.blocks.isEmpty { empty }
            else if model.showInsights { InsightsView(model: model) }
            else { ActivityPage(model: model, settings: settings) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        let heading = Fmt.heading(model)
        return HStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(heading.title).font(.system(size: 24, weight: .semibold)).tracking(-0.5)
                    .accessibilityAddTraits(.isHeader)
                Text(heading.detail).font(.system(size: 13)).foregroundStyle(Ink.secondary)
            }.lineLimit(1)
            Spacer(minLength: 8)
            if !model.isToday, !model.sample { Button("Today") { model.navigate(to: Date()) }.buttonStyle(TrackerButton()) }
            HStack(spacing: 0) {
                Button { model.step(-1) } label: { Label("Previous period", systemImage: "chevron.left") }
                    .help("Previous \(model.period.rawValue.lowercased()) · ⌘[")
                Button { model.step(1) } label: { Label("Next period", systemImage: "chevron.right") }
                    .disabled(!model.canAdvance).help("Next \(model.period.rawValue.lowercased()) · ⌘]")
            }.buttonStyle(IconButton())
            Segments(title: "Period", options: Period.allCases.map { ($0, $0.rawValue) },
                     selection: Binding(get: { model.period }, set: model.changePeriod))
        }
    }

    private var empty: some View {
        let waiting = model.isToday && model.enabled
        return VStack(spacing: 10) {
            BrandMark(height: 44, color: waiting ? Ink.accent : Ink.empty).padding(.bottom, 8)
            Text(waiting ? "Listening for activity" : "No activity").font(.system(size: 17, weight: .semibold))
            Text(waiting ? "Use another app for a few seconds. Tracker ignores its own window." : "Nothing was recorded for this period.")
                .foregroundStyle(Ink.secondary)
            if model.isToday, !model.enabled { TrackingToggle(model: model).padding(.top, 8) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension TrackerModel {
    var hasNotice: Bool { failure != nil || storageWarning != nil || warning != nil || finished != nil || suggestion != nil }
}

/// Problems and suggestions share one quiet strip above the content.
struct Notices: View {
    let model: TrackerModel

    var body: some View {
        VStack(spacing: 8) {
            if let message = model.failure ?? model.storageWarning ?? model.warning {
                strip("exclamationmark.triangle", message) {
                    if model.failure != nil && model.storageInitialized {
                        Button("Retry") { model.retryStorage() }.buttonStyle(TrackerButton(filled: true))
                    }
                }
            }
            if let event = model.finished {
                strip("checkmark.circle", event == .focus ? "Session complete. Take a break." : "Break complete.") {
                    Button(event == .focus ? "Start break" : "New session") { model.startSession(event == .focus ? .rest : .focus) }
                        .buttonStyle(TrackerButton(filled: true))
                    close { model.finished = nil }
                }
            } else if let hint = model.suggestion {
                strip(hint == .rest ? "cup.and.saucer" : "scope", hint.message) {
                    if hint == .rest {
                        Button("Take a break") { model.startSession(.rest) }.buttonStyle(TrackerButton(filled: true))
                    } else if model.session == nil {
                        Button("Start focus") { model.suggestion = nil; model.startSession(.focus) }
                            .buttonStyle(TrackerButton(filled: true))
                    }
                    close { model.suggestion = nil }
                }
            }
        }
    }

    private func close(_ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label("Dismiss", systemImage: "xmark") }.buttonStyle(IconButton()).help("Dismiss")
    }

    /// One line when it fits. The menu panel puts the actions below the message.
    private func strip<Actions: View>(_ symbol: String, _ message: String, @ViewBuilder actions: () -> Actions) -> some View {
        let text = HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Ink.accent).frame(width: 18)
            Text(message).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        let actions = HStack(spacing: 6, content: actions)
        return Group {
            if Actions.self == EmptyView.self { text }
            else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { text; actions }
                    VStack(alignment: .trailing, spacing: 6) { text.padding(.top, 4); actions }
                }
            }
        }
        .font(.system(size: 13)).padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 6).frame(minHeight: 42)
        .background(Ink.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

private struct ActivityPage: View {
    let model: TrackerModel
    let settings: (Int) -> Void

    var body: some View {
        let categories = CategoryIndex(model.categories)
        VStack(spacing: 18) {
            Overview(model: model, report: Productivity(model.visible, categories: categories))
            if model.period == .day { DayTimeline(model: model, categories: categories) }
            else { WeekTimeline(model: model, categories: categories) }
            GeometryReader { area in
                HStack(alignment: .top, spacing: 26) {
                    ActivityLog(model: model, categories: categories)
                    Breakdown(model: model, categories: categories) { settings(1) }.frame(width: area.size.width * 0.39)
                }
            }
        }
        .padding(.horizontal, 22)
        .overlay(alignment: .bottom) {
            if !model.selection.isEmpty {
                SelectionBar(model: model).padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Ink.still ? nil : .snappy(duration: 0.25), value: model.selection.isEmpty)
    }
}

/// The figures of the period, or of the project or source being filtered.
/// The swatches also explain the colors of the timeline below.
private struct Overview: View {
    let model: TrackerModel
    let report: Productivity

    var body: some View {
        HStack(alignment: .bottom, spacing: 22) {
            VStack(alignment: .leading, spacing: 2) {
                title.font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.secondary).frame(height: 20)
                DurationText(seconds: report.active, size: 48)
            }
            if model.filter == nil, model.period == .day { goal.frame(minWidth: 110, maxWidth: 250).padding(.bottom, 7) }
            else { Text(context).font(.system(size: 13)).foregroundStyle(Ink.secondary).lineLimit(2).padding(.bottom, 9) }
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 22) {
                KindFigure(kind: .focus, seconds: report.focused, total: report.active)
                KindFigure(kind: .neutral, seconds: report.other, total: report.active)
                KindFigure(kind: .distraction, seconds: report.distracted, total: report.active)
                if model.filter == nil {
                    ScoreRing(score: report.score, size: 62)
                        .help("Focus score out of 100, available after 15 active minutes. See Insights for details.")
                }
            }
        }
    }

    @ViewBuilder private var title: some View {
        if let filter = model.filter {
            Button { model.filter = nil } label: {
                HStack(spacing: 6) {
                    if model.byProject { ProjectSwatch(name: filter, model: model) }
                    Text(Ink.label(filter)).lineLimit(1)
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.tertiary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("Show all activity")
        } else { Text("Active time") }
    }

    private var context: String {
        if model.filter != nil { return Fmt.share(report.active, of: Summary(model.blocks).active) + " of active time" }
        return Fmt.duration(report.active / Double(max(1, model.blocks.dayCount()))) + " a day on average"
    }

    private var goal: some View {
        let target = Double(model.preferences.activeGoal * 60)
        return VStack(alignment: .leading, spacing: 7) {
            Text(Fmt.share(report.active, of: target) + " of your \(Fmt.goal(model.preferences.activeGoal)) goal")
                .font(.system(size: 12)).foregroundStyle(Ink.secondary).lineLimit(1)
            GoalMeter(report: report, preferences: model.preferences)
        }
    }
}

struct TrackingToggle: View {
    let model: TrackerModel
    var body: some View {
        Button { model.toggleTracking() } label: {
            Label(model.enabled ? "Pause tracking" : "Start tracking", systemImage: model.enabled ? "pause.fill" : "play.fill")
        }.buttonStyle(TrackerButton(filled: !model.enabled)).disabled(!model.ready)
    }
}

/// The first launch. The waveform behind the text is the demo's first day.
private struct Welcome: View {
    let model: TrackerModel
    let settings: (Int) -> Void
    let toggleExample: () -> Void
    @State private var progress = Ink.still ? 1.0 : 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let wave: [Pulse] = {
        let midnight = Calendar.current.startOfDay(for: Date())
        return Pulse.slices(SampleData.day(0, starting: midnight), in: DateInterval(start: midnight + 9 * 3600, duration: 8 * 3600),
                            count: 120, categories: CategoryIndex())
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { settings(0) } label: { Label("Settings", systemImage: "gearshape") }
                    .buttonStyle(IconButton(size: 30)).help("Settings · ⌘,")
            }.padding(14)
            if model.hasNotice { Notices(model: model).frame(maxWidth: 560) }
            Spacer(minLength: 0)
            PulseBars(pulses: Self.wave, slice: 240, thickness: 4, progress: progress)
                .frame(height: 118).padding(.horizontal, 48)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25),
                                             .init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
            Text("See where your day goes").font(.system(size: 34, weight: .semibold)).tracking(-0.9).padding(.top, 34)
            Text("Tracker records the app or site you use and pauses when you step away. Start it, then get on with your work.")
                .font(.system(size: 15)).foregroundStyle(Ink.secondary).multilineTextAlignment(.center)
                .lineSpacing(4).frame(width: 440).padding(.top, 12)
            HStack(spacing: 10) {
                TrackingToggle(model: model)
                Button("Explore the demo", action: toggleExample).buttonStyle(TrackerButton()).disabled(model.session != nil)
            }.padding(.top, 26)
            Spacer(minLength: 0)
            Label("Stored on this Mac. No account and no screenshots.", systemImage: "lock")
                .font(.system(size: 12)).foregroundStyle(Ink.secondary).padding(.bottom, 26)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            guard progress < 1 else { return }
            if reduceMotion { progress = 1 }
            else { withAnimation(.easeOut(duration: 1.4)) { progress = 1 } }
        }
    }
}

extension Notification.Name {
    static let trackerSettings = Notification.Name("TrackerSettings")
}
