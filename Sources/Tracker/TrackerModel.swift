import AppKit
import Observation
import TrackerCore
import UserNotifications

enum Session: String {
    case focus = "Focus", rest = "Break"
}

private enum StorageError: LocalizedError {
    case queueFull
    var errorDescription: String? { "History is still busy. Tracking paused to limit unsaved activity." }
}

@MainActor @Observable
final class TrackerModel: NSObject {
    private let capture = Capture()
    private let activitySource: ((Preferences) -> Activity?)?
    private let idleSource: () -> TimeInterval
    let meetingCalendar = MeetingCalendar()
    @ObservationIgnored private lazy var shield = FocusShield(model: self)
    @ObservationIgnored private var focusPolicy = FocusPolicy()
    private(set) var blockedHost: String?
    private(set) var focusIssueID: String?
    private var recorder = Recorder()
    @ObservationIgnored private var captureRevision: UInt = 0
    private var history: History?
    private(set) var storageInitialized = false
    private let classifier: DomainClassifier
    private(set) var classificationTask: Task<Void, Never>?
    @ObservationIgnored private var pendingDomains = Set<String>()
    @ObservationIgnored private var staleDomains = Set<String>()
    private(set) var classificationFailures = Set<String>()
    private(set) var inferred: [String: ActivityCategory] = [:]
    private(set) var categories: [String: ActivityCategory] = [:]
    private var timer: Timer?
    @ObservationIgnored private var trackingActivity: NSObjectProtocol?
    @ObservationIgnored private var pendingWrites: [Block] = []
    @ObservationIgnored private var waitingForInputSince: Date?
    private(set) var storageWarning: String?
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
    private(set) var enabled = false
    private(set) var idle = false
    private(set) var warning: String?
    private(set) var current: Activity?
    private(set) var session: Session?
    private var deadline: Date?
    private(set) var remaining = 0
    var finished: Session?
    var failure: String?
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
         idleSource: (() -> TimeInterval)? = nil, activitySource: ((Preferences) -> Activity?)? = nil) {
        self.activitySource = activitySource
        self.idleSource = idleSource ?? { activitySource == nil ? Capture.idle : 0 }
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
                preferences.normalizeDomainRules()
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
            storageInitialized = true
            refresh()
            classifyVisibleDomains()
            if !sample {
                enabled = preferences.schedule == nil && preferences.trackAtLaunch == true && ready
                tick()
                updateTimer()
            }
        } catch { fail(error) }
    }

    var range: DateInterval { period.interval(for: day) }
    var isToday: Bool { range.contains(Date()) && Date() < range.end }
    var canAdvance: Bool { range.end <= latest }
    private var latest: Date { sample ? SampleData.week.end - 1 : Date() }
    var visible: [Block] {
        guard let filter else { return blocks }
        return blocks.filter { byProject ? $0.activity.project == filter : $0.activity.source == filter }
    }
    var running: Bool { enabled && session != .rest && suspended.isEmpty }
    var status: String {
        if sample { return "Demo" }
        if !enabled { return "Paused" }
        if session == .rest { return "On a break" }
        if idle || !suspended.isEmpty { return "Idle" }
        return "Tracking"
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
        day = min(value, latest)
        followingToday = isToday
        filter = nil
        refresh()
        classifyVisibleDomains()
    }

    func step(_ offset: Int) {
        navigate(to: Calendar.current.date(byAdding: .day, value: offset * (period == .week ? 7 : 1), to: day)!)
    }

    func toggleTracking() {
        guard !sample, ready else { return }
        waitingForInputSince = nil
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
        copy.normalizeDomainRules()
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

    /// Replace the selection, or add to it. Choosing the same activity again clears it.
    func select(_ ids: [Int64], extending: Bool = false) {
        let chosen = Set(ids), current = Set(selection)
        if chosen.isSubset(of: current), extending || chosen.count == current.count {
            selection.removeAll { chosen.contains($0) }
        } else {
            selection = extending ? selection + ids.filter { !current.contains($0) } : ids
        }
    }

    /// Focus the whole screen on one project or one source. The same choice again shows everything.
    func show(only name: String, byProject project: Bool) {
        let clears = filter == name && byProject == project
        byProject = project
        filter = clears ? nil : name
    }

    func assign(_ id: Int64, to project: String) {
        assign([id], to: project)
    }

    func assign(_ ids: [Int64], to project: String) {
        do {
            try history?.assign(ids, project: project)
            if byProject { filter = nil }
            selection = []
            refresh()
        } catch { fail(error) }
    }

    func clear() {
        cancelSession(resumeTracking: false)
        pendingWrites.removeAll()
        storageWarning = nil
        forgetInferences()
        enabled = false
        previousRange = nil
        recorder.reset()
        current = nil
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
        waitingForInputSince = nil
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

    func retryStorage() {
        guard storageInitialized, let history else { return }
        do {
            _ = try history.hasActivity()
            failure = nil
            flushWrites()
            previousRange = nil
            refresh()
            updateTimer()
        } catch { fail(error) }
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
            if result != blocks { blocks = result }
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

    private func updateActivity() {
        let active = running && !idle && !sample && activitySource == nil
        if active && trackingActivity == nil {
            trackingActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                                      reason: "Track foreground activity")
        } else if !active, let trackingActivity {
            ProcessInfo.processInfo.endActivity(trackingActivity)
            self.trackingActivity = nil
        }
    }

    private func updateTimer() {
        updateActivity()
        let retrying = ready && (!pendingWrites.isEmpty || storageWarning != nil)
        let interval = session != nil ? 1.0 : (enabled || retrying ? 3.0 : 10.0)
        if !enabled && !retrying && session == nil && (preferences.schedule == nil || !ready || sample) {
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

    @objc func heartbeat() {
        if ready && (!pendingWrites.isEmpty || storageWarning != nil) { flushWrites() }
        if let deadline {
            remaining = max(0, Int(ceil(deadline.timeIntervalSinceNow)))
            if remaining == 0 {
                if session == .rest { waitingForInputSince = deadline }
                finished = session
                session = nil
                resetFocus()
                self.deadline = nil
                if NSApp?.isActive == true { NSSound.beep() }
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
        let idleFor = idleSource()
        let threshold = Double(preferences.idleMinutes * 60)
        if let end = waitingForInputSince, now - idleFor >= end { waitingForInputSince = nil }
        idle = waitingForInputSince != nil || idleFor >= threshold
        updateActivity()
        var value = idle ? nil : (activitySource ?? capture.read)(preferences)
        guard revision == captureRevision, running else { return }
        warning = capture.warning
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
        guard pendingWrites.count < 300 else {
            fail(StorageError.queueFull)
            return
        }
        pendingWrites.append(interval)
        if pendingWrites.count == 1 { flushWrites() }
    }

    /// Retain a bounded backlog across a short SQLite lock, even on manual pause.
    private func flushWrites() {
        guard let history else { return }
        do {
            while let interval = pendingWrites.first {
                let row = try history.append(interval)
                pendingWrites.removeFirst()
                if let row {
                    hasHistory = true
                    considerDomain(row.activity)
                    try updateReports(row)
                } else {
                    previousRange = nil
                    refresh()
                }
            }
            if storageWarning != nil {
                storageWarning = nil
                previousRange = nil
                refresh()
                updateTimer()
            }
        } catch let error as HistoryError where error.isBusy {
            storageWarning = "History is busy. Tracker will retry automatically. Keep the app open."
            updateTimer()
        } catch { fail(error) }
    }

    /// Only the final row changes during normal recording. Re-read out-of-order
    /// writes after a clock correction to preserve the overlap rules.
    private func updateReports(_ row: Block) throws {
        func merge(_ items: inout [Block], in period: DateInterval) throws {
            guard let clipped = row.clipped(to: period) else { return }
            if let last = items.last, last.id == clipped.id, last.start == clipped.start {
                items[items.count - 1] = clipped
            } else if let last = items.last, last.end > clipped.start {
                items = try history?.blocks(in: period) ?? []
            } else {
                items.append(clipped)
            }
        }
        if let previousRange, row.end > previousRange.start && row.start < previousRange.end {
            try merge(&previousBlocks, in: previousRange)
        }
        let displayed = range
        if row.end > displayed.start && row.start < displayed.end {
            try merge(&blocks, in: displayed)
        }
        if row.end > todayRange.start && row.start < todayRange.end {
            try merge(&todayBlocks, in: todayRange)
        }
    }

    private func finishInterval(until cutoff: Date? = nil) {
        captureRevision &+= 1
        hideShield()
        if let b = recorder.observe(nil, at: Date(), idleFor: idleSource(),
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
        if !pendingWrites.isEmpty { flushWrites() }
        enabled = false
        updateActivity()
        cancelSession(resumeTracking: false)
    }
    @objc private func suspend(_ note: Notification) {
        if running { finishInterval() }
        resetReminders()
        suspended.insert(note.name.rawValue)
        updateActivity()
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
        preferences.projects = SampleData.projects
        let monday = SampleData.week.start
        day = monday
        followingToday = false
        for week in [1, 0] {
            for weekday in 0..<5 {
                let date = Calendar.current.date(byAdding: .day, value: weekday - 7 * week, to: monday)!
                for block in SampleData.day(weekday, starting: date, week: week) { try history?.append(block) }
            }
        }
    }
}
