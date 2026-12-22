import Foundation

// A real day holds hundreds of short visits. These types turn them into something
// a person can read. They never change, drop or invent recorded time.

/// Resolves each app or site once. A day repeats the same few hundreds of times.
public final class CategoryIndex {
    private struct Source: Hashable {
        let app: String, bundle: String, domain: String
    }
    private let overrides: [String: ActivityCategory]
    private var known: [Source: ActivityCategory] = [:]

    public init(_ overrides: [String: ActivityCategory] = [:]) { self.overrides = overrides }

    public subscript(activity: Activity) -> ActivityCategory {
        let source = Source(app: activity.app, bundle: activity.bundle, domain: activity.domain)
        if let category = known[source] { return category }
        let category = ActivityCategory.detect(activity, overrides: overrides)
        known[source] = category
        return category
    }
}

/// Consecutive activity with one dominant key, such as a project or a category.
/// Short detours stay inside with their own blocks, so totals remain exact.
public struct Stretch<Key: Hashable>: Identifiable {
    public let key: Key
    public let blocks: [Block]
    public let seconds: TimeInterval

    public var id: Int64 { blocks[0].id }
    public var start: Date { blocks[0].start }
    public var end: Date { blocks[blocks.count - 1].end }

    /// Input is chronological, non-overlapping activity from History.
    /// - Parameters:
    ///   - gap: Untracked time that always ends a stretch. Midnight does too.
    ///   - minimum: A shorter run joins its longer neighbor.
    public static func group(_ blocks: [Block], gap: TimeInterval, minimum: TimeInterval,
                             calendar: Calendar = .current, by key: (Block) -> Key) -> [Stretch] {
        var result: [Stretch] = []
        var runs: [Run] = []
        func flush() {
            for run in settle(runs, minimum: minimum) {
                result.append(Stretch(key: run.key, blocks: Array(blocks[run.range]), seconds: run.seconds))
            }
            runs = []
        }
        // Asking the calendar once per day instead of once per visit makes a busy week several times faster.
        var midnight = Date.distantPast, end = Date.distantPast
        for (index, block) in blocks.enumerated() {
            let changesDay = block.start >= midnight
            if changesDay || block.start.timeIntervalSince(end) > gap { flush() }
            if changesDay { midnight = Period.day.interval(for: block.start, calendar: calendar).end }
            end = block.end
            push(Run(range: index..<(index + 1), key: key(block), seconds: block.seconds), onto: &runs)
        }
        flush()
        return result
    }

    private struct Run {
        var range: Range<Int>
        var key: Key
        var seconds: TimeInterval
        // An array keeps first-seen order, so equal totals always resolve the same way.
        var totals: [(key: Key, seconds: TimeInterval)]

        init(range: Range<Int>, key: Key, seconds: TimeInterval) {
            self.range = range
            self.key = key
            self.seconds = seconds
            totals = [(key, seconds)]
        }

        func joined(with next: Run) -> Run {
            var run = self
            run.range = range.lowerBound..<next.range.upperBound
            run.seconds += next.seconds
            for total in next.totals {
                if let index = run.totals.firstIndex(where: { $0.key == total.key }) {
                    run.totals[index].seconds += total.seconds
                } else {
                    run.totals.append(total)
                }
            }
            run.key = run.totals.max { $0.seconds < $1.seconds }!.key
            return run
        }
    }

    private static func push(_ run: Run, onto runs: inout [Run]) {
        var run = run
        while let last = runs.last, last.key == run.key { run = runs.removeLast().joined(with: run) }
        runs.append(run)
    }

    /// Absorb the shortest runs first with a rising limit. Each pass is linear.
    private static func settle(_ initial: [Run], minimum: TimeInterval) -> [Run] {
        var runs = initial
        var limit = min(minimum, 4)
        while runs.count > 1 {
            let count = runs.count
            runs = absorb(runs, shorterThan: limit)
            if limit >= minimum && runs.count == count { break }
            limit = min(minimum, limit * 2)
        }
        return runs
    }

    private static func absorb(_ runs: [Run], shorterThan limit: TimeInterval) -> [Run] {
        var queue = runs
        var result: [Run] = []
        for index in queue.indices {
            let run = queue[index]
            let before = result.last?.seconds ?? -1
            let after = index + 1 < queue.count ? queue[index + 1].seconds : -1
            if run.seconds < limit, max(before, after) >= 0 {
                if after > before { queue[index + 1] = run.joined(with: queue[index + 1]) }
                else { push(result.removeLast().joined(with: run), onto: &result) }
            } else {
                push(run, onto: &result)
            }
        }
        return result
    }
}

