import XCTest
import TrackerCore

final class ProductivityTests: XCTestCase {
    let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Europe/Paris")!
        return value
    }()
    let editor = Activity(app: "Xcode", bundle: "com.apple.dt.Xcode", project: "Atlas")
    let web = Activity(app: "Safari", domain: "docs.github.com")
    let video = Activity(app: "Safari", domain: "m.youtube.com")
    let chat = Activity(app: "Slack")

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    private func block(_ offset: Int, _ seconds: Int, _ app: Activity) -> Block {
        let start = date(23, 9) + Double(offset)
        return Block(start: start, end: start + Double(seconds), activity: app)
    }

    func testAutomaticCategoriesAndSourceOverrides() {
        XCTAssertEqual(ActivityCategory.detect(web), .development)
        XCTAssertEqual(ActivityCategory.detect(video), .entertainment)
        XCTAssertEqual(ActivityCategory.detect(Activity(app: "Chrome", domain: "notgithub.com")), .other)
        XCTAssertEqual(ActivityCategory.detect(Activity(app: "Unknown")), .other)
        let overrides: [String: ActivityCategory] = [ActivityCategory.key(for: video): .research]
        XCTAssertEqual(ActivityCategory.detect(video, overrides: overrides), .research)
        XCTAssertEqual(ActivityCategory.detect(web, overrides: overrides), .development)
        XCTAssertEqual(ActivityCategory.detect(Activity(app: "m.youtube.com"), overrides: overrides), .other)
    }

    func testServiceSpecificRulesKeepLoginNeutralAndAvoidSiblingMatches() {
        XCTAssertEqual(ActivityCategory.knownDomain("accounts.google.com"), .other)
        XCTAssertEqual(ActivityCategory.knownDomain("play.google.com"), .other)
        XCTAssertEqual(ActivityCategory.knownDomain("appstoreconnect.apple.com"), .development)
        XCTAssertEqual(ActivityCategory.knownDomain("login.github.com"), .other)
        XCTAssertEqual(ActivityCategory.knownDomain("www.LinkedIn.com"), .career)
        XCTAssertEqual(ActivityCategory.knownDomain("calendar.google.com"), .planning)
        XCTAssertEqual(ActivityCategory.knownDomain("gemini.google.com"), .research)
        XCTAssertEqual(ActivityCategory.knownDomain("aistudio.google.com"), .development)
        XCTAssertEqual(ActivityCategory.knownDomain("platform.openai.com"), .development)
        XCTAssertEqual(ActivityCategory.knownDomain("platform.claude.com"), .development)
        XCTAssertEqual(ActivityCategory.knownDomain("claude.com"), .research)
        XCTAssertNil(ActivityCategory.knownDomain("unrelated.google.com"))
        XCTAssertNil(ActivityCategory.knownDomain("platform.claude.com.invalid"))
        XCTAssertNil(ActivityCategory.knownDomain("notlinkedin.com"))
        let login = Activity(app: "Chrome", domain: "accounts.google.com")
        XCTAssertEqual(ActivityCategory.detect(login, overrides: ["web:accounts.google.com": .planning]), .planning)
    }

    func testDeepWorkExcludesGapsAndCountsOneInterruptionPerRun() throws {
        let report = Productivity([block(0, 600, editor), block(630, 300, web),
                                    block(930, 120, chat), block(1050, 180, video),
                                    block(1230, 300, editor)], calendar: calendar)
        XCTAssertEqual(report.active, 1500)
        XCTAssertEqual(report.focused, 1200)
        XCTAssertEqual(report.deepWork, 900)
        XCTAssertEqual(report.interruptions, 1)
        XCTAssertEqual(report.distracted, 180)
        XCTAssertEqual(report.sessions.count, 1)
        let session = try XCTUnwrap(report.sessions.first)
        XCTAssertEqual(session.end.timeIntervalSince(session.start), 930)
        XCTAssertEqual(report.score, 72)
    }

    func testNoScoreForInsufficientDataAndNoMergingAcrossBreaksOrMidnight() {
        XCTAssertNil(Productivity([]).score)
        XCTAssertNil(Productivity([block(0, 899, editor)]).score)
        XCTAssertEqual(Productivity([block(0, 900, editor)]).score, 100)
        XCTAssertEqual(Productivity([block(0, 900, video)]).score, 0)
        let t = date(24, 0)
        let report = Productivity([block(0, 600, editor), block(631, 310, editor),
            Block(start: t-500, end: t, activity: editor), Block(start: t, end: t+500, activity: editor)], calendar: calendar)
        XCTAssertTrue(report.sessions.isEmpty)
        XCTAssertEqual(report.interruptions, 0)
    }

    func testRemindersAreOneShotPerStretchAndNeverIncludeMissingTime() {
        var engine = ReminderEngine()
        func observe(_ b: Block) -> ReminderEngine.Suggestion? {
            engine.observe(b, category: ActivityCategory.detect(b.activity), restAfter: 900, distractAfter: 120)
        }
        XCTAssertNil(observe(block(0, 880, editor)))
        XCTAssertNil(observe(block(912, 20, web)))
        XCTAssertEqual(observe(block(932, 880, editor)), .rest)
        XCTAssertNil(observe(block(1812, 900, editor)))
        XCTAssertNil(observe(block(2712, 119, video)))
        XCTAssertEqual(observe(block(2831, 1, video)), .refocus)
        XCTAssertNil(observe(block(2832, 300, video)))
        XCTAssertNil(observe(block(3132, 10, chat)))
        XCTAssertEqual(observe(block(3142, 120, video)), .refocus)
    }

    func testScheduleRespectsManualOverrideAndRearmsOnNextShift() {
        let plan = WorkSchedule()
        var state = ScheduleState()
        XCTAssertEqual(state.transition(to: plan, at: date(23, 8, 59), calendar: calendar), false)
        XCTAssertEqual(state.transition(to: plan, at: date(23, 9), calendar: calendar), true)
        XCTAssertNil(state.transition(to: plan, at: date(23, 15), calendar: calendar))
        XCTAssertEqual(state.transition(to: plan, at: date(23, 18), calendar: calendar), false)
        XCTAssertEqual(state.transition(to: plan, at: date(24, 10), calendar: calendar), true)
        XCTAssertEqual(state.transition(to: plan, at: date(25, 10), calendar: calendar), true)
        XCTAssertNil(plan.shift(at: date(28, 10), calendar: calendar))
        XCTAssertNil(WorkSchedule(startMinute: 540, endMinute: 540).shift(at: date(23,10), calendar: calendar))
    }

    func testOvernightShiftCrossesDaylightSavingTimeInLocalTime() throws {
        let plan = WorkSchedule(weekdays: [7], startMinute: 1320, endMinute: 360)
        let shift = try XCTUnwrap(plan.shift(at: date(29, 5), calendar: calendar))
        XCTAssertEqual(shift.start, date(28, 22))
        XCTAssertEqual(shift.end, date(29, 6))
        XCTAssertEqual(shift.duration, 7 * 3600)
        XCTAssertNil(plan.shift(at: date(29, 6), calendar: calendar))
        XCTAssertNil(plan.shift(at: date(29, 22), calendar: calendar))
    }
}
