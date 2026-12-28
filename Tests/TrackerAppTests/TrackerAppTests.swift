import AppKit
import XCTest
import TrackerCore
@testable import Tracker

final class TrackerAppTests: XCTestCase {
    @MainActor
    func testAppSwitchDuringBrowserCaptureKeepsNewestActivity() throws {
        var switchDuringRead: (() -> Void)?
        let editor = Activity(app: "Editor")
        let model = TrackerModel(store: try History(path: ":memory:"), activitySource: { _ in
            guard let activate = switchDuringRead else { return editor }
            switchDuringRead = nil
            activate()
            return Activity(app: "Chrome", domain: "github.com")
        })
        switchDuringRead = {
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        }
        model.toggleTracking()
        XCTAssertEqual(model.current, editor)
        model.toggleTracking()
        XCTAssertTrue(model.blocks.allSatisfy { $0.activity == editor })
    }

    @MainActor
    func testFirstLaunchStaysQuietUntilTrackingOrWidgetIsRequested() async throws {
        let db = try History(path: ":memory:")
        let model = TrackerModel(store: db, activitySource: { _ in nil })
        XCTAssertTrue(model.showsWelcome)
        XCTAssertFalse(model.shouldShowWidget)
        model.setDemoVisible(true)
        XCTAssertFalse(model.shouldShowWidget)
        model.setDemoVisible(false)
        model.showWidgetHere()
        XCTAssertTrue(model.shouldShowWidget)
        XCTAssertFalse(model.enabled)
        model.toggleTracking()
        XCTAssertTrue(model.shouldShowWidget)
        model.hideWidget()
        model.toggleTracking()
        let reopened = TrackerModel(store: db, activitySource: { _ in nil })
        reopened.toggleTracking()
        XCTAssertFalse(reopened.shouldShowWidget)
        reopened.toggleTracking()
    }

    func testV1SettingsPreserveOptInsAndKeepNewSourcesOff() throws {
        let json = #"{"projects":["Atlas"],"rules":[],"chromeDomains":true,"titleRules":false,"idleMinutes":3,"focusMinutes":35,"breakMinutes":7}"#
        var settings = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
        XCTAssertEqual(settings.projects, ["Atlas"])
        XCTAssertEqual(settings.focusMinutes, 35)
        XCTAssertEqual(Browser.allCases.filter(settings.domainsEnabled), [.chrome])
        XCTAssertNil(settings.schedule)
        XCTAssertNil(settings.reminders)
        XCTAssertNil(settings.trackAtLaunch)
        XCTAssertNil(settings.classifyDomains)
        XCTAssertNil(settings.menuMetric)
        XCTAssertNil(settings.linearEnabled)
        XCTAssertNil(settings.meetingCalendarID)
        XCTAssertNil(settings.shieldEnabled)
        XCTAssertEqual(settings.activeGoal, 480)
        XCTAssertEqual(settings.focusGoal, 240)
        settings.setDomains(true, for: .safari)
        settings.setDomains(false, for: .chrome)
        let db = try History(path: ":memory:")
        try db.save(settings)
        let stored = try XCTUnwrap(db.load(Preferences.self))
        XCTAssertEqual(Browser.allCases.filter(stored.domainsEnabled), [.safari])
    }

    @MainActor
    func testAutomaticStartAndManualPauseSurviveRegularPreferenceChanges() async throws {
        let db = try History(path: ":memory:")
        var prefs = Preferences()
        prefs.trackAtLaunch = true
        try db.save(prefs)
        let model = TrackerModel(store: db)
        XCTAssertTrue(model.enabled)
        model.toggleTracking()
        model.update { $0.focusMinutes = 40 }
        XCTAssertFalse(model.enabled)
        model.update { $0.schedule = WorkSchedule(weekdays: []) }
        XCTAssertFalse(model.enabled)
        model.update { $0.schedule = nil; $0.trackAtLaunch = false }
        XCTAssertFalse(TrackerModel(store: db).enabled)
    }

