import AppKit
import Observation
import TrackerCore
import UserNotifications

enum Session: String {
    case focus = "Focus", rest = "Break"
}

@MainActor @Observable
final class TrackerModel: NSObject {
    private let capture = Capture()
    private let activitySource: ((Preferences) -> Activity?)?
    let meetingCalendar = MeetingCalendar()
    @ObservationIgnored private lazy var shield = FocusShield(model: self)
    @ObservationIgnored private var focusPolicy = FocusPolicy()
    private(set) var blockedHost: String?
    private(set) var focusIssueID: String?
    private var recorder = Recorder()
    @ObservationIgnored private var captureRevision: UInt = 0
    private var history: History?
    private let classifier: DomainClassifier
    private(set) var classificationTask: Task<Void, Never>?
    @ObservationIgnored private var pendingDomains = Set<String>()
    @ObservationIgnored private var staleDomains = Set<String>()
    private(set) var classificationFailures = Set<String>()
    private(set) var inferred: [String: ActivityCategory] = [:]
    private(set) var categories: [String: ActivityCategory] = [:]
    private var timer: Timer?
    private var suspended = Set<String>()
    private var followingToday = true
    private var scheduleState = ScheduleState()
    private var reminders = ReminderEngine()
    private(set) var showingDemo = false
    @ObservationIgnored private var todayRange = Period.day.interval(for: Date())
    private(set) var todayBlocks: [Block] = []
    var todayReport: Productivity { Productivity(todayBlocks, overrides: categories) }
    var todayMeetings: MeetingSummary {
        MeetingSummary(slots: meetingCalendar.slots, during: todayRange, blocks: todayBlocks)
    }

    private func refreshCalendar() {
        guard !sample else { return }
        let ranges = range.start <= todayRange.start && range.end >= todayRange.end ? [range] : [range, todayRange]
        meetingCalendar.refresh(id: preferences.meetingCalendarID, during: ranges)
    }
    var widgetRevision = 0
    var shouldShowWidget: Bool {
        preferences.showWidget && !showingDemo && (enabled || hasHistory || preferences.widgetVisible == true || widgetRevision > 0)
    }

    func showWidgetHere() {
        if preferences.widgetVisible != true { update { $0.widgetVisible = true } }
        widgetRevision += 1
    }

    func hideWidget() {
        update { $0.widgetVisible = false }
    }
    var suggestion: ReminderEngine.Suggestion?
    var showInsights = false
    private(set) var previousBlocks: [Block] = []
    private(set) var preferences = Preferences()
    private(set) var hasHistory = false
    private(set) var blocks: [Block] = []
    private(set) var sourceOrder: [String] = []
    private(set) var enabled = false
    private(set) var idle = false
    private(set) var warning: String?
    private(set) var current: Activity?
    private(set) var session: Session?
    private var deadline: Date?
    private(set) var remaining = 0
    var finished: Session?
    var failure: String?
    var selectedID: Int64? { didSet { selection.removeAll() } }
    var selection: [Int64] = []
    var filter: String? { didSet { selection.removeAll() } }
    var byProject = true { didSet { filter = nil } }
    private(set) var day = Date()
    private(set) var period = Period.day
    let sample: Bool

    static var databaseURL: URL {
        URL.applicationSupportDirectory.appending(path: "Tracker", directoryHint: .isDirectory).appending(path: "history.sqlite")
    }

