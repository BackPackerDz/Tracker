import Foundation

/// Local calendar weekdays (Sunday = 1). An overnight shift belongs to its start day.
public struct WorkSchedule: Codable, Equatable, Sendable {
    public var weekdays: Set<Int>
    public var startMinute: Int
    public var endMinute: Int

    public init(weekdays: Set<Int> = [2,3,4,5,6], startMinute: Int = 540, endMinute: Int = 1080) {
        self.weekdays = weekdays
        self.startMinute = startMinute
        self.endMinute = endMinute
    }

    public func shift(at date: Date, calendar: Calendar = .current) -> DateInterval? {
        guard startMinute != endMinute, (0..<1440).contains(startMinute),
              (0..<1440).contains(endMinute) else { return nil }
        let today = calendar.startOfDay(for: date)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        for day in startMinute > endMinute ? [yesterday, today] : [today] {
            guard weekdays.contains(calendar.component(.weekday, from: day)),
                  let last = calendar.date(byAdding: .day, value: startMinute > endMinute ? 1 : 0, to: day),
                  let start = calendar.date(bySettingHour: startMinute / 60, minute: startMinute % 60, second: 0, of: day),
                  let end = calendar.date(bySettingHour: endMinute / 60, minute: endMinute % 60, second: 0, of: last),
                  start <= date, date < end else { continue }
            return DateInterval(start: start, end: end)
        }
        return nil
    }
}

/// Apply automation only on transitions. A manual pause lasts until the next shift.
public struct ScheduleState {
    public private(set) var shift: DateInterval?
    private var schedule: WorkSchedule?
    public init() {}

    public mutating func transition(to newSchedule: WorkSchedule?, at date: Date,
                                    calendar: Calendar = .current) -> Bool? {
        let next = newSchedule?.shift(at: date, calendar: calendar)
        defer { shift = next; schedule = newSchedule }
        guard newSchedule != nil, newSchedule != schedule || next != shift else { return nil }
        return next != nil
    }
}
