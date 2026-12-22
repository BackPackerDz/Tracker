import SwiftUI
import TrackerCore

/// Apps and sites by total time. The color says what kind of time it was.
struct Breakdown: View {
    let model: TrackerModel
    let categories: CategoryIndex
    var showRules: () -> Void

    var body: some View {
        // A project narrows this list. A chosen source stays in place, highlighted.
        let blocks = model.byProject ? model.visible : model.blocks
        let sources = SourceTotal.ranked(blocks)
        let peak = max(1, sources.first?.seconds ?? 0)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Apps and sites").sectionTitle()
                Text(String(sources.count)).font(.system(size: 12)).foregroundStyle(Ink.tertiary).monospacedDigit()
                Spacer()
                if !model.sample {
                    Button(action: showRules) { Label("Manage rules", systemImage: "slider.horizontal.3") }
                        .buttonStyle(IconButton()).help("Manage rules")
                }
            }.frame(height: 28).padding(.leading, 8)
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(sources) { row($0, peak: peak) }
                }.padding(.bottom, model.selection.isEmpty ? 14 : 84)
            }
        }
    }

    private func row(_ source: SourceTotal, peak: TimeInterval) -> some View {
        let category = categories[source.activity]
        let chosen = !model.byProject && model.filter == source.id
        return Button { model.show(only: source.id, byProject: false) } label: {
            HStack(spacing: 10) {
                AppGlyph(activity: source.activity, kind: category.kind, size: 24)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(source.id).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(Fmt.duration(source.seconds)).font(.system(size: 13, weight: .medium)).monospacedDigit().fixedSize()
                    }
                    HStack(spacing: 8) {
                        ShareBar(fraction: source.seconds / peak, color: category.kind.color, height: 4)
                        Text(category.label).font(.system(size: 11)).foregroundStyle(Ink.secondary)
                            .frame(width: 88, alignment: .trailing)
                    }
                }
            }.padding(.horizontal, 8).frame(height: 44)
        }
        .buttonStyle(RowButton(selected: chosen))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityLabel("\(source.id), \(Fmt.duration(source.seconds)), \(category.label), \(visits(source.visits))")
        .help("\(visits(source.visits)). Click to show only this activity. Right-click to change its category.")
        .contextMenu {
            CategoryPicker(model: model, activity: source.activity).pickerStyle(.menu)
            Divider()
            Button("Select \(visits(source.visits))") { model.select(source.ids) }
        }
    }

    private func visits(_ count: Int) -> String { count == 1 ? "1 visit" : "\(count) visits" }
}

/// Hundreds of visits read as a handful of sessions. The raw entries stay one click away.
struct ActivityLog: View {
    let model: TrackerModel
    let categories: CategoryIndex
    @State private var raw = false
    @State private var expanded = Set<Int64>()

    /// Assigned time groups by project. The rest groups by the kind of work it was.
    struct Topic: Hashable {
        var project: String
        var category: ActivityCategory?
    }

    private struct Day: Identifiable {
        let id: Date
        var sessions: [Stretch<Topic>]
    }

    private var days: [Day] {
        let sessions = Stretch.group(model.visible, gap: 300, minimum: 240) { block in
            Topic(project: block.activity.project, category: block.activity.project.isEmpty ? categories[block.activity] : nil)
        }
        var days: [Day] = []
        for session in sessions.reversed() {
            let date = Calendar.current.startOfDay(for: session.start)
            if days.last?.id == date { days[days.count - 1].sessions.append(session) }
            else { days.append(Day(id: date, sessions: [session])) }
        }
        return days
    }

