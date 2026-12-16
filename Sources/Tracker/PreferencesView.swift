import SwiftUI
import TrackerCore
import ServiceManagement
import UserNotifications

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
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    @State private var notificationNote: String?
    @Environment(\.scenePhase) private var scenePhase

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
                Text("Automatisation").tag(3)
                Text("Règles").tag(1)
                Text("Confidentialité").tag(2)
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20).padding(.bottom, 14)
            Divider()
            Form {
                switch page {
                case 1: rules
                case 2: privacy
                case 3: automation
                default: tracking
                }
            }.formStyle(.grouped)
        }
        .frame(width: 610, height: 560)
        .background(Ink.paper)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { loginStatus = SMAppService.mainApp.status }
        }
        .alert("Effacer toutes les activités ?", isPresented: $confirmDelete) {
            Button("Annuler", role: .cancel) {}
            Button("Effacer", role: .destructive) { model.clear() }
        } message: { Text("Le suivi sera suspendu. Les projets, les règles, les catégories personnalisées et les horaires seront conservés. Cette action est définitive.") }
    }

    @ViewBuilder private var tracking: some View {
        Section("Activité") {
            Picker("Suspendre après une inactivité de", selection: pref(\.idleMinutes)) {
                ForEach([1, 2, 3, 5, 10, 15, 30], id: \.self) { Text("\($0) min").tag($0) }
            }
            Picker("Barre des menus", selection: Binding(
                get: { model.preferences.menuMetric ?? .active },
                set: { value in model.update { $0.menuMetric = value } }
            )) {
                ForEach(MenuMetric.allCases, id: \.self) { metric in
                    Text(metric.label).tag(metric)
                }
            }
            Text("Cliquez sur l’icône de Tracker pour voir la journée. Le minuteur remplace la valeur pendant une session. Fermer la fenêtre laisse le suivi actif. Quitter l’app l’arrête.")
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
            if (field == .domain && !Browser.allCases.contains(where: model.preferences.domainsEnabled)) || (field == .title && !model.preferences.titleRules) {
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
            Text("Seul le domaine de l’onglet actif est conservé. Chrome et Brave ignorent les fenêtres privées. Safari, Arc et Firefox peuvent inclure la navigation privée.")
                .foregroundStyle(.secondary).font(.callout)
            ForEach(Browser.allCases, id: \.self) { browser in
                Toggle(browser.name, isOn: Binding(get: { model.preferences.domainsEnabled(for: browser) }, set: { enabled in
                    if enabled && browser == .firefox { Capture.requestAccessibility() }
                    model.update { $0.setDomains(enabled, for: browser) }
                }))
            }
            Text("Firefox utilise Accessibilité et dépend des informations de page disponibles. Les autres navigateurs utilisent Automatisation.")
                .font(.callout).foregroundStyle(.secondary)
        } header: { Text("Domaines web") }
        Section("Apple Intelligence") {
            let enabled = model.preferences.classifyDomains == true
            Toggle("Classer les sites inconnus", isOn: Binding(
                get: { model.preferences.classifyDomains == true },
                set: { value in model.update { $0.classifyDomains = value } }
            )).disabled(!enabled && !LocalIntelligence.available)
            Text("Seul le nom de domaine est analysé sur ce Mac. Le classement s’applique aux périodes consultées et aux nouveaux sites. Vous pouvez le corriger dans le journal. Désactiver cette option efface les suggestions IA.")
                .font(.callout).foregroundStyle(.secondary)
            if !LocalIntelligence.available {
                Text("Le modèle local nécessite macOS 26 et Apple Intelligence disponible sur ce Mac.")
                    .font(.callout).foregroundStyle(.secondary)
            } else if enabled {
                if model.classificationTask != nil {
                    Text("Classement en cours…").foregroundStyle(.secondary)
                } else if !model.classificationFailures.isEmpty {
                    Button("Réessayer le classement des sites en échec") { model.retryClassification() }
                } else {
                    let count = model.inferred.values.filter { $0 != .other }.count
                    Text("Classés par l’IA · \(count)     Sans catégorie · \(model.inferred.count - count)")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        Section {
            Toggle("Appliquer les règles sur les titres", isOn: pref(\.titleRules))
                .onChange(of: model.preferences.titleRules) { _, enabled in
                    if enabled { Capture.requestAccessibility() }
                }
            Text("Avec l’accès Accessibilité, les règles comparent les titres en mémoire. Seuls vos mots-clés restent enregistrés. Pour les navigateurs ci-dessus, activez aussi leurs domaines.")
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

    @ViewBuilder private var automation: some View {
        Section("Ouverture") {
            Toggle("Ouvrir Tracker à la connexion", isOn: Binding(
                get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                set: setLoginItem))
            if let loginError { Text(loginError).foregroundStyle(.orange) }
            if loginStatus == .requiresApproval {
                Button("Autoriser dans les réglages de macOS") { SMAppService.openSystemSettingsLoginItems() }
            }
            Picker("Démarrer le suivi", selection: Binding(get: {
                model.preferences.schedule != nil ? 2 : (model.preferences.trackAtLaunch == true ? 1 : 0)
            }, set: { choice in
                model.update {
                    $0.trackAtLaunch = choice == 1
                    $0.schedule = choice == 2 ? WorkSchedule() : nil
                }
            })) {
                Text("Manuellement").tag(0)
                Text("À l’ouverture de Tracker").tag(1)
                Text("Selon mes horaires").tag(2)
            }
            if let schedule = model.preferences.schedule {
                HStack {
                    ForEach([2,3,4,5,6,7,1], id: \.self) { day in
                        Toggle(isOn: Binding(
                            get: { schedule.weekdays.contains(day) },
                            set: { checked in
                                model.update {
                                    if checked { $0.schedule?.weekdays.insert(day) }
                                    else { $0.schedule?.weekdays.remove(day) }
                                }
                            })) {
                                Text(["Dim","Lun","Mar","Mer","Jeu","Ven","Sam"][day-1])
                                    .fontWeight(schedule.weekdays.contains(day) ? .bold : .regular)
                                    .foregroundStyle(schedule.weekdays.contains(day) ? Ink.accent : Ink.secondary)
                            }.toggleStyle(.button)
                    }
                }
                HStack {
                    timePicker("De", \.startMinute)
                    timePicker("À", \.endMinute)
                }
                if schedule.weekdays.isEmpty || schedule.startMinute == schedule.endMinute {
                    Text("Choisissez un jour et deux heures différentes pour activer le suivi.").foregroundStyle(.orange)
                } else {
                    Text("Heure locale. Une pause manuelle dure jusqu’au prochain créneau. Si la fin précède le début, le créneau se termine le lendemain.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        Section("Rappels") {
            Toggle("Suggérer une pause ou un retour au travail", isOn: Binding(
                get: { model.preferences.reminders == true }, set: { enabled in
                    model.update { $0.reminders = enabled }
                    notificationNote = nil
                    if enabled && Bundle.main.bundleURL.pathExtension == "app" {
                        Task {
                            let allowed = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                            if allowed != true { notificationNote = "Rappels dans Tracker uniquement. Autorisez les notifications dans macOS pour les recevoir en arrière-plan." }
                        }
                    }
                }))
            if model.preferences.reminders == true {
                let rest = model.preferences.restAfterMinutes ?? 45
                let distraction = model.preferences.distractionMinutes ?? 2
                Stepper("Pause après \(rest) min de concentration", value: Binding(get: { rest },
                    set: { minutes in model.update { $0.restAfterMinutes = minutes } }), in: 15...120, step: 5)
                Stepper("Retour après \(distraction) min de distraction", value: Binding(get: { distraction },
                    set: { minutes in model.update { $0.distractionMinutes = minutes } }), in: 1...30)
                if let notificationNote { Text(notificationNote).font(.callout).foregroundStyle(.secondary) }
            }
        }
    }

    private func timePicker(_ title: String, _ key: WritableKeyPath<WorkSchedule,Int>) -> some View {
        Picker(title, selection: Binding(get: { model.preferences.schedule?[keyPath: key] ?? 0 },
                                          set: { value in model.update { $0.schedule?[keyPath: key] = value } })) {
            ForEach(Array(stride(from: 0, to: 1440, by: 15)), id: \.self) { minute in
                Text(String(format: "%02d:%02d", minute / 60, minute % 60)).tag(minute)
            }
        }
    }

    private func setLoginItem(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { loginError = error.localizedDescription }
        loginStatus = SMAppService.mainApp.status
    }
}