extension Sequence where Element == Block {
    /// How many calendar days have activity. Input is chronological.
    public func dayCount(calendar: Calendar = .current) -> Int {
        var count = 0
        var midnight = Date.distantPast
        for block in self where block.start >= midnight {
            count += 1
            midnight = Period.day.interval(for: block.start, calendar: calendar).end
        }
        return count
    }
}

/// One slice of a range. How long each kind of activity lasted, and how deep the focus was.
public struct Pulse: Equatable, Sendable {
    public var focus: TimeInterval = 0
    public var neutral: TimeInterval = 0
    public var distraction: TimeInterval = 0
    /// Active seconds weighted by focus depth. Equal to `active` when the slice is fully deep.
    public var depth: TimeInterval = 0
    public var active: TimeInterval { focus + neutral + distraction }

    public init() {}

    /// Depth rises over 15 minutes of focus. It falls twice as fast during other
    /// activity, four times as fast during distractions, and restarts after a break.
    private static func rate(_ kind: ActivityCategory.Kind) -> Double {
        switch kind {
        case .focus: 1 / Productivity.threshold
        case .neutral: -2 / Productivity.threshold
        case .distraction: -4 / Productivity.threshold
        }
    }

    /// Input is chronological, non-overlapping activity from History. Pass blocks from
    /// before the range too, because depth depends on what came earlier.
    /// - Parameter including: Leaves blocks out of the result without changing the depth of the rest.
    public static func slices(_ blocks: [Block], in range: DateInterval, count: Int, categories: CategoryIndex,
                              including: (Block) -> Bool = { _ in true }) -> [Pulse] {
        guard count > 0, range.duration > 0 else { return [] }
        var slices = Array(repeating: Pulse(), count: count)
        let step = range.duration / Double(count)
        var level = 0.0
        var previous: Date?
        for block in blocks where block.seconds > 0 {
            let kind = categories[block.activity].kind
            let rate = rate(kind)
            if let previous, block.start.timeIntervalSince(previous) > Productivity.grace { level = 0 }
            previous = block.end
            let initial = level
            level = min(1, max(0, initial + rate * block.seconds))
            guard including(block), let part = block.clipped(to: range) else { continue }
            let start = part.start.timeIntervalSince(range.start)
            let end = part.end.timeIntervalSince(range.start)
            let offset = block.start.timeIntervalSince(range.start)
            for index in min(count - 1, Int(start / step))...min(count - 1, Int(end / step)) {
                let first = max(start, Double(index) * step)
                let seconds = min(end, Double(index + 1) * step) - first
                guard seconds > 0 else { continue }
                switch kind {
                case .focus: slices[index].focus += seconds
                case .neutral: slices[index].neutral += seconds
                case .distraction: slices[index].distraction += seconds
                }
                let depth = min(1, max(0, initial + rate * (first - offset)))
                slices[index].depth += area(from: depth, rate: rate, seconds: seconds)
            }
        }
        return slices
    }

    /// The area under a level that moves at a constant rate and stays between zero and one.
    private static func area(from level: Double, rate: Double, seconds: TimeInterval) -> TimeInterval {
        let limit = rate > 0 ? 1.0 : 0
        let ramp = min(seconds, (limit - level) / rate)
        return (level + rate * ramp / 2) * ramp + limit * (seconds - ramp)
    }
}

/// Every visit to one app or site, longest total first.
public struct SourceTotal: Identifiable {
    public let activity: Activity
    public private(set) var seconds: TimeInterval
    public private(set) var ids: [Int64]
    public var id: String { activity.source }
    public var visits: Int { ids.count }

    public static func ranked(_ blocks: [Block]) -> [SourceTotal] {
        var positions: [String: Int] = [:]
        var totals: [SourceTotal] = []
        for block in blocks {
            if let index = positions[block.activity.source] {
                totals[index].seconds += block.seconds
                totals[index].ids.append(block.id)
            } else {
                positions[block.activity.source] = totals.count
                totals.append(SourceTotal(activity: block.activity, seconds: block.seconds, ids: [block.id]))
            }
        }
        return totals.sorted { $0.seconds == $1.seconds ? $0.id < $1.id : $0.seconds > $1.seconds }
    }
}
