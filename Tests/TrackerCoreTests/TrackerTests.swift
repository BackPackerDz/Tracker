import SQLite3
import XCTest
@testable import TrackerCore

final class TrackerTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_800_000_000)
    let editor = Activity(app: "Editor", bundle: "com.example.editor")
    let browser = Activity(app: "Chrome", domain: "docs.example.org")

    func testLateBrowserReadingCannotRewindOrReplaceNewerSample() throws {
        var recorder = Recorder()
        XCTAssertNil(recorder.observe(editor, at: t))
        let first = try XCTUnwrap(recorder.observe(browser, at: t + 3.125))
        XCTAssertNil(recorder.observe(editor, at: t + 3))
        let second = try XCTUnwrap(recorder.observe(nil, at: t + 6))
        XCTAssertEqual(second.start, first.end)
        XCTAssertEqual(second.activity, browser)
        XCTAssertEqual(first.seconds + second.seconds, 6)
    }

    func testLegacyOverlapCountsOnceAndNewWritesRespectStoredEnd() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = try History(path: file.path)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, """
            INSERT INTO blocks(start,end,app,bundle,domain,project) VALUES
            (100,105,'Editor','','',''), (103,104,'Nested','','',''),
            (104.875,108,'Chrome','','','Docs');
            """, nil, nil, nil), SQLITE_OK)
        let store = try History(path: file.path)
        func instant(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }
        let clipped = try store.blocks(in: DateInterval(start: instant(102), end: instant(107)))
        XCTAssertEqual(clipped.map(\.seconds), [3, 2])
        XCTAssertEqual(clipped.map(\.activity.project), ["", "Docs"])
        try store.append(Block(start: instant(107.875), end: instant(110), activity: editor))
        try store.append(Block(start: instant(108), end: instant(109), activity: browser))
        try store.append(Block(start: instant(109.875), end: instant(112), activity: editor))
        let all = try store.blocks(in: DateInterval(start: instant(100), end: instant(120)))
        XCTAssertEqual(all.map(\.seconds), [5, 3, 4])
        XCTAssertEqual(Productivity(all).active, 12)
        // Legacy rows are still available for rollback. New rows are disjoint on disk.
        var statement: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(db, "SELECT count(*),min(start),max(start) FROM blocks", -1, &statement, nil), SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        XCTAssertEqual(sqlite3_step(statement), SQLITE_ROW)
        XCTAssertEqual(sqlite3_column_int(statement, 0), 4)
        XCTAssertEqual(sqlite3_column_double(statement, 2), 108)
    }

    func testIdleIsClippedAndSleepAndPauseAreNotBilled() throws {
        var session = Recorder()
        XCTAssertNil(session.observe(editor, at: t))
        let switchBlock = try XCTUnwrap(session.observe(browser, at: t + 3))
        XCTAssertEqual(switchBlock.activity, editor)
        XCTAssertEqual(switchBlock.seconds, 3)
        let idle = try XCTUnwrap(session.observe(browser, at: t + 7, idleFor: 302))
        XCTAssertEqual(idle.seconds, 2)
        XCTAssertNil(session.observe(editor, at: t + 8))
        XCTAssertNil(session.observe(browser, at: t + 4000))
        session.reset()
        XCTAssertNil(session.observe(editor, at: t + 4002))
        XCTAssertNil(session.observe(editor, at: t + 20))
    }

    func testClassificationPrecedenceAndPrivacy() {
        XCTAssertEqual(Classification.domain(from: "https://user:secret@docs.EXAMPLE.ORG:8443/q?q=x#private"), "docs.example.org")
        XCTAssertNil(Classification.domain(from: "file:///Users/private/document"))
        var rules = [Rule(field: .app, pattern: "Chrome", project: "Work"),
                     Rule(field: .domain, pattern: "example.org", project: "Docs"),
                     Rule(field: .title, pattern: "atlas", project: "Atlas")]
        XCTAssertEqual(Classification.classify(browser, rules: rules)?.project, "Docs")
        XCTAssertEqual(Classification.classify(browser, title: "ATLAS - repo", rules: rules)?.project, "Atlas")
        rules.append(Rule(field: .domain, pattern: "example.org", exclude: true))
        XCTAssertNil(Classification.classify(browser, title: "ATLAS", rules: rules))
        XCTAssertEqual(Classification.classify(Activity(app: "Chrome", domain: "notexample.org"), rules: rules)?.project, "Work")
    }

    func testLegacyTotalsSurviveUpgradeUntilExplicitHistoryClear() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
        defer { try? FileManager.default.removeItem(at: file) }
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, """
            CREATE TABLE attention(minute REAL, state TEXT, milliseconds INTEGER, PRIMARY KEY(minute,state));
            INSERT INTO attention VALUES(42,'aligned',5000);
            """, nil, nil, nil), SQLITE_OK)
        do {
            let old = try History(path: file.path)
            try old.append(Block(start: t, end: t+5, activity: editor))
            try old.save(["Atlas"])
        }
        let history = try History(path: file.path)
        let range = DateInterval(start: t, duration: 60)
        XCTAssertEqual(Summary(try history.blocks(in: range)).active, 5)
        func count(_ query: String) throws -> Int32 {
            var statement: OpaquePointer?
            XCTAssertEqual(sqlite3_prepare_v2(db, query, -1, &statement, nil), SQLITE_OK)
            let row = try XCTUnwrap(statement)
            defer { sqlite3_finalize(row) }
            XCTAssertEqual(sqlite3_step(row), SQLITE_ROW)
            return sqlite3_column_int(row, 0)
        }
        XCTAssertEqual(try count("SELECT COUNT(*) FROM attention WHERE milliseconds=5000"), 1)
        try history.clear()
        XCTAssertEqual(try count("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='attention'"), 0)
        XCTAssertTrue(try history.blocks(in: range).isEmpty)
        XCTAssertEqual(try history.load([String].self), ["Atlas"])
    }

    func testHistoryCoalescesAndCorrectionsRemainIsolated() throws {
        let history = try History(path: ":memory:")
        let interval = DateInterval(start: t, duration: 90)
        try history.append(Block(start: t, end: t+2, activity: editor))
        try history.append(Block(start: t+2, end: t+5, activity: editor))
        let rows = try history.blocks(in: interval)
        XCTAssertEqual(rows.count, 1)
        try history.assign(rows[0].id, project: "L’équipe 'A'")
        try history.append(Block(start: t+5, end: t+7, activity: editor))
        try history.append(Block(start: t+10, end: t+15, activity: editor))
        let result = try history.blocks(in: interval)
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(Summary(result).projects["L’équipe 'A'"], 5)
        XCTAssertEqual(Summary(result).unassigned, 7)
        try history.save(["one","two"])
        try history.clear()
        XCTAssertTrue(try history.blocks(in: interval).isEmpty)
        XCTAssertEqual(try history.load([String].self), ["one","two"])
    }

    func testDSTAndMidnightAreClippedToLocalDay() throws {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        let date = c.date(from: DateComponents(year: 2026, month: 3, day: 29))!
        let interval = Period.day.interval(for: date, calendar: c)
        XCTAssertEqual(interval.duration, 23 * 3600)
        XCTAssertEqual(c.component(.weekday, from: Period.week.interval(for: date, calendar: c).start), 2)
        let db = try History(path: ":memory:")
        try db.append(Block(start: date-2, end: date+3, activity: browser), calendar: c)
        try db.append(Block(start: date+3, end: date+5, activity: browser), calendar: c)
        let rows = try db.blocks(in: DateInterval(start: date-1, duration: 9))
        XCTAssertEqual(rows.map(\.seconds), [1,5])
        XCTAssertEqual(try db.blocks(in: interval).map(\.seconds), [5])
    }

    func testBatchReassignmentIsAtomicAndSkipsGaps() throws {
        let db = try History(path: ":memory:")
        let range = DateInterval(start: t, duration: 100)
        try db.append(Block(start: t, end: t+15, activity: browser))
        try db.append(Block(start: t+70, end: t+80, activity: editor))
        let rows = try db.blocks(in: range)
        XCTAssertThrowsError(try db.assign([rows[0].id, -1], project: "Broken"))
        XCTAssertEqual(try db.blocks(in: range), rows)
        try db.assign(rows.map(\.id), project: "Sprint")
        let result = try db.blocks(in: range)
        XCTAssertEqual(Summary(result).projects, ["Sprint":25])
        XCTAssertEqual(result.map(\.start), rows.map(\.start))
    }

    func testReopeningDatabaseKeepsHistoricalAttributionSeparateFromNewRules() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
        defer { try? FileManager.default.removeItem(at: file) }
        let rule = Rule(field: .domain, pattern: "example.org", project: "Next")
        do {
            let writer = try History(path: file.path)
            try writer.append(Block(start: t, end: t+5, activity: browser))
            try writer.save([rule])
        }
        let db = try History(path: file.path)
        let stored = try XCTUnwrap(db.load([Rule].self))
        XCTAssertEqual(stored, [rule])
        let next = try XCTUnwrap(Classification.classify(browser, rules: stored))
        try db.append(Block(start: t+15, end: t+20, activity: next))
        let rows = try db.blocks(in: DateInterval(start: t, duration: 60))
        XCTAssertEqual(rows.map(\.activity.project), ["","Next"])
        XCTAssertEqual(Summary(rows).active, 10)
    }
}
