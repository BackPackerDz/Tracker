import XCTest
import TrackerCore
@testable import Tracker

final class TrackerAppTests: XCTestCase {
    func testSixSecondActivityIsReadableOnTheTimelineAndInTheJournal() throws {
        let start = try XCTUnwrap(Calendar.current.date(from:
            DateComponents(year: 2026, month: 12, day: 14, hour: 18, minute: 1, second: 50)))
        let block = Block(start: start, end: start + 6, activity: Activity(app: "Editor"))
        let scale = TimelineScale(blocks: [block], day: Period.day.interval(for: start))
        XCTAssertEqual(Fmt.span(block), "18:01:50 – 18:01:56")
        XCTAssertLessThan(scale.step, 60)
        XCTAssertGreaterThan(block.seconds / scale.interval.duration, 0.1)
        XCTAssertLessThanOrEqual(scale.interval.start, block.start)
        XCTAssertGreaterThanOrEqual(scale.interval.end, block.end)
        let instant = Block(start: start, end: start + 0.3, activity: block.activity)
        XCTAssertEqual(Fmt.span(instant), "18:01:50")
    }

    func testTimelineStaysWithinTheDayAndIncludesBothEndsOfTheActivity() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let app = Activity(app: "Editor")
        for hours in [23, 24, 25] {
            let day = DateInterval(start: start, duration: Double(hours * 3600))
            let late = Block(start: day.end - 6, end: day.end, activity: app)
            let early = Block(start: day.start, end: day.start + 60, activity: app)
            for blocks in [[early], [late], [early, late]] {
                let scale = TimelineScale(blocks: blocks, day: day)
                XCTAssertGreaterThanOrEqual(scale.interval.start, day.start)
                XCTAssertLessThanOrEqual(scale.interval.end, day.end)
                XCTAssertLessThanOrEqual(scale.ticks.count, 9)
                for block in blocks {
                    XCTAssertLessThanOrEqual(scale.interval.start, block.start)
                    XCTAssertGreaterThanOrEqual(scale.interval.end, block.end)
                }
            }
        }
    }

    @MainActor
    func testPriorDayCanBeReviewedBeforeStartingTracking() async throws {
        let db = try History(path: ":memory:")
        let yesterday = Calendar.current.startOfDay(for: Date()) - 7200
        try db.append(Block(start: yesterday, end: yesterday + 20, activity: Activity(app: "Editor")))
        let model = TrackerModel(store: db)
        XCTAssertFalse(model.enabled)
        XCTAssertTrue(model.blocks.isEmpty)
        XCTAssertFalse(model.showsWelcome, "The welcome view would hide the date controls.")
        model.step(-1)
        XCTAssertEqual(Summary(model.blocks).active, 20)
        XCTAssertFalse(model.enabled)
        model.navigate(to: Date())
        model.clear()
        XCTAssertTrue(model.showsWelcome)
        XCTAssertFalse(try db.hasActivity())
    }

    @MainActor
    func testEditingAFilteredSelectionUpdatesTheWeekWithoutDoubleCounting() async throws {
        let model = TrackerModel(sample: true)
        model.filter = ""
        let unassigned = try XCTUnwrap(model.visible.first)
        let dayTotal = Summary(model.blocks).active
        let newProject = try XCTUnwrap(model.addProject("  Plan  "))
        XCTAssertEqual(model.addProject("plan"), newProject)
        XCTAssertEqual(model.preferences.projects.filter { $0 == "Plan" }.count, 1)
        model.assign(unassigned.id, to: newProject)
        XCTAssertNil(model.filter)
        XCTAssertEqual(model.selected?.activity.project, "Plan")
        XCTAssertEqual(Summary(model.blocks).active, dayTotal)
        model.changePeriod(.week)
        XCTAssertEqual(Summary(model.blocks).projects["Plan"], unassigned.seconds)
        model.byProject = false
        model.filter = unassigned.activity.source
        XCTAssertTrue(model.visible.contains { $0.id == unassigned.id })
        XCTAssertFalse(model.enabled)
    }
}
