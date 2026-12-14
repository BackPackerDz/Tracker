import XCTest
import TrackerCore
@testable import Tracker

final class TrackerAppTests: XCTestCase {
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
