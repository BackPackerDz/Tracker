import AppKit
import Observation
import TrackerCore
import UserNotifications

enum Session: String {
    case focus = "Focus", rest = "Pause"
}

@MainActor @Observable
final class TrackerModel: NSObject {
    private let capture = Capture()
    private var recorder = Recorder()
    private var history: History?
    private var timer: Timer?
    private var suspended = Set<String>()
    private var followingToday = true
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

    init(sample: Bool = false, store: History? = nil) {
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
                byProject = !preferences.projects.isEmpty
                installObservers()
            }
            refresh()
            if sample { selectedID = blocks.first(where: { $0.activity.project.isEmpty })?.id }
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
        if sample { return "Exemple" }
        if !enabled { return "Suivi en pause" }
        if session == .rest { return "Pause en cours" }
        if idle || !suspended.isEmpty { return "Inactif" }
        return "Suivi actif"
    }
    var countdown: String { String(format: "%02d:%02d", remaining/60, remaining%60) }
    var ready: Bool { history != nil && failure == nil }
    var showsWelcome: Bool { !sample && !enabled && !hasHistory && isToday }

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
        if enabled { tick() }
        updateTimer()
    }

    func update(_ edit: (inout Preferences) -> Void) {
        if running { finishInterval() }
        var copy = preferences
        edit(&copy)
        do {
            try history?.save(copy)
            preferences = copy
            warning = nil
            if running { tick() }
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
        enabled = false
        recorder.reset()
        current = nil
        sourceOrder = []
        selectedID = nil
        filter = nil
        idle = false
        warning = nil
        updateTimer()
        do { try history?.clear(); refresh() } catch { fail(error) }
    }

    func startSession(_ kind: Session) {
        guard !sample else { return }
        cancelSession(resumeTracking: kind != .rest)
        if kind == .rest { finishInterval() }
        session = kind
        remaining = 60 * (kind == .focus ? preferences.focusMinutes : preferences.breakMinutes)
        deadline = Date().addingTimeInterval(Double(remaining))
        updateTimer()
        let end = deadline
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            guard granted else { return }
            Task { @MainActor in
                guard let self, self.deadline == end, let end, end.timeIntervalSinceNow > 1 else { return }
                let note = UNMutableNotificationContent()
                note.title = kind == .focus ? "Session terminée" : "Fin de la pause"
                note.body = kind == .focus ? "C’est le moment de faire une pause." : "Prêt pour une nouvelle session ?"
                note.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, end.timeIntervalSinceNow), repeats: false)
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "session", content: note, trigger: trigger))
            }
        }
    }

    func cancelSession(resumeTracking: Bool = true) {
        let wasResting = session == .rest
        if !sample, Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["session"])
        }
        session = nil
        deadline = nil
        finished = nil
        remaining = 0
        // Start a fresh interval now, even if tracking stops before the next heartbeat.
        if wasResting && resumeTracking && running { tick() }
        updateTimer()
    }

    private func fail(_ error: Error) {
        enabled = false
        recorder.reset()
        current = nil
        failure = error.localizedDescription
        updateTimer()
    }

    private func refresh() {
        do {
            let result = try history?.blocks(in: range) ?? []
            hasHistory = result.isEmpty ? try history?.hasActivity() == true : true
            if result != blocks {
                blocks = result
                var known = Set(sourceOrder)
                for b in result where known.insert(b.activity.source).inserted { sourceOrder.append(b.activity.source) }
            }
        } catch { fail(error) }
    }

    private func updateTimer() {
        let interval = session == nil ? 3.0 : 1.0
        if !enabled && session == nil { timer?.invalidate(); timer = nil; return }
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
                self.deadline = nil
                if NSApp.isActive { NSSound.beep() }
                updateTimer()
            }
        }
        tick()
    }

    private func tick() {
        if followingToday && !Calendar.current.isDateInToday(day) { navigate(to: Date()) }
        guard running else { return }
        let now = Date()
        let idleFor = Capture.idle
        let threshold = Double(preferences.idleMinutes * 60)
        idle = idleFor >= threshold
        let value = idle ? nil : capture.read(preferences)
        if value != nil || capture.warning != nil { warning = capture.warning }
        let interval = recorder.observe(value, at: now, idleFor: idleFor, threshold: threshold)
        current = value
        if let interval { commit(interval) }
    }

    private func commit(_ interval: Block) {
        do {
            try history?.append(interval)
            hasHistory = true
            if interval.end >= range.start, interval.start < range.end { refresh() }
        } catch { fail(error) }
    }

    private func finishInterval() {
        if let b = recorder.observe(nil, at: Date(), idleFor: Capture.idle,
                                    threshold: Double(preferences.idleMinutes * 60)) { commit(b) }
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
    }

    @objc private func switched() { if running { tick() } }
    @objc private func quit() {
        if enabled { finishInterval() }
        cancelSession(resumeTracking: false)
    }
    @objc private func suspend(_ note: Notification) {
        if running { finishInterval() }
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
        preferences.projects = ["Atlas Mobile", "Studio Nord", "Orbit Web"]
        day = Period.week.interval(for: Date()).start
        followingToday = false
        let rows: [(Int,Int,String,String,Int)] = [
            (0,64,"Android Studio","",0),(64,19,"Google Chrome","github.com",0),
            (83,12,"Slack","",0),(108,57,"Figma","",1),(165,30,"Calendar","",1),
            (240,42,"Google Chrome","github.com",-1),(282,30,"Android Studio","",0),
            (312,48,"Code","",2),(375,42,"Code","",2),(417,21,"Google Chrome","localhost",2),
            (438,42,"Android Studio","",0)
        ]
        let monday = Period.week.interval(for: day).start
        for i in -7...6 where i != -2 && i != -1 && i < 5 {
            let start = Calendar.current.date(byAdding: .day, value: i, to: monday)!.addingTimeInterval(9 * 3600)
            for (minute, duration, app, host, project) in rows.prefix(11 - abs(i * 3) % 5) {
                let activity = Activity(app: app, bundle: app, domain: host,
                                        project: project < 0 ? "" : preferences.projects[project])
                let time = start.addingTimeInterval(Double(minute * 60))
                try history?.append(Block(start: time, end: time + Double(duration * 60), activity: activity))
            }
        }
    }
}
