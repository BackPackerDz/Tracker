import XCTest
@testable import TrackerCore

final class DigestTests: XCTestCase {
    private let morning = Calendar.current.startOfDay(for: Date()).addingTimeInterval(9 * 3600)

    /// Builds consecutive blocks. A nil name leaves an untracked gap.
    private func day(_ entries: [(String?, Double)]) -> [Block] {
        var time = morning
        var blocks: [Block] = []
        for (name, seconds) in entries {
            if let name {
                blocks.append(Block(id: Int64(blocks.count + 1), start: time, end: time + seconds, activity: Activity(app: name)))
            }
            time += seconds
        }
        return blocks
    }

    private func group(_ blocks: [Block], gap: Double = 300, minimum: Double = 300) -> [Stretch<String>] {
        Stretch.group(blocks, gap: gap, minimum: minimum) { $0.activity.app }
    }

    func testShortDetoursStayInsideTheStretchTheyInterrupt() {
        let blocks = day([("Editor", 900), ("Chat", 20), ("Editor", 600), ("Chat", 40), ("Editor", 300)])
        let result = group(blocks)
        XCTAssertEqual(result.map(\.key), ["Editor"])
        XCTAssertEqual(result[0].blocks, blocks)
        XCTAssertEqual(result[0].seconds, 1860)
        XCTAssertEqual(result[0].start, blocks.first?.start)
        XCTAssertEqual(result[0].end, blocks.last?.end)
    }

    func testLongRunsAndBreaksStartNewStretches() {
        let result = group(day([("Editor", 900), ("Chat", 400), ("Editor", 900), (nil, 301), ("Editor", 60)]))
        XCTAssertEqual(result.map(\.key), ["Editor", "Chat", "Editor", "Editor"])
        // A lone visit after a break has no neighbor to join and must remain visible.
        XCTAssertEqual(result.last?.seconds, 60)
        XCTAssertEqual(group(day([("Editor", 60), (nil, 300), ("Editor", 60)])).count, 1)
    }

    func testDominantKeyComesFromTotalTimeInsteadOfTheFirstVisit() {
        let pair: [(String?, Double)] = [("Chat", 5), ("Editor", 14)]
        let flicker = Array(repeating: pair, count: 40).flatMap { $0 }
        let result = group(day(flicker))
        XCTAssertEqual(result.map(\.key), ["Editor"])
        XCTAssertEqual(result[0].blocks.count, 80)
    }

    func testCrowdedDayKeepsEveryBlockAndSecondExactlyOnce() {
        let names = ["Editor", "Chat", "Browser", "Mail", "Terminal"]
        var entries: [(String?, Double)] = []
        for index in 0..<1500 {
            if index % 211 == 210 {
                entries.append((nil, 900))
            } else {
                let name = names[(index * index + index / 9) % 5]
                entries.append((name, Double(3 + (index * 37) % 55)))
            }
        }
        let blocks = day(entries)
        for minimum in [0, 60, 300, 3600] as [Double] {
            let result = group(blocks, minimum: minimum)
            XCTAssertEqual(result.flatMap(\.blocks), blocks)
            XCTAssertEqual(result.reduce(0) { $0 + $1.seconds }, Summary(blocks).active, accuracy: 0.001)
            XCTAssertEqual(Set(result.map(\.id)).count, result.count)
        }
        XCTAssertLessThan(group(blocks).count, 60)
        XCTAssertTrue(group([]).isEmpty)
    }

    func testMidnightEndsAStretch() {
        let midnight = Calendar.current.startOfDay(for: Date())
        let editor = Activity(app: "Editor")
        let result = group([Block(id: 1, start: midnight - 600, end: midnight, activity: editor),
                            Block(id: 2, start: midnight, end: midnight + 600, activity: editor)])
        XCTAssertEqual(result.map(\.id), [1, 2])
    }

