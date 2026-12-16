import SwiftUI
import TrackerCore

struct Breakdown: View {
    @Bindable var model: TrackerModel
    var showRules: () -> Void

    var body: some View {
        let totals = Summary(model.blocks)
        let groups = model.byProject ? totals.projects : totals.sources
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Breakdown").font(.system(size: 17, weight: .semibold))
                Spacer()
                Picker("Group by", selection: $model.byProject) {
                    Text("Projects").tag(true)
                    Text("Apps and sites").tag(false)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(groups.keys.sorted { a,b in
                        groups[a] == groups[b] ? a < b : groups[a]! > groups[b]!
                    }, id: \.self) { name in
                        let duration = groups[name] ?? 0
                        let fill = Ink.group(name, model: model)
                        let fraction = duration / max(1, totals.active)
                        Button {
                            model.filter = model.filter == name ? nil : name
                            model.selectedID = nil
                        } label: {
                            VStack(spacing: 9) {
                                HStack(spacing: 9) {
                                    RoundedRectangle(cornerRadius: 3).fill(fill).frame(width: 10, height: 10)
                                    Text(Ink.label(name)).fontWeight(.medium).lineLimit(1)
                                    Spacer()
                                    Text(Fmt.duration(duration)).fontWeight(.medium).monospacedDigit()
                                    Text("\(Int((fraction * 100).rounded())) %").foregroundStyle(Ink.secondary)
                                        .monospacedDigit().font(.callout).frame(width: 43,alignment: .trailing)
                                }
                                GeometryReader { proxy in
                                    Capsule().fill(Ink.track).overlay(alignment: .leading) {
                                        Capsule().fill(fill).frame(width: max(2,proxy.size.width * fraction))
                                    }
                                }.frame(height: 6).padding(.leading,19)
                            }
                            .padding(10)
                            .background(model.filter == name ? fill.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !model.sample {
                Button(action: showRules) { Label("Manage rules", systemImage: "slider.horizontal.3") }
                    .buttonStyle(.link).foregroundStyle(Ink.accent)
            }
        }
    }
}

struct ActivityLog: View {
    let model: TrackerModel
    @State private var newID: Int64?
    @State private var name = ""

    var body: some View {
        let rows = model.visible
        let selected = model.selected
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Activity log").font(.system(size: 17, weight: .semibold))
                if let filter = model.filter {
                    Button { model.filter = nil } label: {
                        HStack(spacing: 5) {
                            Text(Ink.label(filter)).lineLimit(1)
                            Image(systemName: "xmark.circle.fill")
                        }.foregroundStyle(Ink.accent)
                    }.buttonStyle(.plain)
                }
                Spacer()
                Text(rows.count == 1 ? "1 entry" : "\(rows.count) entries").foregroundStyle(Ink.secondary)
            }.frame(height: 26)
            if let selected, model.selection.isEmpty {
                inspector(selected)
            }
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(rows.reversed()) { b in
                            Button {
                                model.selectedID = b.id
                            } label: {
                                HStack(spacing: 10) {
                                    Text(Fmt.clock(b.start, seconds: b.seconds < 60, weekday: model.period == .week))
                                        .font(.system(size: 12, design: .monospaced)).foregroundStyle(Ink.secondary)
                                    AppGlyph(activity: b.activity)
                                    Text(b.activity.source).lineLimit(1).truncationMode(.middle)
                                    if let issue = b.activity.issueID {
                                        Text(issue).font(.caption.monospaced()).foregroundStyle(Ink.accent)
                                    }
                                    Spacer(minLength: 2)
                                    Text(Fmt.duration(b.seconds)).monospacedDigit().font(.callout)
                                    Circle().fill(Ink.group(Ink.key(b,model),model: model)).frame(width: 8,height: 8)
                                }
                                .padding(.vertical,7).padding(.horizontal,10)
                                .background((model.selection.isEmpty ? b.id == selected?.id : model.selection.contains(b.id)) ? Ink.accent.opacity(0.09) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).id(b.id)
                            .help("\(Fmt.span(b)) · \(Ink.label(b.activity.project))")
                        }
                    }
                }
                .onChange(of: model.selectedID, initial: true) { _, id in
                    if let id { reader.scrollTo(id,anchor: .top) }
                }
            }
        }
        .alert("New project", isPresented: Binding(get: { newID != nil }, set: { if !$0 { newID = nil } })) {
            TextField("Project name", text: $name)
            Button("Cancel",role: .cancel) { name = "" }
            Button("Create and assign") {
                if let id = newID ?? selected?.id, let p = model.addProject(name) { model.assign(id, to: p) }
                name = ""
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func inspector(_ block: Block) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                AppGlyph(activity: block.activity)
                Text(block.activity.source).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                if let issue = block.activity.issueID {
                    Text(issue).font(.callout.monospaced()).foregroundStyle(Ink.accent).textSelection(.enabled)
                }
                Spacer()
                Text(Fmt.duration(block.seconds)).fontWeight(.semibold).monospacedDigit()
            }
            HStack {
                Text(Fmt.span(block)).foregroundStyle(Ink.secondary).monospacedDigit().font(.callout)
                Spacer()
                Menu {
                    Button("Unassigned") { model.assign(block.id, to: "") }
                    ForEach(model.preferences.projects, id: \.self) { p in
                        Button(p) { model.assign(block.id, to: p) }
                    }
                    Divider()
                    Button("New project…") { newID = block.id }
                } label: {
                    Label(Ink.label(block.activity.project), systemImage: "folder")
                        .lineLimit(1)
                }.frame(maxWidth: 200).help("Assign this activity to a project")
            }
            HStack {
                Text("Category").font(.callout).foregroundStyle(Ink.secondary)
                Spacer()
                CategoryPicker(model: model, activity: block.activity)
            }
        }.padding(13).background(Ink.rail, in: RoundedRectangle(cornerRadius: 12))
    }
}
