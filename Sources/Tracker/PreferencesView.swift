import SwiftUI
import TrackerCore

extension Rule.Field {
    var label: String {
        switch self {
        case .app: "Application"
        case .domain: "Domaine"
        case .title: "Titre de fenêtre"
        }
    }
    var example: String {
        switch self {
        case .app: "Nom exact, ex. Xcode"
        case .domain: "Domaine, ex. github.com"
        case .title: "Texte contenu dans le titre"
        }
    }
}

struct PreferencesView: View {
    let model: TrackerModel
    @Environment(\.dismiss) private var dismiss
    @State private var field = Rule.Field.app
    @State private var pattern = ""
    @State private var project = ""
    @State private var exclude = false
    @State private var confirmDelete = false
    @State private var page: Int

    init(model: TrackerModel, page: Int = 0) {
        self.model = model
        _page = State(initialValue: page)
    }

    private func pref<T>(_ key: WritableKeyPath<Preferences,T>) -> Binding<T> {
        Binding(get: { model.preferences[keyPath: key] }, set: { value in
            model.update { $0[keyPath: key] = value }
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Réglages").font(.title2.bold())
                Spacer()
                Button("Terminé") { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding(20)
            Picker("Section", selection: $page) {
                Text("Suivi").tag(0)
                Text("Règles").tag(1)
                Text("Confidentialité").tag(2)
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20).padding(.bottom, 14)
            Divider()
            Form {
                switch page {
                case 1: rules
                case 2: privacy
                default: tracking
                }
            }.formStyle(.grouped)
        }
        .frame(width: 590, height: 530)
        .alert("Effacer toutes les activités ?", isPresented: $confirmDelete) {
            Button("Annuler", role: .cancel) {}
            Button("Effacer", role: .destructive) { model.clear() }
        } message: { Text("Le suivi sera suspendu. Vos projets et vos règles seront conservés. Cette action est définitive.") }
    }

    @ViewBuilder private var tracking: some View {
        Section("Activité") {
            Picker("Suspendre après une inactivité de", selection: pref(\.idleMinutes)) {
                ForEach([1, 2, 3, 5, 10, 15, 30], id: \.self) { Text("\($0) min").tag($0) }
            }
            Text("Le suivi démarre à votre demande. Fermer la fenêtre laisse Tracker dans la barre des menus. Quitter l’app arrête le suivi.")
                .font(.callout).foregroundStyle(.secondary)
        }
        Section("Minuteur") {
            Stepper("Focus · \(model.preferences.focusMinutes) min", value: pref(\.focusMinutes), in: 1...120)
            Stepper("Pause · \(model.preferences.breakMinutes) min", value: pref(\.breakMinutes), in: 1...60)
            Text("Pendant une pause, le suivi est suspendu. Les notifications vous préviennent à la fin du minuteur si vous les autorisez.")
                .font(.callout).foregroundStyle(.secondary)
        }
        Section("Projets") {
            HStack {
                TextField("Nouveau projet", text: $project)
                Button("Ajouter") { _ = model.addProject(project); project = "" }
                    .disabled(cleanProject.isEmpty)
            }
            ForEach(model.preferences.projects, id: \.self) { name in
                Label(name, systemImage: "folder")
            }
        }
    }

    private var cleanProject: String { project.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder private var rules: some View {
        Section {
            Picker("Critère", selection: $field) {
                ForEach(Rule.Field.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            TextField(field.example, text: $pattern)
            Toggle("Exclure du suivi", isOn: $exclude)
            if !exclude {
                HStack {
                    TextField("Projet existant ou nouveau", text: $project)
                    if !model.preferences.projects.isEmpty {
                        Menu("Choisir") {
                            ForEach(model.preferences.projects, id: \.self) { p in
                                Button(p) { project = p }
                            }
                        }.fixedSize()
                    }
                }
            }
            if (field == .domain && !model.preferences.chromeDomains) || (field == .title && !model.preferences.titleRules) {
                Button("Activer cette source dans Confidentialité") { page = 2 }
                    .buttonStyle(.link)
            }
            HStack {
                Spacer()
                Button("Ajouter la règle") {
                    let target = exclude ? "" : model.addProject(cleanProject) ?? ""
                    model.update { $0.rules.insert(Rule(field: field, pattern: pattern, project: target, exclude: exclude), at: 0) }
                    pattern = ""
                    project = ""
                }.disabled(pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (!exclude && cleanProject.isEmpty))
            }
        } header: { Text("Nouvelle règle") } footer: {
            Text("Les exclusions passent en premier, puis les titres, les domaines et les apps. Les règles s’appliquent aux activités futures. Les domaines incluent leurs sous-domaines.")
        }
        Section("Règles enregistrées") {
            if model.preferences.rules.isEmpty { Text("Aucune règle").foregroundStyle(.secondary) }
            ForEach(model.preferences.rules) { rule in
                HStack {
                    VStack(alignment: .leading) {
                        Text(rule.pattern).fontWeight(.medium)
                        Text(rule.field.label).foregroundStyle(.secondary).font(.caption)
                    }
                    Spacer()
                    Text(rule.exclude ? "Exclu" : rule.project)
                    Button { model.update { $0.rules.removeAll(where: { $0.id == rule.id }) } } label: {
                        Image(systemName: "trash")
                    }.buttonStyle(.borderless).accessibilityLabel("Supprimer la règle \(rule.pattern)")
                }
            }
        }
    }

    @ViewBuilder private var privacy: some View {
        Section {
            Toggle("Domaines Google Chrome", isOn: pref(\.chromeDomains))
            Text("macOS demandera l’accès à Chrome via Automatisation. Seul le domaine est conservé. Les fenêtres privées sont ignorées dans ce mode.")
                .foregroundStyle(.secondary).font(.callout)
            Toggle("Appliquer les règles sur les titres", isOn: pref(\.titleRules))
                .onChange(of: model.preferences.titleRules) { _, enabled in
                    if enabled { Capture.requestAccessibility() }
                }
            Text("Avec l’accès Accessibilité, les règles comparent les titres en mémoire. Seuls les mots-clés que vous créez restent enregistrés. Pour Chrome, activez aussi les domaines. Pour les autres navigateurs, excluez l’app si vous naviguez en privé.")
                .foregroundStyle(.secondary).font(.callout)
        } header: { Text("Sources facultatives") }
        Section("Stockage local") {
            Text("Tracker conserve le nom et l’identifiant des apps, les horaires, les projets et les éventuels domaines. Aucun envoi en ligne. Les données restent sur ce Mac jusqu’à leur suppression.")
            Button("Afficher la base dans le Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([TrackerModel.databaseURL])
            }
            Button("Effacer l’historique…", role: .destructive) { confirmDelete = true }
        }
    }
}
