import SwiftUI
import TrackerCore

struct SelectionBar: View {
    let model: TrackerModel
    @State private var create = false
    @State private var name = ""

    var body: some View {
        let ids = Set(model.selection)
        let blocks = model.blocks.filter { ids.contains($0.id) }
        let projects = model.preferences.projects
        HStack(spacing: 12) {
            VStack(alignment:.leading, spacing: 3) {
                Text("\(blocks.count) entries").fontWeight(.medium)
                Text(Fmt.duration(Summary(blocks).active)).foregroundStyle(Ink.secondary).monospacedDigit()
            }.fixedSize()
            Divider().frame(height: 25)
            ForEach(Array(projects.prefix(5).enumerated()), id:\.offset) { i, p in
                Button {
                    assign(p)
                } label: {
                    HStack(spacing: 5) {
                        Text("\(i+1)").font(.caption.bold()).foregroundStyle(Ink.accent)
                        Text(p).lineLimit(1)
                    }.padding(.horizontal,8).padding(.vertical,6).background(Ink.paper,in: RoundedRectangle(cornerRadius:6))
                }.buttonStyle(.plain).keyboardShortcut(KeyEquivalent(Character("\(i+1)")), modifiers: [])
                    .help("Assign to \(p)")
            }
            Spacer(minLength:0)
            Menu("Assign…") {
                Button("Unassigned") { assign("") }
                ForEach(projects, id:\.self) { p in Button(p) { assign(p) } }
                Divider()
                Button("New project…") { create = true }
            }.fixedSize()
            Button { model.selection = [] } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Clear selection")
        }.padding(.horizontal,13).frame(height:54)
            .background(Ink.rail,in: RoundedRectangle(cornerRadius: 12))
            .alert("New project",isPresented:$create) {
                TextField("Project name",text:$name)
                Button("Cancel",role:.cancel) {}
                Button("Create and assign") {
                    if let p = model.addProject(name) { assign(p) }
                }.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
    }

    private func assign(_ project: String) {
        withAnimation(.easeOut(duration: 0.24)) {
            model.assign(model.selection, to: project)
        }
    }
}
