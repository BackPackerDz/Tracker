import SwiftUI
import TrackerCore

struct Dashboard: View {
    let model: TrackerModel
    var toggleExample: () -> Void
    @State private var showSettings = false
    @State private var page = 0

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let message = model.failure ?? model.warning {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).padding(.top, 10)
            }
            if let event = model.finished {
                HStack {
                    Text(event == .focus ? "Session complete. Take a break." : "Break complete.")
                    Spacer()
                    Button(event == .focus ? "Start break" : "New session") {
                        model.startSession(event == .focus ? .rest : .focus)
                    }
                    Button("Close") { model.finished = nil }
                }.padding(.vertical,10).padding(.horizontal,30).background(Ink.rail)
            } else if let hint = model.suggestion {
                HStack {
                    Label(hint.message, systemImage: hint == .rest ? "cup.and.saucer" : "scope")
                    Spacer()
                    if hint == .rest {
                        Button("Take a break") { model.startSession(.rest) }
                    } else if model.session == nil {
                        Button("Start focus") { model.suggestion = nil; model.startSession(.focus) }
                    }
                    Button("Dismiss") { model.suggestion = nil }
                }.padding(.vertical,10).padding(.horizontal,30).background(Ink.rail)
            }
            if model.showsWelcome {
                welcome
            } else {
                content
            }
        }
        .background(Ink.paper.ignoresSafeArea())
        .tint(Ink.accent)
        .frame(minWidth: 910,minHeight: 640)
        .sheet(isPresented: $showSettings) { PreferencesView(model: model, page: page) }
        .onReceive(NotificationCenter.default.publisher(for: .trackerSettings)) { _ in settings(0) }
    }

    private func settings(_ number: Int) {
        guard !model.sample else { return }
        page = number
        showSettings = true
    }

    private var header: some View {
        HStack(spacing: 14) {
            Label("Tracker",systemImage: "waveform").font(.system(size: 16,weight: .bold))
            if model.sample {
                Text("Sample data").foregroundStyle(Ink.secondary)
                Spacer()
                Button("Exit demo",action: toggleExample).buttonStyle(TrackerButton())
            } else {
                Divider().frame(height: 16)
                Circle().fill(model.running && !model.idle ? Ink.accent : Ink.empty).frame(width: 8,height: 8)
                Text(model.status).foregroundStyle(Ink.secondary).padding(.leading,-8)
                Spacer()
                Button { model.showWidgetHere() } label: {
                    Label("Widget", systemImage: "rectangle.on.rectangle")
                }.buttonStyle(.borderless).help("Show widget here · ⇧⌘K")
                if let kind = model.session {
                    Button { model.cancelSession() } label: {
                        Label("\(kind.rawValue)  \(model.countdown)", systemImage: "stop.circle").monospacedDigit()
                    }.buttonStyle(TrackerButton()).help("Stop timer")
                } else {
                    Menu {
                        Button("Focus · \(model.preferences.focusMinutes) min") { model.startSession(.focus) }
                        Button("Break · \(model.preferences.breakMinutes) min") { model.startSession(.rest) }
                        Divider()
                        Button("Timer settings…") { settings(0) }
                    } label: { Label("Timer",systemImage: "timer") }
                    .menuStyle(.borderlessButton).fixedSize()
                }
                if !model.showsWelcome {
                    TrackingToggle(model: model)
                }
                Button { settings(0) } label: { Image(systemName:"gearshape").font(.system(size: 16)) }
                    .buttonStyle(.plain).help("Settings").accessibilityLabel("Settings")
            }
        }
        .padding(.leading,84).padding(.trailing,24).frame(height: 58)
        .background(Ink.rail)
    }

    private var welcome: some View {
        VStack(spacing: 0) {
            Spacer()
            HStack(alignment: .center, spacing: 7) {
                ForEach(Array([28,52,76,47,29].enumerated()),id: \.offset) { index,height in
                    Capsule().fill(Ink.accent.opacity(1 - Double(index)*0.11)).frame(width: 12,height: CGFloat(height))
                }
            }.frame(height: 95)
            Text("Welcome to Tracker").font(.system(size: 32,weight: .semibold, design: .serif)).padding(.top,15)
            Text("Start tracking, then switch to another app. Your timeline fills in as you work and pauses when you step away.")
                .font(.system(size: 16)).foregroundStyle(Ink.secondary).multilineTextAlignment(.center)
                .frame(width: 450).lineSpacing(4).padding(.top,10)
            HStack(spacing: 12) {
                TrackingToggle(model: model)
                Button("Explore demo",action: toggleExample).buttonStyle(TrackerButton()).disabled(model.session != nil)
            }.padding(.top,26)
            Text("The demo uses sample data. Website and calendar access are optional.")
                .font(.callout).foregroundStyle(Ink.secondary).padding(.top,15)
            Spacer()
            Label("Stored on this Mac   ·   No account   ·   No screenshots",systemImage: "lock")
                .font(.callout).foregroundStyle(Ink.secondary).padding(.bottom,28)
        }.frame(maxWidth:.infinity)
    }

    private var content: some View {
        VStack(alignment: .leading,spacing: 0) {
            HStack(spacing: 14) {
                Text(Fmt.heading(model)).font(.system(size: 25,weight: .semibold, design: .serif)).tracking(-0.4)
                HStack(spacing: 8) {
                    Button { model.step(-1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Previous period")
                    Button { model.step(1) } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel("Next period").disabled(!model.canAdvance)
                }.buttonStyle(.borderless).font(.system(size: 14,weight:.medium))
                if !model.isToday { Button("Today") { model.navigate(to: Date()) } }
                Spacer()
                Picker("View", selection: Binding(get: { model.showInsights }, set: { model.showInsights = $0 })) {
                    Text("Activity log").tag(false)
                    Text("Insights").tag(true)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                Divider().frame(height: 16)
                Picker("Period",selection: Binding(get:{model.period},set:model.changePeriod)) {
                    ForEach(Period.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            if model.blocks.isEmpty {
                ContentUnavailableView {
                    Label(model.isToday && model.enabled ? "Tracking" : "No activity", systemImage: "waveform.path")
                } description: {
                    Text(model.isToday && model.enabled
                         ? "Use another app for a few seconds. Tracker ignores its own window."
                         : "No activity recorded for this period.")
                } actions: {
                    if !model.isToday { Button("Today") { model.navigate(to: Date()) } }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if model.showInsights {
                InsightsView(model: model).padding(.top, 18)
            } else {
                if model.selection.isEmpty { metrics.padding(.top,20).padding(.bottom,12) }
                else { SelectionBar(model: model).padding(.top,20).padding(.bottom,12) }
                if model.period == .day { DayTimeline(model:model) }
                else { WeekTimeline(model:model) }
                Divider().padding(.vertical,20)
                GeometryReader { area in
                    HStack(alignment:.top,spacing: 24) {
                        Breakdown(model: model) { settings(1) }.frame(width:area.size.width * 0.45)
                        Divider()
                        ActivityLog(model:model)
                    }
                }
            }
        }.padding(.horizontal,32).padding(.vertical,23)
    }

    private var metrics: some View {
        let total = Summary(model.blocks)
        return HStack(alignment:.bottom,spacing: 45) {
            metric("Active time",Fmt.duration(total.active))
            metric("Unassigned",Fmt.duration(total.unassigned))
            metric("Apps and sites",String(total.sources.count))
            Spacer()
            if model.period == .day {
                Label("Drag to select multiple blocks", systemImage: "arrow.left.and.right")
                    .foregroundStyle(Ink.secondary).font(.callout)
                    .help("Hatched areas include breaks and untracked time.")
            }
        }
    }

    private func metric(_ label: String,_ text: String) -> some View {
        VStack(alignment:.leading,spacing: 4) {
            Text(label).foregroundStyle(Ink.secondary)
            Text(text).font(.system(size:27,weight:.semibold)).tracking(-0.8).monospacedDigit()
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

extension Notification.Name {
    static let trackerSettings = Notification.Name("TrackerSettings")
}