    @MainActor
    func testCategoriesPersistAndRecalculateBothWeeksWithoutEditingHistory() async throws {
        let db = try History(path: ":memory:")
        let start = Period.week.interval(for: Date()).start + 3600
        let before = Calendar.current.date(byAdding: .day, value: -7, to: start)!
        let activity = Activity(app: "ResearchTool", bundle: "example.test", domain: "example.test", project: "Private")
        try db.append(Block(start: before, end: before + 900, activity: activity))
        try db.append(Block(start: start, end: start + 1800, activity: activity))
        let model = TrackerModel(store: db)
        model.changePeriod(.week)
        model.categorize(activity, as: .research)
        let restored = TrackerModel(store: db)
        restored.changePeriod(.week)
        let current = Productivity(restored.blocks, overrides: restored.categories)
        let previous = Productivity(restored.previousBlocks, overrides: restored.categories)
        XCTAssertEqual(current.deepWork, 1800)
        XCTAssertEqual(previous.deepWork, 900)
        XCTAssertEqual(restored.blocks.first?.activity, activity)
        let facts = LocalSummary(report: current, period: .week).facts
        for term in [activity.app, activity.project, activity.domain] { XCTAssertFalse(facts.contains(term)) }
        restored.categorize(activity, as: nil)
        XCTAssertEqual(Productivity(restored.blocks, overrides: restored.categories).deepWork, 0)
        restored.clear()
        XCTAssertTrue(restored.previousBlocks.isEmpty)
    }

    @MainActor
    func testTodayPanelIgnoresDashboardRangeAndReflectsReclassificationAndDeletion() async throws {
        let db = try History(path: ":memory:")
        let day = Calendar.current.startOfDay(for: Date())
        let editor = Activity(app: "Xcode", bundle: "test.editor")
        try db.append(Block(start: day - 600, end: day + 3600, activity: editor))
        try db.append(Block(start: day + 3600, end: day + 3900, activity: Activity(app: "Mail")))
        let model = TrackerModel(store: db)
        model.step(-1)
        model.filter = "Unrelated"
        XCTAssertTrue(model.visible.isEmpty)
        XCTAssertEqual(model.todayReport.active, 3900)
        XCTAssertEqual(model.todayReport.focused, 3600)
        model.navigate(to: day)
        model.changePeriod(.week)
        XCTAssertEqual(model.todayReport.active, 3900)
        model.categorize(editor, as: .entertainment)
        XCTAssertEqual(model.todayReport.focused, 0)
        XCTAssertEqual(model.todayReport.distracted, 3600)
        model.update { $0.menuMetric = .score }
        XCTAssertEqual(try db.load(Preferences.self)?.menuMetric, .score)
        model.step(-1)
        model.clear()
        XCTAssertEqual(model.todayReport.active, 0)
        XCTAssertNil(model.todayReport.score)
    }

    func testDailyGoalsClampProgress() {
        XCTAssertEqual(DailyGoal(seconds: 7200, target: 240).fraction, 0.5)
        XCTAssertEqual(DailyGoal(seconds: 36000, target: 480).fraction, 1)
        XCTAssertEqual(DailyGoal(seconds: 0, target: 0).fraction, 0)
    }

    @MainActor
    func testFocusPinsOnlyUnassignedDevelopmentTimeAndEndsOnCancel() async throws {
        var current = Activity(app: "Xcode", project: "App")
        let model = TrackerModel(store: try History(path: ":memory:"), activitySource: { _ in current })
        model.toggleTracking()
        model.startSession(.focus, issueID: "EX-7")
        XCTAssertNil(model.current?.issueID)
        model.update { $0.linearEnabled = true }
        model.startSession(.focus, issueID: "EX-7")
        XCTAssertEqual(model.current?.issueID, "EX-7")
        XCTAssertEqual(model.current?.project, "App")
        current.issueID = "EX-1"
        model.update { $0.focusMinutes = 45 }
        XCTAssertEqual(model.current?.issueID, "EX-1")
        current = Activity(app: "Slack")
        model.update { $0.focusMinutes = 30 }
        XCTAssertNil(model.current?.issueID)
        current = Activity(app: "Code")
        model.cancelSession()
        XCTAssertNil(model.focusIssueID)
        XCTAssertNil(model.current?.issueID)
        model.toggleTracking()
    }

    func testMenuMetricRespectsTimerAndScoreThreshold() {
        let day = Calendar.current.startOfDay(for: Date())
        let block = Block(start: day, end: day + 3721, activity: Activity(app: "Mail"))
        let report = Productivity([block])
        XCTAssertEqual(MenuMetric.active.title(for: report), "1h02")
        XCTAssertEqual(MenuMetric.focus.title(for: report), "0s")
        XCTAssertEqual(MenuMetric.score.title(for: report), "0/100")
        XCTAssertEqual(MenuMetric.score.title(for: Productivity([])), "—")
        XCTAssertEqual(MenuMetric.active.title(for: report, countdown: "01:02"), "01:02")
        XCTAssertEqual(MenuMetric.icon.title(for: report, countdown: "01:02"), "")
    }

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
    func testSelectingReplacesExtendsAndClears() {
        let model = TrackerModel(sample: true)
        model.select([1, 2])
        model.select([3])
        XCTAssertEqual(model.selection, [3])
        model.select([1, 3, 2], extending: true)
        XCTAssertEqual(model.selection, [3, 1, 2])
        model.select([3, 1], extending: true)
        XCTAssertEqual(model.selection, [2])
        model.select([2])
        XCTAssertTrue(model.selection.isEmpty)
        model.select([1, 2])
        model.select([1])
        XCTAssertEqual(model.selection, [1], "Part of a selection narrows it instead of clearing it.")
        model.select([], extending: true)
        XCTAssertEqual(model.selection, [1], "Command-clicking an empty area keeps the selection.")
        model.select([])
        XCTAssertTrue(model.selection.isEmpty)
    }

