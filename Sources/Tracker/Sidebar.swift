import SwiftUI
import TrackerCore

struct Sidebar: View {
    let model: TrackerModel
    let settings: (Int) -> Void
    let toggleExample: () -> Void
    @State private var creating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                BrandMark(height: 18)
                Text("Tracker").font(.system(size: 15, weight: .semibold))
            }.padding(.leading, 10).padding(.top, 52).padding(.bottom, 16)
            SidebarItem(title: "Activity", symbol: "waveform", chosen: !model.showInsights) { model.showInsights = false }
                .help("Activity · ⌘1")
            SidebarItem(title: "Insights", symbol: "chart.bar.xaxis", chosen: model.showInsights) { model.showInsights = true }
                .help("Insights · ⌘2")
            HStack {
                Text("Projects").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.secondary)
                Spacer()
                Button { creating = true } label: { Label("New project", systemImage: "plus") }
                    .buttonStyle(IconButton(size: 24)).help("New project")
            }.padding(.leading, 10).padding(.trailing, 4).padding(.top, 18).padding(.bottom, 3)
            ScrollView { projects }.scrollBounceBehavior(.basedOnSize)
            footer.padding(.top, 10)
        }
        .padding(.horizontal, 10).padding(.bottom, 10).frame(width: 220).background(Ink.rail)
        .modifier(NewProject(isPresented: $creating, action: "Create") { _ = model.addProject($0) })
    }

    private var projects: some View {
        let totals = Summary(model.blocks).projects
        let known = model.preferences.projects
        let names = known + totals.keys.filter { !$0.isEmpty && !known.contains($0) }.sorted()
        return LazyVStack(alignment: .leading, spacing: 1) {
            if names.isEmpty {
                Text("Add a project to see where your time goes.").font(.system(size: 12)).foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 10).padding(.top, 2)
            }
            ForEach(names, id: \.self) { project($0, seconds: totals[$0] ?? 0) }
            if !names.isEmpty, let seconds = totals[""] { project("", seconds: seconds) }
        }
    }

    private func project(_ name: String, seconds: TimeInterval) -> some View {
        let chosen = model.byProject && model.filter == name
        return Button {
            model.show(only: name, byProject: true)
            if model.filter != nil { model.showInsights = false }
        } label: {
            HStack(spacing: 8) {
                ProjectSwatch(name: name, model: model).frame(width: 18)
                Text(Ink.label(name)).font(.system(size: 13)).lineLimit(1)
                    .foregroundStyle(name.isEmpty ? Ink.secondary : Ink.primary)
                Spacer(minLength: 0)
                Text(seconds > 0 ? Fmt.duration(seconds) : "—").font(.system(size: 12)).monospacedDigit()
                    .foregroundStyle(seconds > 0 ? Ink.secondary : Ink.tertiary).fixedSize()
            }.padding(.horizontal, 10).frame(height: 29)
        }.buttonStyle(RowButton(selected: chosen)).accessibilityAddTraits(chosen ? .isSelected : [])
    }

    @ViewBuilder private var footer: some View {
        if model.sample {
            VStack(alignment: .leading, spacing: 9) {
                Text("You’re viewing sample data.").font(.system(size: 12)).foregroundStyle(Ink.secondary)
                Button(action: toggleExample) { Text("Exit demo").frame(maxWidth: .infinity) }.buttonStyle(TrackerButton())
            }.padding(6)
        } else {
            VStack(spacing: 10) {
                TimerControls(model: model, settings: settings)
                Ink.line.frame(height: 1)
                HStack(spacing: 2) {
                    StatusDot(model: model).padding(.leading, 6)
                    Text(model.status).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                        .padding(.leading, 5)
                    Spacer(minLength: 2)
                    Button { model.toggleTracking() } label: {
                        Label(model.enabled ? "Pause tracking" : "Start tracking", systemImage: model.enabled ? "pause.fill" : "play.fill")
                    }.disabled(!model.ready).help((model.enabled ? "Pause tracking" : "Start tracking") + " · ⇧⌘T")
                    Button { model.showWidgetHere() } label: { Label("Show widget here", systemImage: "pip.enter") }
                        .help("Show widget here · ⇧⌘K")
                    Button { settings(0) } label: { Label("Settings", systemImage: "gearshape") }.help("Settings · ⌘,")
                }.buttonStyle(IconButton(size: 26))
            }
        }
    }
}

