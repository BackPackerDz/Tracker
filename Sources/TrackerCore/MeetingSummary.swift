import Foundation

/// Scheduled time is separate from observed activity. A calendar entry does
/// not imply attendance, and simultaneous invitations only count once.
public struct MeetingSummary {
    public let events: [DateInterval]
    public let scheduled: TimeInterval
    public let tracked: TimeInterval

    public init(slots: [DateInterval], during range: DateInterval, blocks: [Block]) {
        events = slots.compactMap { $0.intersection(with: range) }
            .filter { $0.duration > 0 }.sorted { $0.start < $1.start }
        var spans: [DateInterval] = []
        for event in events {
            if let last = spans.last, last.end >= event.start {
                spans[spans.count - 1] = DateInterval(start: last.start, end: max(last.end, event.end))
            } else {
                spans.append(event)
            }
        }
        scheduled = spans.reduce(0) { $0 + $1.duration }
        // History returns non-overlapping blocks in chronological order.
        var index = 0
        var seconds: TimeInterval = 0
        for block in blocks {
            while index < spans.count && spans[index].end <= block.start { index += 1 }
            for span in spans.dropFirst(index) {
                if span.start >= block.end { break }
                seconds += block.clipped(to: span)?.seconds ?? 0
            }
        }
        tracked = seconds
    }

    public func currentOrNext(at now: Date) -> DateInterval? {
        events.first { $0.end > now }
    }
}
