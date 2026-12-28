import Foundation
import TrackerCore
import XCTest

final class TrackingReliabilityTests: XCTestCase {
    private let editor = Activity(app: "Xcode")

    func testExclusionsNormalizePastedURLsAndRejectAmbiguousAddresses() {
        for input in ["Example.org", "https://example.org:443/private?q=test#home",
                      "example.org/", "*.example.org", " example.org. "] {
            let rule = Rule(field: .domain, pattern: input, exclude: true)
            XCTAssertEqual(rule.pattern, "example.org")
            XCTAssertNil(Classification.classify(Activity(app: "Chrome", domain: "a.example.org"), rules: [rule]))
            XCTAssertNotNil(Classification.classify(Activity(app: "Chrome", domain: "otherexample.org"), rules: [rule]))
        }
        for input in ["https://", "https://user:pass@example.org", "file:///home", "bad host", "a..b", ""] {
            XCTAssertNil(Rule.domainPattern(input), input)
        }
    }

    func testClockCorrectionResumesWithoutDeletingOrDoubleCountingFutureRows() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let future = now + 3600
        var recorder = Recorder()
        _ = recorder.observe(editor, at: future)
        let first = try XCTUnwrap(recorder.observe(editor, at: future + 3))
        do {
            let db = try History(path: path.path)
            try db.append(first)
            XCTAssertNil(recorder.observe(editor, at: now))
            try db.append(try XCTUnwrap(recorder.observe(editor, at: now + 3)))
        }
        let db = try History(path: path.path)
        for n in 2...20 {
            try db.append(try XCTUnwrap(recorder.observe(editor, at: now + Double(n * 3))))
        }
        XCTAssertEqual(Summary(try db.blocks(in: DateInterval(start: now, duration: 60))).active, 60)
        try db.append(first)
        try db.append(Block(start: future + 2, end: future + 5, activity: editor))
        XCTAssertEqual(Summary(try db.blocks(in: DateInterval(start: now, duration: 3700))).active, 65)
    }

    func testDeepWorkUsesMidnightInTheReportingTimeZone() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        var local = utc
        local.timeZone = TimeZone(secondsFromGMT: 3600)!
        let start = try XCTUnwrap(utc.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 22, minute: 50)))
        let db = try History(path: ":memory:")
        try db.append(Block(start: start, end: start + 1200, activity: editor), calendar: utc)
        let range = Period.week.interval(for: start, calendar: local)
        let week = Productivity(try db.blocks(in: range), calendar: local)
        XCTAssertEqual(week.active, 1200)
        XCTAssertEqual(week.deepWork, 0)
        try db.append(Block(start: start + 1200, end: start + 1800, activity: editor), calendar: utc)
        let extended = Productivity(try db.blocks(in: range), calendar: local)
        XCTAssertEqual(extended.deepWork, 1200)
        XCTAssertEqual(extended.sessions.first?.start, start + 600)
    }

    func testIssueMatchingSkipsFilesAndDefaultBranchDirectories() {
        let root = "https://github.com/acme/mobile/"
        for path in ["blob/main/ENG-123.md", "blob/docs/ENG-42.md", "tree/main/ENG-5", "blob/master/ENG-7/file"] {
            XCTAssertNil(LinearIssue.fromURL(root + path, team: "ENG"))
        }
        XCTAssertEqual(LinearIssue.fromURL(root + "blob/dev/ENG-7-fix/file.swift", team: "ENG"), "ENG-7")
        XCTAssertEqual(ActivityCategory.knownDomain("developers.facebook.com"), .development)
        XCTAssertEqual(ActivityCategory.knownDomain("www.facebook.com"), .social)
    }
}