struct SidebarItem: View {
    let title: String
    let symbol: String
    let chosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium)).frame(width: 18)
                    .foregroundStyle(chosen ? Ink.accent : Ink.secondary)
                Text(title).font(.system(size: 13, weight: .medium))
                Spacer()
            }.padding(.horizontal, 10).frame(height: 31)
        }.buttonStyle(RowButton(selected: chosen)).accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

struct ProjectSwatch: View {
    let name: String
    let model: TrackerModel
    var size: CGFloat = 10

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        if name.isEmpty { shape.strokeBorder(Ink.empty, lineWidth: 1.5).frame(width: size, height: size) }
        else { shape.fill(Ink.project(name, model)).frame(width: size, height: size) }
    }
}

struct StatusDot: View {
    let model: TrackerModel
    var body: some View {
        let live = model.running && !model.idle
        Circle().fill(live ? Ink.focus : Ink.empty).frame(width: 7, height: 7)
            .background(Circle().fill(Ink.focus.opacity(live ? 0.25 : 0)).frame(width: 13, height: 13))
            .frame(width: 13, height: 13).accessibilityHidden(true)
    }
}

/// Start a focus session or a break, then follow it here.
struct TimerControls: View {
    let model: TrackerModel
    var settings: ((Int) -> Void)?
    /// The menu panel has room to name both timers.
    var roomy = false

    var body: some View {
        if let session = model.session {
            let minutes = session == .focus ? model.preferences.focusMinutes : model.preferences.breakMinutes
            HStack(spacing: 11) {
                ZStack {
                    Circle().stroke(Ink.track, lineWidth: 3.5)
                    Circle().trim(from: 0, to: DailyGoal(seconds: Double(model.remaining), target: minutes).fraction)
                        .stroke(Ink.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round)).rotationEffect(.degrees(-90))
                    Image(systemName: session == .focus ? "scope" : "cup.and.saucer").font(.system(size: 12, weight: .medium))
                }.frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.countdown).font(.system(size: 17, weight: .semibold)).monospacedDigit()
                    Text(model.focusIssueID ?? session.rawValue).font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(1)
                }.accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Button { model.cancelSession() } label: { Label("Stop timer", systemImage: "stop.fill") }
                    .buttonStyle(IconButton()).help("Stop timer")
            }.padding(9).background(Ink.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        } else {
            HStack(spacing: roomy ? 9 : 7) {
                start(.focus, "scope", model.preferences.focusMinutes).frame(maxWidth: .infinity)
                start(.rest, "cup.and.saucer", model.preferences.breakMinutes)
            }.contextMenu {
                if let settings { Button("Timer settings…") { settings(0) } }
            }
        }
    }

    /// Focus is the main action. A break can do with its icon.
    private func start(_ kind: Session, _ symbol: String, _ minutes: Int) -> some View {
        let hint = kind == .focus ? "Focus for \(minutes) minutes" : "Take a \(minutes) minute break"
        return Button { model.startSession(kind) } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.accent)
                if roomy || kind == .focus {
                    Text(kind.rawValue)
                    Spacer(minLength: 0)
                    Text("\(minutes) min").foregroundStyle(Ink.secondary).monospacedDigit()
                }
            }
        }.buttonStyle(TrackerButton()).help(hint).accessibilityLabel(hint)
    }
}

/// Ask for a name, then hand it over. Shared by every place that can create a project.
struct NewProject: ViewModifier {
    @Binding var isPresented: Bool
    var action = "Create and assign"
    let create: (String) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content.alert("New project", isPresented: $isPresented) {
            TextField("Project name", text: $name)
            Button("Cancel", role: .cancel) { name = "" }
            Button(action) { create(name); name = "" }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}
