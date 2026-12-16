import SwiftUI
import TrackerCore
import ServiceManagement
import UserNotifications

extension Rule.Field {
    var label: String {
        switch self {
        case .app: "Application"
        case .domain: "Domain"
        case .title: "Window title"
        }
    }
    var example: String {
        switch self {
        case .app: "Exact name, e.g. Xcode"
        case .domain: "Domain, e.g. github.com"
        case .title: "Text in the window title"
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
    @State private var team = ""
    @State private var domain = ""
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
                Text("Settings").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding(20)
            Picker("Section", selection: $page) {
                Text("Tracking").tag(0)
                Text("Automation").tag(3)
                Text("Connections").tag(4)
                Text("Rules").tag(1)
                Text("Privacy").tag(2)
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20).padding(.bottom, 14)
            Divider()
            Form {
                switch page {
                case 1: rules
                case 2: privacy
                case 3: automation
                case 4: connections
                default: tracking
                }
            }.formStyle(.grouped)
        }
        .frame(width: 610, height: 560)
        .background(Ink.paper)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { loginStatus = SMAppService.mainApp.status }
        }
        .alert("Delete all activity?", isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { model.clear() }
        } message: { Text("Tracking will pause. Projects, rules, category overrides and your schedule will be kept. This cannot be undone.") }
    }

    @ViewBuilder private var tracking: some View {
        Section("Widget and daily goals") {
            Toggle("Show floating widget", isOn: Binding(get: { model.preferences.showWidget },
                set: { visible in visible ? model.showWidgetHere() : model.hideWidget() }))
            if model.preferences.showWidget {
                Button("Move to top right · ⇧⌘K") { model.showWidgetHere() }
            }
            goal("Active time", model.preferences.activeGoal, \.activeGoalMinutes)
            goal("Focus", model.preferences.focusGoal, \.focusGoalMinutes)
        }
        Section("Activity") {
            Picker("Pause after inactivity", selection: pref(\.idleMinutes)) {
                ForEach([1, 2, 3, 5, 10, 15, 30], id: \.self) { Text("\($0) min").tag($0) }
            }
            Picker("Menu bar", selection: Binding(
                get: { model.preferences.menuMetric ?? .active },
                set: { value in model.update { $0.menuMetric = value } }
            )) {
                ForEach(MenuMetric.allCases, id: \.self) { metric in
                    Text(metric.label).tag(metric)
                }
            }
            Text("Click the time or icon in the menu bar for today's stats, or press ⇧⌘J in Tracker. During a session the timer replaces the value. Quitting stops tracking.")
                .font(.callout).foregroundStyle(.secondary)
        }
        Section("Timer") {
            Stepper("Focus · \(model.preferences.focusMinutes) min", value: pref(\.focusMinutes), in: 1...120)
            Stepper("Break · \(model.preferences.breakMinutes) min", value: pref(\.breakMinutes), in: 1...60)
            Text("Tracking pauses during breaks. Allow notifications to get an alert when the timer ends.")
                .font(.callout).foregroundStyle(.secondary)
        }
        Section("Projects") {
            HStack {
                TextField("New project", text: $project)
                Button("Add") { _ = model.addProject(project); project = "" }
                    .disabled(cleanProject.isEmpty)
            }
            ForEach(model.preferences.projects, id: \.self) { name in
                Label(name, systemImage: "folder")
            }
        }
    }

    private var cleanProject: String { project.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func goal(_ label: String, _ minutes: Int, _ key: WritableKeyPath<Preferences,Int?>) -> some View {
        Stepper("\(label) · \(Fmt.duration(Double(minutes) * 60))", value: Binding(
            get: { minutes }, set: { value in model.update { $0[keyPath: key] = value } }
        ), in: 15...1440, step: 15)
    }

    @ViewBuilder private var rules: some View {
        Section {
            Picker("Match", selection: $field) {
                ForEach(Rule.Field.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            TextField(field.example, text: $pattern)
            Toggle("Exclude from tracking", isOn: $exclude)
            if !exclude {
                HStack {
                    TextField("Existing or new project", text: $project)
                    if !model.preferences.projects.isEmpty {
                        Menu("Choose") {
                            ForEach(model.preferences.projects, id: \.self) { p in
                                Button(p) { project = p }
                            }
                        }.fixedSize()
                    }
                }
            }
            if (field == .domain && !Browser.allCases.contains(where: model.preferences.domainsEnabled)) || (field == .title && !model.preferences.titleRules) {
                Button("Enable this source in Privacy") { page = 2 }
                    .buttonStyle(.link)
            }
            HStack {
                Spacer()
                Button("Add rule") {
                    let target = exclude ? "" : model.addProject(cleanProject) ?? ""
                    model.update { $0.rules.insert(Rule(field: field, pattern: pattern, project: target, exclude: exclude), at: 0) }
                    pattern = ""
                    project = ""
                }.disabled(pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (!exclude && cleanProject.isEmpty))
            }
        } header: { Text("New rule") } footer: {
            Text("Exclusions take priority, followed by window titles, domains and apps. Rules apply to future activity. Domains include their subdomains.")
        }
        Section("Saved rules") {
            if model.preferences.rules.isEmpty { Text("No rules").foregroundStyle(.secondary) }
            ForEach(model.preferences.rules) { rule in
                HStack {
                    VStack(alignment: .leading) {
                        Text(rule.pattern).fontWeight(.medium)
                        Text(rule.field.label).foregroundStyle(.secondary).font(.caption)
                    }
                    Spacer()
                    Text(rule.exclude ? "Excluded" : rule.project)
                    Button { model.update { $0.rules.removeAll(where: { $0.id == rule.id }) } } label: {
                        Image(systemName: "trash")
                    }.buttonStyle(.borderless).accessibilityLabel("Delete rule \(rule.pattern)")
                }
            }
        }
    }

    @ViewBuilder private var privacy: some View {
        Section {
            Text("Tracker keeps the active hostname and, if enabled, the Linear issue ID. Chrome and Brave skip private windows. Safari, Arc and Firefox can include private browsing.")
                .foregroundStyle(.secondary).font(.callout)
            ForEach(Browser.allCases, id: \.self) { browser in
                Toggle(browser.name, isOn: Binding(get: { model.preferences.domainsEnabled(for: browser) }, set: { enabled in
                    if enabled && browser == .firefox { Capture.requestAccessibility() }
                    model.update { $0.setDomains(enabled, for: browser) }
                }))
            }
            Text("Firefox requires Accessibility and available page metadata. Other browsers use Automation.")
                .font(.callout).foregroundStyle(.secondary)
        } header: { Text("Website tracking") }
        Section("Apple Intelligence") {
            let enabled = model.preferences.classifyDomains == true
            Toggle("Classify unknown websites", isOn: Binding(
                get: { model.preferences.classifyDomains == true },
                set: { value in model.update { $0.classifyDomains = value } }
            )).disabled(!enabled && !LocalIntelligence.available)
            Text("Only the hostname is analyzed on this Mac. Check or correct predictions for visited sites in the activity log. Turning this off clears AI predictions.")
                .font(.callout).foregroundStyle(.secondary)
            if !LocalIntelligence.available {
                Text("The on-device model requires macOS 26 and Apple Intelligence.")
                    .font(.callout).foregroundStyle(.secondary)
            } else if enabled {
                if model.classificationTask != nil {
                    Text("Classifying…").foregroundStyle(.secondary)
                } else if !model.classificationFailures.isEmpty {
                    Button("Retry failed classifications") { model.retryClassification() }
                } else {
                    let count = model.inferred.values.filter { $0 != .other }.count
                    Text("Classified by AI · \(count)     Uncategorized · \(model.inferred.count - count)")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        Section {
            Toggle("Match window titles", isOn: pref(\.titleRules))
                .onChange(of: model.preferences.titleRules) { _, enabled in
                    if enabled { Capture.requestAccessibility() }
                }
            Text("Title rules require Accessibility. Titles are discarded after matching rules and optional Linear IDs. For browsers, enable website tracking too.")
                .foregroundStyle(.secondary).font(.callout)
        } header: { Text("Optional sources") }
        Section("Local storage") {
            Text("App names and IDs, times, projects and optional site and issue identifiers stay on this Mac until you delete them.")
            Button("Show database in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([TrackerModel.databaseURL])
            }
            Button("Clear history…", role: .destructive) { confirmDelete = true }
        }
    }

    @ViewBuilder private var connections: some View {
        Section("Google Calendar") {
            let source = model.meetingCalendar
            Text("Add your Google account to Calendar on this Mac, then select a calendar. Tracker reads meeting times without saving titles or editing events.")
                .font(.callout).foregroundStyle(.secondary)
            if source.authorized {
                Picker("Calendar", selection: pref(\.meetingCalendarID)) {
                    Text("Off").tag(String?.none)
                    if let id = model.preferences.meetingCalendarID, !source.options.contains(where: { $0.id == id }) {
                        Text("Unavailable").tag(Optional(id))
                    }
                    ForEach(source.options, id: \.id) { option in
                        Text(option.name).tag(Optional(option.id))
                    }
                }
                if model.preferences.meetingCalendarID != nil && source.message == nil {
                    Text("Scheduled today · \(model.todayMeetings.events.count) meetings").foregroundStyle(.secondary)
                }
            } else {
                Button("Connect calendars…") { Task { await source.requestAccess() } }.disabled(source.requesting)
                if model.preferences.meetingCalendarID != nil {
                    Button("Disconnect") { model.update { $0.meetingCalendarID = nil } }
                }
            }
            if let message = source.message { Text(message).font(.callout).foregroundStyle(.secondary) }
        }.onAppear { if !model.sample { model.meetingCalendar.loadOptions() } }
        Section("Linear") {
            Toggle("Track issue IDs", isOn: Binding(get: { model.preferences.linearEnabled == true },
                set: { value in model.update { $0.linearEnabled = value } }))
            Text("Recognize issue IDs on linear.app in tracked browsers. View time by issue in Insights. Full URLs and issue titles are never saved.")
                .font(.callout).foregroundStyle(.secondary)
            if model.preferences.linearEnabled == true {
                HStack {
                    TextField("Optional team key, e.g. ENG", text: $team)
                    Button("Apply") { model.update { $0.linearTeam = team.uppercased() } }
                        .disabled(team.uppercased() == (model.preferences.linearTeam ?? "") ||
                                  (!team.isEmpty && team.range(of: "^[A-Za-z][A-Za-z0-9]{0,15}$", options: .regularExpression) == nil))
                }.onAppear { team = model.preferences.linearTeam ?? "" }
                Text("A team key also matches IDs in GitHub branch paths and, with window title matching on, in Linear and developer tools.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Website and title permissions") { page = 2 }.buttonStyle(.link)
            }
        }
    }

    @ViewBuilder private var automation: some View {
        Section("Startup") {
            Toggle("Open Tracker at login", isOn: Binding(
                get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                set: setLoginItem))
            if let loginError { Text(loginError).foregroundStyle(.orange) }
            if loginStatus == .requiresApproval {
                Button("Allow in System Settings") { SMAppService.openSystemSettingsLoginItems() }
            }
            Picker("Start tracking", selection: Binding(get: {
                model.preferences.schedule != nil ? 2 : (model.preferences.trackAtLaunch == true ? 1 : 0)
            }, set: { choice in
                model.update {
                    $0.trackAtLaunch = choice == 1
                    $0.schedule = choice == 2 ? WorkSchedule() : nil
                }
            })) {
                Text("Manually").tag(0)
                Text("When Tracker opens").tag(1)
                Text("On a schedule").tag(2)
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
                                Text(["Sun","Mon","Tue","Wed","Thu","Fri","Sat"][day-1])
                                    .fontWeight(schedule.weekdays.contains(day) ? .bold : .regular)
                                    .foregroundStyle(schedule.weekdays.contains(day) ? Ink.accent : Ink.secondary)
                            }.toggleStyle(.button)
                    }
                }
                HStack {
                    timePicker("From", \.startMinute)
                    timePicker("To", \.endMinute)
                }
                if schedule.weekdays.isEmpty || schedule.startMinute == schedule.endMinute {
                    Text("Choose a weekday and two different times to enable tracking.").foregroundStyle(.orange)
                } else {
                    Text("Times are local. A manual pause lasts until the next shift. An earlier end time means the shift ends the next day.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        Section("Focus shield") {
            Toggle("Cover distracting sites during focus", isOn: Binding(get: { model.preferences.shieldEnabled == true },
                set: { value in model.update { $0.shieldEnabled = value } }))
            if model.preferences.shieldEnabled == true {
                Text("During a focus timer, cover social media, entertainment and the domains below in tracked browsers. Switch tabs or allow a site for five minutes. Audio and network access continue.")
                    .font(.callout).foregroundStyle(.secondary)
                if !Browser.allCases.contains(where: model.preferences.domainsEnabled) {
                    Button("Enable website tracking in Privacy") { page = 2 }.buttonStyle(.link)
                }
                let hosts = model.preferences.shieldDomains ?? []
                HStack {
                    TextField("Additional domain, e.g. example.com", text: $domain)
                    Button("Add") {
                        guard let host = FocusPolicy.hostname(domain) else { return }
                        model.update { $0.shieldDomains = hosts.union([host]) }
                        domain = ""
                    }.disabled(FocusPolicy.hostname(domain).map { hosts.contains($0) } ?? true)
                }
                ForEach(hosts.sorted(), id: \.self) { host in
                    HStack {
                        Text(host)
                        Spacer()
                        Button("Remove") { model.update { $0.shieldDomains?.remove(host) } }
                    }
                }
            }
        }
        Section("Reminders") {
            Toggle("Suggest breaks and refocusing", isOn: Binding(
                get: { model.preferences.reminders == true }, set: { enabled in
                    model.update { $0.reminders = enabled }
                    notificationNote = nil
                    if enabled && Bundle.main.bundleURL.pathExtension == "app" {
                        Task {
                            let allowed = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                            if allowed != true { notificationNote = "Reminders only appear in Tracker. Allow notifications in macOS to receive them in the background." }
                        }
                    }
                }))
            if model.preferences.reminders == true {
                let rest = model.preferences.restAfterMinutes ?? 45
                let distraction = model.preferences.distractionMinutes ?? 2
                Stepper("Break after \(rest) minutes of focus", value: Binding(get: { rest },
                    set: { minutes in model.update { $0.restAfterMinutes = minutes } }), in: 15...120, step: 5)
                Stepper("Refocus after \(distraction) minutes of distraction", value: Binding(get: { distraction },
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