    init(sample: Bool = false, store: History? = nil, classifier: DomainClassifier = DomainClassifier(),
         activitySource: ((Preferences) -> Activity?)? = nil) {
        self.activitySource = activitySource
        self.classifier = classifier
        self.sample = sample
        super.init()
        do {
            if sample {
                history = try History(path: ":memory:")
                try populateExample()
            } else {
                if let store {
                    history = store
                } else {
                    let file = Self.databaseURL
                    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                            attributes: [.posixPermissions: 0o700])
                    history = try History(path: file.path)
                }
                preferences = try history?.load(Preferences.self) ?? Preferences()
                if preferences.classifyDomains == true {
                    for (host, prediction) in try history?.cachedPredictions() ?? [:] {
                        guard ActivityCategory.knownDomain(host) == nil else { continue }
                        let key = ActivityCategory.key(for: Activity(app: "", domain: host))
                        inferred[key] = prediction.category
                        // Keep existing labels until the new model successfully refreshes each host.
                        if prediction.revision < DomainClassifier.revision { staleDomains.insert(host) }
                    }
                }
                combineCategories()
                byProject = !preferences.projects.isEmpty
                installObservers()
            }
            refresh()
            classifyVisibleDomains()
            if sample { selectedID = blocks.first(where: { $0.activity.project.isEmpty })?.id }
            else {
                enabled = preferences.schedule == nil && preferences.trackAtLaunch == true && ready
                tick()
                updateTimer()
            }
        } catch { fail(error) }
    }

    var range: DateInterval { period.interval(for: day) }
    var isToday: Bool { range.contains(Date()) && Date() < range.end }
    var canAdvance: Bool { range.end < (sample ? Period.week.interval(for: Date()).end : Date()) }
    var visible: [Block] {
        guard let filter else { return blocks }
        return blocks.filter { byProject ? $0.activity.project == filter : $0.activity.source == filter }
    }
    var selected: Block? { visible.first(where: { $0.id == selectedID }) ?? visible.last }
    var running: Bool { enabled && session != .rest && suspended.isEmpty }
    var status: String {
        if sample { return "Demo" }
        if !enabled { return "Tracking paused" }
        if session == .rest { return "On a break" }
        if idle || !suspended.isEmpty { return "Idle" }
        return "Tracking active"
    }
    var countdown: String { String(format: "%02d:%02d", remaining/60, remaining%60) }
    var ready: Bool { history != nil && failure == nil }
    var showsWelcome: Bool { !sample && !enabled && !hasHistory && isToday }

    private func combineCategories() {
        categories = inferred.merging(preferences.categories ?? [:]) { _, manual in manual }
    }

    func categorize(_ activity: Activity, as category: ActivityCategory?) {
        var values = preferences.categories ?? [:]
        values[ActivityCategory.key(for: activity)] = category
        update { $0.categories = values }
        if category == nil { considerDomain(activity) }
    }

    func classifyVisibleDomains() {
        guard preferences.classifyDomains == true, classifier.available() else { return }
        let domains = Set(blocks.lazy.map(\.activity.domain)).union(previousBlocks.lazy.map(\.activity.domain))
        for domain in domains where !domain.isEmpty { considerDomain(Activity(app: "", domain: domain)) }
    }

    func retryClassification() {
        let failed = classificationFailures
        classificationFailures.removeAll()
        for host in failed { considerDomain(Activity(app: "", domain: host)) }
    }

    private func considerDomain(_ activity: Activity) {
        guard preferences.classifyDomains == true, !activity.domain.isEmpty else { return }
        let key = ActivityCategory.key(for: activity)
        guard preferences.categories?[key] == nil,
              ActivityCategory.knownDomain(activity.domain) == nil,
              let host = DomainClassifier.candidate(activity.domain),
              inferred[key] == nil || staleDomains.contains(host),
              !classificationFailures.contains(host), classifier.available() else { return }
        pendingDomains.insert(host)
        guard classificationTask == nil else { return }
        classificationTask = Task(priority: .utility) { [weak self] in
            await self?.processDomains()
        }
    }

    private func processDomains() async {
        // Keep each hostname pending while the model runs so heartbeats cannot enqueue it twice.
        while let host = pendingDomains.first {
            guard !Task.isCancelled else { return }
            let key = ActivityCategory.key(for: Activity(app: "", domain: host))
            do {
                if preferences.categories?[key] == nil {
                    let result = try await classifier.classify(host)
                    guard !Task.isCancelled else { return }
                    if preferences.categories?[key] == nil {
                        try history?.remember(result, forDomain: host, revision: DomainClassifier.revision)
                        staleDomains.remove(host)
                        inferred[key] = result
                        categories[key] = result
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                classificationFailures.insert(host)
            }
            pendingDomains.remove(host)
        }
        classificationTask = nil
    }

    private func forgetInferences() {
        classificationTask?.cancel()
        classificationTask = nil
        pendingDomains.removeAll()
        staleDomains.removeAll()
        classificationFailures.removeAll()
        inferred.removeAll()
        combineCategories()
    }

    func setDemoVisible(_ visible: Bool) {
        showingDemo = visible
        if !visible { tick() }
    }

    func changePeriod(_ value: Period) {
        period = value
        navigate(to: day)
    }

    func navigate(to value: Date) {
        day = min(value, sample ? Period.week.interval(for: Date()).end - 1 : Date())
        followingToday = isToday
        selectedID = nil
        filter = nil
        refresh()
        classifyVisibleDomains()
    }

    func step(_ offset: Int) {
        navigate(to: Calendar.current.date(byAdding: .day, value: offset * (period == .week ? 7 : 1), to: day)!)
    }

    func toggleTracking() {
        guard !sample, ready else { return }
        if enabled {
            finishInterval()
            enabled = false
        } else { enabled = true }
        current = nil
        idle = false
        warning = nil
        resetReminders()
        if enabled { tick() }
        updateTimer()
    }

    func update(_ edit: (inout Preferences) -> Void) {
        if running { finishInterval() }
        var copy = preferences
        edit(&copy)
        do {
            let changedAI = copy.classifyDomains != preferences.classifyDomains
            let changedCategories = preferences.categories != copy.categories
            try history?.save(copy, forgetInferences: changedAI && copy.classifyDomains != true)
            if preferences.reminders != copy.reminders || changedCategories || changedAI {
                resetReminders()
            }
            preferences = copy
            refreshCalendar()
            if copy.linearEnabled != true { focusIssueID = nil }
            if copy.shieldEnabled != true { focusPolicy = FocusPolicy() }
            if changedCategories { combineCategories() }
            if changedAI {
                if copy.classifyDomains == true { classifyVisibleDomains() }
                else { forgetInferences() }
            }
            warning = nil
            tick()
            updateTimer()
        } catch { fail(error) }
    }

    @discardableResult
    func addProject(_ name: String) -> String? {
        let value = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !value.isEmpty else { return nil }
        if let existing = preferences.projects.first(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) {
            return existing
        }
        update { $0.projects.append(value) }
        return value
    }

    func assign(_ id: Int64, to project: String) {
        assign([id], to: project)
    }

    func assign(_ ids: [Int64], to project: String) {
        do {
            try history?.assign(ids, project: project)
            if byProject { filter = nil }
            selectedID = ids.first
            refresh()
        } catch { fail(error) }
    }

    func clear() {
        cancelSession(resumeTracking: false)
        forgetInferences()
        enabled = false
        previousRange = nil
        recorder.reset()
        current = nil
        sourceOrder = []
        selectedID = nil
        filter = nil
        idle = false
        warning = nil
        resetReminders()
        updateTimer()
        do { try history?.clear(); refresh() } catch { fail(error) }
    }

    func startSession(_ kind: Session, issueID: String? = nil) {
        guard !sample else { return }
        cancelSession(resumeTracking: false)
        if kind == .rest { finishInterval(); resetReminders() }
        session = kind
        if kind == .focus, preferences.linearEnabled == true { focusIssueID = issueID }
        remaining = 60 * (kind == .focus ? preferences.focusMinutes : preferences.breakMinutes)
        deadline = Date().addingTimeInterval(Double(remaining))
        if kind == .focus { tick() }
        updateTimer()
        let end = deadline
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            guard granted else { return }
            Task { @MainActor in
                guard let self, self.deadline == end, let end, end.timeIntervalSinceNow > 1 else { return }
                let note = UNMutableNotificationContent()
                note.title = kind == .focus ? "Session complete" : "Break complete"
                note.body = kind == .focus ? "Time for a break." : "Ready for another session?"
                note.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, end.timeIntervalSinceNow), repeats: false)
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "session", content: note, trigger: trigger))
            }
        }
    }

    func cancelSession(resumeTracking: Bool = true) {
        let hadSession = session != nil
        if !sample, Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["session"])
        }
        session = nil
        resetFocus()
        deadline = nil
        finished = nil
        remaining = 0
        // Start a fresh interval now, even if tracking stops before the next heartbeat.
        if hadSession && resumeTracking && running { tick() }
        updateTimer()
    }

    private func fail(_ error: Error) {
        resetFocus()
        enabled = false
        recorder.reset()
        current = nil
        failure = error.localizedDescription
        updateTimer()
    }

    private var previousRange: DateInterval?
    private func refresh() {
        do {
            let previous = period.interval(for: range.start - 1)
            if previousRange != previous {
                previousBlocks = try history?.blocks(in: previous) ?? []
                previousRange = previous
            }
            let result = try history?.blocks(in: range) ?? []
            if !sample {
                let today = Period.day.interval(for: Date())
                if range == today {
                    todayRange = today
                    todayBlocks = result
                } else if range.start <= today.start, range.end >= today.end {
                    todayRange = today
                    todayBlocks = result.compactMap { $0.clipped(to: today) }
                } else {
                    try reloadToday()
                }
                refreshCalendar()
            }
            hasHistory = result.isEmpty ? try history?.hasActivity() == true : true
            if result != blocks {
                blocks = result
                var known = Set(sourceOrder)
                for b in result where known.insert(b.activity.source).inserted { sourceOrder.append(b.activity.source) }
            }
        } catch { fail(error) }
    }

    // The menu is independent of the date, period and filters in the main window.
    private func reloadToday() throws {
        todayRange = Period.day.interval(for: Date())
        todayBlocks = try history?.blocks(in: todayRange) ?? []
    }

    @objc private func calendarChanged() {
        if followingToday { navigate(to: Date()) }
        else { refresh() }
    }

    private func updateTimer() {
        let interval = session != nil ? 1.0 : (enabled ? 3.0 : 10.0)
        if !enabled && session == nil && (preferences.schedule == nil || !ready || sample) {
            timer?.invalidate()
            timer = nil
            return
        }
        if timer?.timeInterval == interval { return }
        timer?.invalidate()
        let t = Timer(timeInterval: interval, target: self, selector: #selector(heartbeat), userInfo: nil, repeats: true)
        t.tolerance = 0.15
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @objc private func heartbeat() {
        if let deadline {
            remaining = max(0, Int(ceil(deadline.timeIntervalSinceNow)))
            if remaining == 0 {
                finished = session
                session = nil
                resetFocus()
                self.deadline = nil
                if NSApp.isActive { NSSound.beep() }
                updateTimer()
            }
        }
        tick()
    }

    private func tick() {
        guard !sample, !showingDemo, ready else { return }
        let now = Date()
        if now < todayRange.start || now >= todayRange.end { calendarChanged() }
        let lastEnd = scheduleState.shift?.end
        if let auto = scheduleState.transition(to: preferences.schedule, at: now), enabled != auto {
            if enabled { finishInterval(until: lastEnd) }
            enabled = auto && ready
            idle = false
            warning = nil
            resetReminders()
            updateTimer()
        }
        guard running else { hideShield(); return }
        // Browser Apple Events can dispatch a newer app-switch notification
        // before the original read returns. Only its latest result is current.
        captureRevision &+= 1
        let revision = captureRevision
        let idleFor = activitySource == nil ? Capture.idle : 0
        let threshold = Double(preferences.idleMinutes * 60)
        idle = idleFor >= threshold
        var value = idle ? nil : (activitySource ?? capture.read)(preferences)
        guard revision == captureRevision, running else { return }
        warning = idle ? nil : capture.warning
        if let activity = value, session == .focus, preferences.shieldEnabled == true,
           focusPolicy.shouldCover(activity, at: now, domains: preferences.shieldDomains ?? [], overrides: categories),
           shield.cover(activity) {
            blockedHost = activity.domain
            value = nil
        } else {
            hideShield()
        }
        if let issue = focusIssueID, let activity = value, activity.issueID == nil,
           ActivityCategory.detect(activity, overrides: categories) == .development {
            value?.issueID = issue
        }
        let interval = recorder.observe(value, at: now, idleFor: idleFor, threshold: threshold)
        current = value
        if let interval {
            commit(interval)
            if running && !idle { checkReminder(interval) }
        }
        if idle { resetReminders() }
    }

    private func resetReminders() {
        reminders = ReminderEngine()
        suggestion = nil
    }

    private func hideShield() {
        if blockedHost != nil { shield.hide(); blockedHost = nil }
    }

    private func resetFocus() {
        hideShield()
        focusPolicy = FocusPolicy()
        focusIssueID = nil
    }

    func allowSite() {
        guard let blockedHost else { return }
        focusPolicy.allow(blockedHost, at: Date())
        hideShield()
        tick()
    }

    private func checkReminder(_ block: Block) {
        guard preferences.reminders == true else { return }
        let category = ActivityCategory.detect(block.activity, overrides: categories)
        guard let hint = reminders.observe(block, category: category,
                                          restAfter: Double(preferences.restAfterMinutes ?? 45) * 60,
                                          distractAfter: Double(preferences.distractionMinutes ?? 2) * 60)
        else { return }
        guard hint != .rest || session == nil else { return }
        suggestion = hint
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let note = UNMutableNotificationContent()
        note.title = "Tracker"
        note.body = hint.message
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "suggestion", content: note, trigger: nil))
    }

    private func commit(_ interval: Block) {
        do {
            try history?.append(interval)
            considerDomain(interval.activity)
            hasHistory = true
            if let previousRange, interval.end > previousRange.start, interval.start < previousRange.end {
                previousBlocks = try history?.blocks(in: previousRange) ?? []
            }
            if interval.end >= range.start, interval.start < range.end { refresh() }
            else if interval.end > todayRange.start, interval.start < todayRange.end { try reloadToday() }
        } catch { fail(error) }
    }

    private func finishInterval(until cutoff: Date? = nil) {
        captureRevision &+= 1
        hideShield()
        if let b = recorder.observe(nil, at: Date(), idleFor: activitySource == nil ? Capture.idle : 0,
                                    threshold: Double(preferences.idleMinutes * 60)) {
            let end = min(b.end, cutoff ?? scheduleState.shift?.end ?? b.end)
            if b.start < end { commit(Block(start: b.start, end: end, activity: b.activity)) }
        }
        recorder.reset()
        current = nil
    }

    private func installObservers() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(switched), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        let pairs = [(NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification),
                     (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification),
                     (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification)]
        for (start, end) in pairs {
            center.addObserver(self, selector: #selector(suspend(_:)), name: start, object: nil)
            center.addObserver(self, selector: #selector(resume(_:)), name: end, object: nil)
        }
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(self, selector: #selector(suspend(_:)), name: .init("com.apple.screenIsLocked"), object: nil)
        distributed.addObserver(self, selector: #selector(resume(_:)), name: .init("com.apple.screenIsUnlocked"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(quit), name: NSApplication.willTerminateNotification, object: nil)
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(calendarChanged), name: name, object: nil)
        }
    }

    @objc private func switched() { if running { tick() } }
    @objc private func quit() {
        if enabled { finishInterval() }
        cancelSession(resumeTracking: false)
    }
    @objc private func suspend(_ note: Notification) {
        if running { finishInterval() }
        resetReminders()
        suspended.insert(note.name.rawValue)
    }
    @objc private func resume(_ note: Notification) {
        let start: Notification.Name
        switch note.name {
        case NSWorkspace.didWakeNotification: start = NSWorkspace.willSleepNotification
        case NSWorkspace.screensDidWakeNotification: start = NSWorkspace.screensDidSleepNotification
        case NSWorkspace.sessionDidBecomeActiveNotification: start = NSWorkspace.sessionDidResignActiveNotification
        default: start = .init("com.apple.screenIsLocked")
        }
        suspended.remove(start.rawValue)
        tick()
    }

    private func populateExample() throws {
        preferences.projects = ["Atlas Mobile", "North Studio", "Orbit Web"]
        day = Period.week.interval(for: Date()).start
        followingToday = false
        let rows: [(Int,Int,String,String,Int)] = [
            (0,64,"Android Studio","",0),(64,19,"Google Chrome","github.com",0),
            (83,12,"Slack","",0),(108,57,"Figma","",1),(165,22,"Zoom","",1),
            (187,8,"Google Chrome","reddit.com",1),
            (240,42,"Google Chrome","github.com",-1),(282,30,"Android Studio","",0),
            (312,48,"Code","",2),(375,42,"Code","",2),(417,21,"Google Chrome","localhost",2),
            (438,42,"Android Studio","",0)
        ]
        let monday = Period.week.interval(for: day).start
        for i in -7...6 where i != -2 && i != -1 && i < 5 {
            let start = Calendar.current.date(byAdding: .day, value: i, to: monday)!.addingTimeInterval(9 * 3600)
            let count = rows.count - abs(i * 3) % 5 - (i < 0 ? 1 : 0)
            for (minute, duration, app, host, project) in rows.prefix(count) {
                let activity = Activity(app: app, bundle: app, domain: host,
                                        project: project < 0 ? "" : preferences.projects[project])
                let time = start.addingTimeInterval(Double(minute * 60))
                try history?.append(Block(start: time, end: time + Double(duration * 60), activity: activity))
            }
        }
    }
}
