import SwiftUI
import TrackerCore

/// Everything that can happen to the selected activity, within reach of the lists it floats above.
struct SelectionBar: View {
    let model: TrackerModel
    @State private var creating = false

    var body: some View {
        let ids = Set(model.selection)
        let blocks = model.blocks.filter { ids.contains($0.id) }
        let projects = Array(model.preferences.projects.prefix(5).enumerated())
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(Fmt.duration(Summary(blocks).active)).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                Text(blocks.count == 1 ? blocks[0].activity.source : "\(blocks.count) entries")
                    .font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(1).truncationMode(.middle)
            }.frame(maxWidth: 130, alignment: .leading).fixedSize()
            Ink.line.frame(width: 1, height: 26)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { ForEach(projects, id: \.element) { chip($1, number: $0 + 1) } }
                HStack(spacing: 6) { ForEach(projects.prefix(3), id: \.element) { chip($1, number: $0 + 1) } }
                Color.clear.frame(width: 0, height: 0)
            }
            Menu {
                ProjectMenu(model: model, assign: assign)
                Divider()
                Button("New project…") { creating = true }
            } label: {
                Text(projects.isEmpty ? "Assign to project" : "More").font(.system(size: 13, weight: .medium))
            }.menuStyle(.button).buttonStyle(TrackerButton()).fixedSize()
            if let activity = source(of: blocks) {
                Ink.line.frame(width: 1, height: 26)
                CategoryPicker(model: model, activity: activity).fixedSize()
            }
            Button { model.selection = [] } label: { Label("Clear selection", systemImage: "xmark") }
                .buttonStyle(IconButton()).keyboardShortcut(.cancelAction).help("Clear selection · Esc")
        }
        .padding(.leading, 16).padding(.trailing, 10).frame(height: 54)
        .floatingSurface()
        .padding(.horizontal, 12)
        .background { shortcuts(projects.map(\.element)) }
        .modifier(NewProject(isPresented: $creating) { name in
            if let project = model.addProject(name) { assign(project) }
        })
    }

    /// A category belongs to the app or site, so it only makes sense for one source.
    private func source(of blocks: [Block]) -> Activity? {
        guard let first = blocks.first?.activity,
              blocks.allSatisfy({ $0.activity.source == first.source && $0.activity.bundle == first.bundle }) else { return nil }
        return first
    }

    private func chip(_ name: String, number: Int) -> some View {
        Button { assign(name) } label: {
            HStack(spacing: 7) {
                ProjectSwatch(name: name, model: model, size: 9)
                Text(name.count > 16 ? name.prefix(15) + "…" : name)
                Text("\(number)").foregroundStyle(Ink.tertiary).monospacedDigit()
            }.fixedSize()
        }.buttonStyle(TrackerButton()).help("Assign to \(name) · \(number)").accessibilityLabel("Assign to \(name)")
    }

    /// Number keys keep working when the window is too narrow for the buttons.
    private func shortcuts(_ projects: [String]) -> some View {
        ZStack {
            ForEach(Array(projects.enumerated()), id: \.element) { index, name in
                Button("") { assign(name) }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
            }
        }.opacity(0).accessibilityHidden(true)
    }

    private func assign(_ project: String) {
        withAnimation(.easeOut(duration: 0.24)) { model.assign(model.selection, to: project) }
    }
}
