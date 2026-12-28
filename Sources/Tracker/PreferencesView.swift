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
        case .domain: "e.g. github.com"
        case .title: "Text it contains"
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

    static let size = CGSize(width: 740, height: 580)
    private struct Page: Identifiable {
        let id: Int, title: String, symbol: String
    }
    private static let pages = [
        Page(id: 0, title: "Tracking", symbol: "waveform"),
        Page(id: 3, title: "Automation", symbol: "clock.arrow.2.circlepath"),
        Page(id: 4, title: "Connections", symbol: "link"),
        Page(id: 1, title: "Rules", symbol: "slider.horizontal.3"),
        Page(id: 2, title: "Privacy", symbol: "hand.raised")
    ]

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Settings").font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
                .padding(.leading, 10).padding(.top, 8).padding(.bottom, 14)
            ForEach(Self.pages) { item in
                SidebarItem(title: item.title, symbol: item.symbol, chosen: page == item.id) { page = item.id }
            }
            Spacer()
        }.padding(10).frame(width: 180).background(Ink.rail)
    }

    private var content: some View {
        Form {
            switch page {
            case 1: rules
            case 2: privacy
            case 3: automation
            case 4: connections
            default: tracking
            }
        }.formStyle(.grouped).scrollContentBackground(.hidden)
            // A new page starts at the top.
            .id(page)
    }

    var body: some View {
        HStack(spacing: 0) {
            navigation
            VStack(spacing: 0) {
                content
                Ink.line.frame(height: 1)
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }.buttonStyle(TrackerButton(filled: true)).keyboardShortcut(.defaultAction)
                }.padding(.horizontal, 20).frame(height: 54)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Ink.paper).tint(Ink.accent)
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
            Toggle("Show floating widget", isOn: Binding(get: { model.shouldShowWidget },
                set: { visible in visible ? model.showWidgetHere() : model.hideWidget() }))
            if model.shouldShowWidget {
                Button("Move to top right · ⇧⌘K") { model.showWidgetHere() }
            }
            goal("Active time goal", model.preferences.activeGoal, \.activeGoalMinutes)
            goal("Focus goal", model.preferences.focusGoal, \.focusGoalMinutes)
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
            note("Click the time or icon in the menu bar for today's stats, or press ⇧⌘J in Tracker. During a session the timer replaces the value. Quitting stops tracking.")
        }
        Section("Timer") {
            stepper("Focus", "\(model.preferences.focusMinutes) min", pref(\.focusMinutes), in: 1...120)
            stepper("Break", "\(model.preferences.breakMinutes) min", pref(\.breakMinutes), in: 1...60)
            note("Tracking pauses during breaks. Allow notifications to get an alert when the timer ends.")
        }
        Section("Projects") {
            HStack {
                TextField("New project", text: $project, prompt: Text("Name"))
                Button("Add") { _ = model.addProject(project); project = "" }
                    .disabled(cleanProject.isEmpty)
            }
            ForEach(model.preferences.projects, id: \.self) { name in
                HStack(spacing: 9) {
                    ProjectSwatch(name: name, model: model)
                    Text(name)
                }
            }
        }
    }

    private var cleanProject: String { project.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func goal(_ label: String, _ minutes: Int, _ key: WritableKeyPath<Preferences,Int?>) -> some View {
        stepper(label, Fmt.goal(minutes), Binding(
            get: { minutes }, set: { value in model.update { $0[keyPath: key] = value } }
        ), in: 15...1440, step: 15)
    }

    private func stepper(_ title: String, _ value: String, _ binding: Binding<Int>, in range: ClosedRange<Int>, step: Int = 1) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text(value).monospacedDigit().foregroundStyle(Ink.primary)
                Stepper(title, value: binding, in: range, step: step).labelsHidden().accessibilityValue(value)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var rulePattern: String? {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        if field == .domain { return Rule.domainPattern(trimmed) }
        return trimmed.isEmpty ? nil : trimmed
    }

    @ViewBuilder private var rules: some View {
        Section {
            Picker("Match", selection: $field) {
                ForEach(Rule.Field.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            TextField(field.label, text: $pattern, prompt: Text(field.example))
            if field == .domain && !pattern.isEmpty {
                if let host = rulePattern { note("Matches \(host) and its subdomains.") }
                else { note("Enter a valid hostname or web address without credentials.") }
            }
            Toggle("Exclude from tracking", isOn: $exclude)
            if !exclude {
                HStack {
                    TextField("Project", text: $project, prompt: Text("Existing or new"))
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
                    guard let rulePattern else { return }
                    let target = exclude ? "" : model.addProject(cleanProject) ?? ""
                    model.update { $0.rules.insert(Rule(field: field, pattern: rulePattern, project: target, exclude: exclude), at: 0) }
                    pattern = ""
                    project = ""
                }.disabled(rulePattern == nil || (!exclude && cleanProject.isEmpty))
            }
        } header: { Text("New rule") } footer: {
            Text("Exclusions take priority, followed by window titles, domains and apps. Rules apply to future activity. Domains include their subdomains.")
        }
        Section("Saved rules") {
            if model.preferences.rules.isEmpty { note("Rules sort future activity into projects, or keep it out of your history.") }
            ForEach(model.preferences.rules) { rule in
                HStack {
                    VStack(alignment: .leading) {
                        Text(rule.pattern).fontWeight(.medium)
                        note(rule.field.label)
                    }
                    Spacer()
                    if rule.field == .domain && Rule.domainPattern(rule.pattern) == nil {
                        Text("Invalid domain. Replace this rule.").foregroundStyle(.orange)
                    } else { Text(rule.exclude ? "Excluded" : rule.project) }
                    Button { model.update { $0.rules.removeAll(where: { $0.id == rule.id }) } } label: {
                        Image(systemName: "trash")
                    }.buttonStyle(.borderless).accessibilityLabel("Delete rule \(rule.pattern)")
                }
            }
        }
    }

    @ViewBuilder private var privacy: some View {
        Section {
            note("Tracker keeps the active hostname and, if enabled, the Linear issue ID. Chrome and Brave skip private windows. Safari, Arc and Firefox can include private browsing.")
            ForEach(Browser.allCases, id: \.self) { browser in
                Toggle(browser.name, isOn: Binding(get: { model.preferences.domainsEnabled(for: browser) }, set: { enabled in
                    if enabled && browser == .firefox { Capture.requestAccessibility() }
                    model.update { $0.setDomains(enabled, for: browser) }
                }))
            }
            note("Firefox requires Accessibility and available page metadata. Other browsers use Automation.")
        } header: { Text("Website tracking") }
        Section("Apple Intelligence") {
            let enabled = model.preferences.classifyDomains == true
            Toggle("Classify unknown websites", isOn: Binding(
                get: { model.preferences.classifyDomains == true },
                set: { value in model.update { $0.classifyDomains = value } }
            )).disabled(!enabled && !LocalIntelligence.available)
            note("Only the hostname is analyzed on this Mac. To check or correct a prediction, right-click the site in Activity. Turning this off clears AI predictions.")
            if !LocalIntelligence.available {
                note("The on-device model requires macOS 26 and Apple Intelligence.")
            } else if enabled {
                if model.classificationTask != nil {
                    Text("Classifying…").foregroundStyle(.secondary)
                } else if !model.classificationFailures.isEmpty {
                    Button("Retry failed classifications") { model.retryClassification() }
                } else {
                    let count = model.inferred.values.filter { $0 != .other }.count
                    note("Classified by AI · \(count)     Uncategorized · \(model.inferred.count - count)")
                }
            }
        }
        Section {
            Toggle("Match window titles", isOn: pref(\.titleRules))
                .onChange(of: model.preferences.titleRules) { _, enabled in
                    if enabled { Capture.requestAccessibility() }
                }
            note("Title rules require Accessibility. Titles are discarded after matching rules and optional Linear IDs. For browsers, enable website tracking too.")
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
            note("Add your Google account to Calendar on this Mac, then select a calendar. Tracker reads meeting times without saving titles or editing events.")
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
            if let message = source.message { note(message) }
        }.onAppear { if !model.sample { model.meetingCalendar.loadOptions() } }
        Section("Linear") {
            Toggle("Track issue IDs", isOn: Binding(get: { model.preferences.linearEnabled == true },
                set: { value in model.update { $0.linearEnabled = value } }))
            note("Recognize issue IDs on linear.app in tracked browsers. View time by issue in Insights. Full URLs and issue titles are never saved.")
            if model.preferences.linearEnabled == true {
                HStack {
                    TextField("Team key", text: $team, prompt: Text("Optional, e.g. ENG"))
                    Button("Apply") { model.update { $0.linearTeam = team.uppercased() } }
                        .disabled(team.uppercased() == (model.preferences.linearTeam ?? "") ||
                                  (!team.isEmpty && team.range(of: "^[A-Za-z][A-Za-z0-9]{0,15}$", options: .regularExpression) == nil))
                }.onAppear { team = model.preferences.linearTeam ?? "" }
                note("A team key also matches IDs in GitHub branch paths and, with window title matching on, in Linear and developer tools.")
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
                HStack(spacing: 6) {
                    ForEach([2,3,4,5,6,7,1], id: \.self) { day in
                        let name = ["Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"][day-1]
                        let chosen = schedule.weekdays.contains(day)
                        Button {
                            model.update {
                                if chosen { $0.schedule?.weekdays.remove(day) }
                                else { $0.schedule?.weekdays.insert(day) }
                            }
                        } label: { Text(name.prefix(3)).frame(maxWidth: .infinity) }
                            .buttonStyle(TrackerButton(filled: chosen)).accessibilityLabel(name)
                            .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
                HStack {
                    timePicker("From", \.startMinute)
                    timePicker("To", \.endMinute)
                }
                if schedule.weekdays.isEmpty || schedule.startMinute == schedule.endMinute {
                    Text("Choose a weekday and two different times to enable tracking.").foregroundStyle(.orange)
                } else {
                    note("Times are local. A manual pause lasts until the next shift. An earlier end time means the shift ends the next day.")
                }
            }
        }
        Section("Focus shield") {
            Toggle("Cover distracting sites during focus", isOn: Binding(get: { model.preferences.shieldEnabled == true },
                set: { value in model.update { $0.shieldEnabled = value } }))
            if model.preferences.shieldEnabled == true {
                note("During a focus timer, cover social media, entertainment and the domains below in tracked browsers. Switch tabs or allow a site for five minutes. Audio and network access continue.")
                if !Browser.allCases.contains(where: model.preferences.domainsEnabled) {
                    Button("Enable website tracking in Privacy") { page = 2 }.buttonStyle(.link)
                }
                let hosts = model.preferences.shieldDomains ?? []
                HStack {
                    TextField("Additional domain", text: $domain, prompt: Text("example.com"))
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
                stepper("Suggest a break after focusing for", "\(rest) min", Binding(get: { rest },
                    set: { minutes in model.update { $0.restAfterMinutes = minutes } }), in: 15...120, step: 5)
                stepper("Suggest refocusing after a distraction of", "\(distraction) min", Binding(get: { distraction },
                    set: { minutes in model.update { $0.distractionMinutes = minutes } }), in: 1...30)
                if let notificationNote { note(notificationNote) }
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