    var body: some View {
        let days = raw ? [] : days
        let selection = Set(model.selection)
        let count = raw ? model.visible.count : days.reduce(0) { $0 + $1.sessions.count }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Segments(title: "Detail", options: [(false, "Sessions"), (true, "All entries")], selection: $raw)
                Text(String(count)).font(.system(size: 12)).foregroundStyle(Ink.tertiary).monospacedDigit()
                Spacer()
            }.frame(height: 28)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        if raw {
                            ForEach(model.visible.reversed()) { entry($0, selected: selection.contains($0.id)).id($0.id) }
                        } else {
                            ForEach(days) { day in
                                if model.period == .week { header(day) }
                                ForEach(day.sessions) { session($0, selection: selection) }
                            }
                        }
                    }.padding(.bottom, model.selection.isEmpty ? 14 : 84)
                }
                .onChange(of: model.selection) { _, ids in
                    guard let id = ids.first else { return }
                    let target = raw ? id : days.lazy.flatMap(\.sessions).first { $0.blocks.contains { $0.id == id } }?.id
                    // Without an anchor, a row that is already visible stays where it is.
                    if let target { withAnimation(.easeOut(duration: 0.2)) { reader.scrollTo(target) } }
                }
            }
        }
    }

    private func header(_ day: Day) -> some View {
        HStack {
            Text(Fmt.date(day.id, "EEEE, MMMM d"))
            Spacer()
            Text(Fmt.duration(day.sessions.reduce(0) { $0 + $1.seconds })).monospacedDigit()
        }.font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.secondary)
            .padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 5).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func session(_ session: Stretch<Topic>, selection: Set<Int64>) -> some View {
        let sources = SourceTotal.ranked(session.blocks)
        let ids = session.blocks.map(\.id)
        let open = expanded.contains(session.id)
        let chosen = !selection.isEmpty && ids.allSatisfy(selection.contains)
        Button { model.select(ids, extending: NSEvent.modifierFlags.contains(.command)) } label: {
            HStack(spacing: 11) {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(Fmt.clock(session.start)).foregroundStyle(Ink.primary)
                    Text(Fmt.clock(session.end)).foregroundStyle(Ink.tertiary)
                }.font(.system(size: 12)).monospacedDigit().frame(width: 36)
                RoundedRectangle(cornerRadius: 1.5).fill(session.key.category?.kind.color ?? Ink.project(session.key.project, model))
                    .frame(width: 3, height: 32)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(session.key.category?.label ?? session.key.project).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        if session.key.category != nil, !model.preferences.projects.isEmpty {
                            Text("Unassigned").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.secondary)
                                .padding(.horizontal, 6).padding(.vertical, 1).overlay(Capsule().strokeBorder(Ink.empty)).fixedSize()
                        }
                    }
                    HStack(spacing: 5) {
                        Text(sources.prefix(3).map(\.id).joined(separator: ", ")).lineLimit(1)
                        if sources.count > 3 { Text("+\(sources.count - 3)").foregroundStyle(Ink.tertiary).fixedSize() }
                    }.font(.system(size: 12)).foregroundStyle(Ink.secondary)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 7) {
                    Text(Fmt.duration(session.seconds)).font(.system(size: 13, weight: .medium)).monospacedDigit().fixedSize()
                    KindBar(Productivity(session.blocks, categories: categories)).frame(width: 58)
                }
                Color.clear.frame(width: 22)
            }.padding(.horizontal, 8).frame(height: 48)
        }
        .buttonStyle(RowButton(selected: chosen)).accessibilityAddTraits(chosen ? .isSelected : [])
        .overlay(alignment: .trailing) {
            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    if open { expanded.remove(session.id) } else { expanded.insert(session.id) }
                }
            } label: {
                Label(open ? "Hide apps and sites" : "Show apps and sites", systemImage: "chevron.right")
                    .rotationEffect(.degrees(open ? 90 : 0))
            }.buttonStyle(IconButton(size: 24)).padding(.trailing, 6)
        }
        .contextMenu { ProjectMenu(model: model) { model.assign(ids, to: $0) } }
        .id(session.id)
        if open {
            VStack(spacing: 1) {
                ForEach(sources) { source in
                    let chosen = !selection.isEmpty && source.ids.allSatisfy(selection.contains)
                    Button { model.select(source.ids, extending: NSEvent.modifierFlags.contains(.command)) } label: {
                        HStack(spacing: 9) {
                            AppGlyph(activity: source.activity, kind: categories[source.activity].kind, size: 18)
                            Text(source.id).lineLimit(1).truncationMode(.middle)
                            if source.visits > 1 { Text("×\(source.visits)").foregroundStyle(Ink.tertiary).monospacedDigit() }
                            Spacer(minLength: 4)
                            Text(Fmt.duration(source.seconds)).foregroundStyle(Ink.secondary).monospacedDigit()
                        }.font(.system(size: 12)).padding(.horizontal, 8).frame(height: 28)
                    }.buttonStyle(RowButton(selected: chosen))
                }
            }.padding(.leading, 60).padding(.trailing, 33).padding(.bottom, 6)
        }
    }

    private func entry(_ block: Block, selected: Bool) -> some View {
        Button { model.select([block.id], extending: NSEvent.modifierFlags.contains(.command)) } label: {
            HStack(spacing: 10) {
                Text(Fmt.clock(block.start, seconds: block.seconds < 60, weekday: model.period == .week))
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.secondary)
                    .frame(width: model.period == .week ? 82 : 54, alignment: .leading)
                AppGlyph(activity: block.activity, kind: categories[block.activity].kind, size: 18)
                Text(block.activity.source).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                if let issue = block.activity.issueID {
                    Text(issue).font(.system(size: 11)).foregroundStyle(Ink.secondary).monospacedDigit()
                }
                Spacer(minLength: 4)
                Text(Fmt.duration(block.seconds)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.secondary)
                if !model.preferences.projects.isEmpty { ProjectSwatch(name: block.activity.project, model: model, size: 9) }
            }.padding(.horizontal, 8).frame(height: 30)
        }
        .buttonStyle(RowButton(selected: selected)).accessibilityAddTraits(selected ? .isSelected : [])
        .help("\(Fmt.span(block)) · \(Ink.label(block.activity.project))")
        .contextMenu { ProjectMenu(model: model) { model.assign(block.id, to: $0) } }
    }
}

/// The projects an activity can move to.
struct ProjectMenu: View {
    let model: TrackerModel
    let assign: (String) -> Void

    var body: some View {
        ForEach(model.preferences.projects, id: \.self) { name in Button(name) { assign(name) } }
        if !model.preferences.projects.isEmpty { Divider() }
        Button("Unassigned") { assign("") }
    }
}
