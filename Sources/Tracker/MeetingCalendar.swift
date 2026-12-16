import EventKit
import Observation
import TrackerCore

/// Read only calendar metadata for the selected source. Do not copy titles,
/// people, links or notes into the tracker database.
@MainActor @Observable
final class MeetingCalendar: NSObject {
    @ObservationIgnored private lazy var store: EKEventStore = {
        let source = EKEventStore()
        NotificationCenter.default.addObserver(self, selector: #selector(eventsChanged(_:)), name: .EKEventStoreChanged, object: source)
        return source
    }()
    private(set) var options: [(id: String, name: String)] = []
    private(set) var slots: [DateInterval] = []
    private(set) var message: String?
    private(set) var requesting = false
    private(set) var authorized = false
    @ObservationIgnored private var selection: String?
    @ObservationIgnored private var ranges: [DateInterval] = []

    func requestAccess() async {
        guard !requesting else { return }
        requesting = true
        defer { requesting = false }
        do {
            if try await store.requestFullAccessToEvents() { loadOptions() }
            else { message = "Allow calendar access in System Settings → Privacy & Security → Calendars." }
        } catch { message = "Calendar access unavailable. Check System Settings → Privacy & Security → Calendars." }
    }

    func loadOptions() {
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        guard authorized else {
            options = []
            slots = []
            if selection != nil { message = "Calendar access is off. Check System Settings → Privacy & Security → Calendars." }
            return
        }
        options = store.calendars(for: .event).map {
            (id: $0.calendarIdentifier, name: "\($0.source.title) · \($0.title)")
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if let selection, !options.contains(where: { $0.id == selection }) {
            message = "This calendar is unavailable. Choose another one."
        } else {
            message = options.isEmpty ? "Add your Google account to Calendar on this Mac." : nil
        }
    }

    @objc nonisolated private func eventsChanged(_ note: Notification) {
        Task { @MainActor [weak self] in
            guard let self, let selection else { return }
            refresh(id: selection, during: ranges, force: true)
        }
    }

    func refresh(id: String?, during requested: [DateInterval], force: Bool = false) {
        guard force || selection != id || ranges != requested || (id != nil && authorized != (EKEventStore.authorizationStatus(for: .event) == .fullAccess)) else { return }
        selection = id
        ranges = requested
        guard let id else { slots = []; message = nil; return }
        loadOptions()
        guard authorized else { return }
        guard let calendar = store.calendar(withIdentifier: id) else {
            message = "This calendar is unavailable. Choose another one."
            slots = []
            return
        }
        slots = requested.flatMap { meetings(in: $0, calendar: calendar) }.sorted { $0.start < $1.start }
    }

    private func meetings(in interval: DateInterval, calendar: EKCalendar) -> [DateInterval] {
        let query = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: [calendar])
        return store.events(matching: query).compactMap { event in
            guard let start = event.startDate, let end = event.endDate, end > start,
                  !event.isAllDay, event.status != .canceled, event.availability != .free,
                  event.attendees?.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) != true else { return nil }
            let guest = event.attendees?.contains { !$0.isCurrentUser } == true
            let hasLink = [event.url?.absoluteString, event.location, event.notes].compactMap { $0?.lowercased() }.contains {
                $0.contains("meet.google.com/") || $0.contains("zoom.us/") || $0.contains("teams.microsoft.com/")
            }
            guard guest || hasLink else { return nil }
            return DateInterval(start: start, end: end).intersection(with: interval)
        }
    }
}
