import XCTest
import SQLite3
@testable import TrackerCore

final class IntegrationTests: XCTestCase {
    func testLinearAcceptsOnlyIssuePagesAndExplicitTeamBranches() {
        XCTAssertEqual(LinearIssue.fromURL("https://linear.app/team/issue/eng-12/design?from=BUG-123"), "ENG-12")
        XCTAssertNil(LinearIssue.fromURL("https://linear.app.invalid/team/issue/ENG-12"))
        XCTAssertNil(LinearIssue.fromURL("https://linear.app/team/view/ENG-12"))
        XCTAssertNil(LinearIssue.fromURL("https://linear.app/team/issue/ENG-12-more"))
        XCTAssertNil(LinearIssue.fromURL("https://example.org/?issue=ENG-12"))
        let branch = "https://github.com/test/project/tree/dev/eng-12-feature"
        XCTAssertEqual(LinearIssue.fromURL(branch, team: "ENG"), "ENG-12")
        XCTAssertNil(LinearIssue.fromURL(branch))
        XCTAssertNil(LinearIssue.fromURL(branch, team: "UX"))
        XCTAssertNil(LinearIssue.firstID(in: "ENG-1 or ENG-2", team: "eng"))
        XCTAssertEqual(LinearIssue.firstID(in: "ENG-2 · eng-2", team: "ENG"), "ENG-2")
        let site = Activity(app: "Browser", domain: "linear.app")
        XCTAssertEqual(ActivityCategory.detect(site), .planning)
        XCTAssertEqual(ActivityCategory.detect(site, overrides: [ActivityCategory.key(for: site): .research]), .research)
    }

    func testMigrationPreservesProjectsAndSplitsTwoAdjacentIssues() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var connection: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &connection), SQLITE_OK)
        let sql = """
            CREATE TABLE blocks(id INTEGER PRIMARY KEY, start REAL, end REAL, app TEXT, bundle TEXT, domain TEXT, project TEXT);
            INSERT INTO blocks VALUES (1, 1, 5, 'Code', '', '', 'Old project');
            """
        XCTAssertEqual(sqlite3_exec(connection, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(connection)
        let db = try History(path: file.path)
        let start = Date(timeIntervalSince1970: 0)
        for (i, key) in ["A-1", "A-1", "A-2"].enumerated() {
            let time = start + Double(5 + i * 10)
            try db.append(Block(start: time, end: time + 10, activity: Activity(app: "Code", issueID: key)))
        }
        let range = DateInterval(start: start, duration: 60)
        var blocks = try db.blocks(in: range)
        XCTAssertEqual(blocks.count, 3)
        XCTAssertNil(blocks.first?.activity.issueID)
        XCTAssertEqual(blocks.first?.activity.project, "Old project")
        try db.assign(blocks[1].id, project: "New project")
        blocks = try db.blocks(in: range)
        XCTAssertEqual(LinearIssue.totals(blocks).map(\.id), ["A-1", "A-2"])
        XCTAssertEqual(LinearIssue.totals(blocks).map(\.seconds), [20, 10])
    }

    func testCalendarClipsAndMergesInvitationsWithoutInventingActivity() {
        let now = Date()
        func event(_ a: Double, _ b: Double) -> DateInterval { .init(start: now + a, end: now + b) }
        let blocks = [Block(start: now - 5, end: now + 15, activity: Activity(app: "Code")),
                      Block(start: now + 25, end: now + 90, activity: Activity(app: "Zoom"))]
        let invites = [event(12, 30), event(-5, 20), event(45, 80), event(60, 90)]
        let report = MeetingSummary(slots: invites, during: event(0, 60), blocks: blocks)
        XCTAssertEqual(report.events.count, 3)
        XCTAssertEqual(report.scheduled, 45)
        XCTAssertEqual(report.tracked, 35)
        XCTAssertEqual(report.currentOrNext(at: now + 20), event(12, 30))
        XCTAssertEqual(report.currentOrNext(at: now + 30), event(45, 60))
        XCTAssertNil(report.currentOrNext(at: now + 60))
        XCTAssertEqual(MeetingSummary(slots: invites, during: event(0, 60), blocks: []).tracked, 0)
    }

    func testShieldHonorsDomainBoundariesCategoryCorrectionsAndTemporaryExceptions() {
        let now = Date()
        var policy = FocusPolicy()
        XCTAssertEqual(FocusPolicy.hostname(" Example.COM  "), "example.com")
        for invalid in ["https://web.com", "web.com/path", "web.com:8080", "com", "a..com", "*.site.org"] {
            XCTAssertNil(FocusPolicy.hostname(invalid))
        }
        func covered(_ host: String, _ offset: Double = 0, _ overrides: [String: ActivityCategory] = [:]) -> Bool {
            policy.shouldCover(Activity(app: "Browser", domain: host), at: now + offset,
                               domains: ["example.com"], overrides: overrides)
        }
        XCTAssertTrue(covered("www.example.com"))
        XCTAssertFalse(covered("notexample.com"))
        XCTAssertFalse(covered("example.com.invalid"))
        XCTAssertTrue(covered("youtube.com"))
        XCTAssertFalse(covered("youtube.com", 0, ["web:youtube.com": .research]))
        policy.allow("youtube.com", at: now)
        XCTAssertFalse(covered("youtube.com", 299))
        XCTAssertTrue(covered("www.youtube.com", 299))
        XCTAssertTrue(covered("youtube.com", 300))
        XCTAssertFalse(covered(""))
    }
}