    @MainActor
    func testShowingOneProjectOrSourceAgainShowsEverything() throws {
        let model = TrackerModel(sample: true)
        let project = SampleData.projects[0]
        model.show(only: project, byProject: true)
        XCTAssertEqual(Set(model.visible.map(\.activity.project)), [project])
        model.select([try XCTUnwrap(model.visible.first).id])
        model.show(only: "Android Studio", byProject: false)
        XCTAssertEqual(Set(model.visible.map(\.activity.source)), ["Android Studio"])
        XCTAssertTrue(model.selection.isEmpty, "A hidden selection could be reassigned by mistake.")
        model.show(only: "Android Studio", byProject: false)
        XCTAssertNil(model.filter)
        XCTAssertEqual(model.visible.count, model.blocks.count)
    }

    @MainActor
    func testDemoShowsACompleteWeekInThePast() {
        let model = TrackerModel(sample: true)
        XCTAssertFalse(model.blocks.isEmpty)
        XCTAssertTrue(model.canAdvance, "The demo starts on the first day of its week.")
        model.changePeriod(.week)
        XCTAssertEqual(Set(model.blocks.map { Calendar.current.startOfDay(for: $0.start) }).count, 5)
        XCTAssertFalse(model.previousBlocks.isEmpty, "Insights need a week to compare with.")
        XCTAssertFalse(model.canAdvance || model.isToday)
        XCTAssertTrue(model.blocks.allSatisfy { $0.end < Date() })
        model.navigate(to: Date())
        XCTAssertEqual(model.range, SampleData.week)
        XCTAssertEqual(Fmt.heading(model).title, "Last week")
    }

    @MainActor
    func testTimelineLanesStayReadableAtAnyWidthAndLoseNothing() {
        let midnight = Calendar.current.startOfDay(for: Date())
        let blocks = SampleData.denseDay(starting: midnight).enumerated().map {
            Block(id: Int64($0.offset), start: $0.element.start, end: $0.element.end, activity: $0.element.activity)
        }
        let day = Period.day.interval(for: midnight)
        var detail = 0
        for width in [420, 830, 1600] as [CGFloat] {
            let tracks = DayTracks(blocks: blocks, day: day, lanes: [.focus, .projects, .apps], width: width, categories: CategoryIndex())
            XCTAssertEqual(tracks.apps.flatMap(\.blocks).map(\.id), blocks.map(\.id))
            XCTAssertEqual(tracks.pulses.reduce(0) { $0 + $1.active }, Summary(blocks).active, accuracy: 0.01)
            // Hundreds of visits become clips wide enough for an icon.
            XCTAssertTrue(tracks.apps.allSatisfy { tracks.x($0.end) - tracks.x($0.start) >= 25 })
            XCTAssertGreaterThan(tracks.apps.count, detail)
            detail = tracks.apps.count
            // A click has to find the clip that was drawn there.
            for clip in tracks.apps {
                let frame = tracks.frame(clip.start, clip.end, in: .apps)
                XCTAssertEqual(tracks.lane(at: frame.midY), .apps)
                let date = tracks.date(at: frame.midX)
                XCTAssertTrue(clip.start <= date && date < clip.end)
            }
            XCTAssertEqual(tracks.lane(at: 0), .focus)
            XCTAssertEqual(tracks.lane(at: tracks.top(of: .projects) + 1), .projects)
        }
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
        XCTAssertEqual(model.visible.first { $0.id == unassigned.id }?.activity.project, "Plan")
        XCTAssertEqual(Summary(model.blocks).active, dayTotal)
        model.changePeriod(.week)
        XCTAssertEqual(Summary(model.blocks).projects["Plan"], unassigned.seconds)
        model.byProject = false
        model.filter = unassigned.activity.source
        XCTAssertTrue(model.visible.contains { $0.id == unassigned.id })
        XCTAssertFalse(model.enabled)
    }
}