    func testDaysFollowTheLocalCalendarWhenTheClocksChange() {
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = TimeZone(identifier: "Europe/Paris")!
        func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            paris.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
        }
        // March 29 lasts 23 hours there and October 25 lasts 25.
        for (month, day) in [(3, 29), (10, 25)] {
            let starts = [at(month, day - 1, 23, 50), at(month, day, 0), at(month, day, 23, 50), at(month, day + 1, 0)]
            let blocks = starts.enumerated().map {
                Block(id: Int64($0.offset), start: $0.element, end: $0.element + 600, activity: Activity(app: "Editor"))
            }
            // A gap as long as a day leaves midnight as the only reason to split.
            let result = Stretch.group(blocks, gap: 90000, minimum: 0, calendar: paris) { $0.activity.app }
            XCTAssertEqual(result.map { $0.blocks.map(\.id) }, [[0], [1, 2], [3]])
            XCTAssertEqual(blocks.dayCount(calendar: paris), 3)
        }
        XCTAssertEqual([Block]().dayCount(), 0)
    }

    func testSlicesShareABlockAcrossTheirBoundariesWithoutChangingTheTotal() {
        let blocks = day([("Xcode", 90), ("Slack", 30), (nil, 60), ("Reddit", 60)])
        let range = DateInterval(start: morning, duration: 240)
        let slices = Pulse.slices(blocks, in: range, count: 4, categories: CategoryIndex())
        XCTAssertEqual(slices.map(\.focus), [60, 30, 0, 0])
        XCTAssertEqual(slices.map(\.neutral), [0, 30, 0, 0])
        XCTAssertEqual(slices.map(\.distraction), [0, 0, 0, 60])
        let shifted = DateInterval(start: morning + 45, duration: 30)
        XCTAssertEqual(Pulse.slices(blocks, in: shifted, count: 3, categories: CategoryIndex()).map(\.active), [10, 10, 10])
        XCTAssertTrue(Pulse.slices(blocks, in: range, count: 0, categories: CategoryIndex()).isEmpty)
    }

    func testDepthRisesWithFocusAndFallsFasterWithDistractions() {
        // Average depth of each minute.
        func depth(_ entries: [(String?, Double)]) -> [Double] {
            let blocks = day(entries)
            let minutes = Int((blocks.last!.end.timeIntervalSince(morning) / 60).rounded(.up))
            return Pulse.slices(blocks, in: DateInterval(start: morning, duration: Double(minutes * 60)), count: minutes,
                                categories: CategoryIndex()).map { $0.active > 0 ? $0.depth / $0.active : 0 }
        }
        let focus = depth([("Xcode", 1200)])
        XCTAssertEqual(focus[0], 0.5 / 15, accuracy: 0.0001)
        XCTAssertEqual(focus[14], 14.5 / 15, accuracy: 0.0001)
        XCTAssertEqual(focus[19], 1, accuracy: 0.0001)

        let chat = depth([("Xcode", 900), ("Slack", 600)])
        XCTAssertEqual(chat[15], 1 - 1.0 / 15, accuracy: 0.0001)
        XCTAssertEqual(chat[23], 0, accuracy: 0.0001)
        let scroll = depth([("Xcode", 900), ("Reddit", 600)])
        XCTAssertEqual(scroll[15], 1 - 2.0 / 15, accuracy: 0.0001)
        XCTAssertEqual(scroll[19], 0, accuracy: 0.0001)

        // A brief gap keeps the level. Leaving the Mac restarts it.
        XCTAssertGreaterThan(depth([("Xcode", 900), (nil, 30), ("Xcode", 90)])[15], 0.99)
        XCTAssertEqual(depth([("Xcode", 900), (nil, 60), ("Xcode", 60)])[16], 0.5 / 15, accuracy: 0.0001)
    }

    func testDepthAccountsForActivityOutsideTheRangeAndTheFilter() {
        let blocks = day([("Xcode", 900), ("Slack", 60), ("Xcode", 60)])
        let everything = Pulse.slices(blocks, in: DateInterval(start: morning, duration: 1020), count: 17, categories: CategoryIndex())
        let recent = Pulse.slices(blocks, in: DateInterval(start: morning + 900, duration: 120), count: 2, categories: CategoryIndex())
        XCTAssertEqual(recent, Array(everything.suffix(2)))
        let code = Pulse.slices(blocks, in: DateInterval(start: morning, duration: 1020), count: 17, categories: CategoryIndex()) {
            $0.activity.app == "Xcode"
        }
        XCTAssertEqual(code[15], Pulse())
        XCTAssertEqual(code[16], everything[16])
    }

    func testSourcesCombineVisitsAndKeepEveryIdentifier() {
        let result = SourceTotal.ranked(day([("Editor", 60), ("Chat", 100), ("Editor", 90), ("Mail", 100)]))
        XCTAssertEqual(result.map(\.id), ["Editor", "Chat", "Mail"])
        XCTAssertEqual(result[0].seconds, 150)
        XCTAssertEqual(result[0].ids, [1, 3])
        XCTAssertEqual(result[0].visits, 2)
    }
}
