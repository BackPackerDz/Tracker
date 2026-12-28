import Foundation
import SQLite3
import TrackerCore
import XCTest
@testable import Tracker

final class RecoveryTests: XCTestCase {
    func testLocalDocumentsRequireANormalWindow() {
        for browser in [Browser.chrome, .brave] {
            XCTAssertEqual(browser.trackedHost(for: "file:///tmp/test.pdf"), "")
            XCTAssertEqual(browser.trackedHost(for: "https://example.org/private"), "example.org")
            XCTAssertNil(browser.trackedHost(for: ""))
            XCTAssertNil(browser.trackedHost(for: "not a URL"))
        }
        XCTAssertNil(Browser.safari.trackedHost(for: "file:///tmp/test.pdf"))
    }

    @MainActor
    func testExistingPastedExclusionAppliesOnLoad() throws {
        let db = try History(path: ":memory:")
        var old = Preferences()
        var rule = Rule(field: .domain, pattern: "example.org", exclude: true)
        rule.pattern = "https://example.org/account"
        old.rules = [rule]
        try db.save(old)
        let model = TrackerModel(store: db)
        XCTAssertEqual(model.preferences.rules.first?.pattern, "example.org")
        XCTAssertNil(Classification.classify(Activity(app: "Chrome", domain: "example.org"), rules: model.preferences.rules))
    }

    @MainActor
    func testBreakExpiryWaitsForInputButManualCancellationResumesImmediately() throws {
        var idle: TimeInterval = 300
        let model = TrackerModel(store: try History(path: ":memory:"), idleSource: { idle }) { _ in Activity(app: "Xcode") }
        model.update { $0.idleMinutes = 15; $0.breakMinutes = 0 }
        model.toggleTracking()
        model.startSession(.rest)
        model.heartbeat()
        XCTAssertEqual(model.finished, .rest)
        XCTAssertNil(model.current)
        XCTAssertTrue(model.idle)
        let total = model.todayReport.active
        model.heartbeat()
        XCTAssertEqual(model.todayReport.active, total)
        idle = 0
        model.heartbeat()
        XCTAssertEqual(model.current?.app, "Xcode")
        model.startSession(.rest)
        model.cancelSession()
        XCTAssertEqual(model.current?.app, "Xcode")
        model.toggleTracking()
    }

    @MainActor
    func testBusyDatabaseRetriesAcrossPauseAndDoesNotDuplicateActivity() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let db = try History(path: url.path)
        let model = TrackerModel(store: db, activitySource: { _ in Activity(app: "Xcode") })
        model.toggleTracking()
        var lock: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &lock), SQLITE_OK)
        defer { sqlite3_close(lock) }
        XCTAssertEqual(sqlite3_exec(lock, "BEGIN IMMEDIATE", nil, nil, nil), SQLITE_OK)
        model.toggleTracking()
        XCTAssertNotNil(model.storageWarning)
        XCTAssertTrue(model.ready)
        XCTAssertFalse(model.enabled)
        XCTAssertEqual(sqlite3_exec(lock, "ROLLBACK", nil, nil, nil), SQLITE_OK)
        model.heartbeat()
        XCTAssertFalse(model.enabled)
        XCTAssertNil(model.storageWarning)
        XCTAssertGreaterThan(model.todayReport.active, 0)
        let saved = model.todayReport.active
        model.heartbeat()
        XCTAssertEqual(model.todayReport.active, saved)
        model.toggleTracking()
        XCTAssertTrue(model.running)
        model.toggleTracking()
    }

    @MainActor
    func testIncrementalUpdatesMatchSqliteAcrossRangeChangesAndEdits() async throws {
        let db = try History(path: ":memory:")
        var app = Activity(app: "Xcode")
        let model = TrackerModel(store: db, activitySource: { _ in app })
        model.changePeriod(.week)
        model.toggleTracking()
        for i in 0..<10 {
            if i == 4 { app = Activity(app: "Mail") }
            if i == 7 { model.assign(try XCTUnwrap(model.blocks.last?.id), to: "Docs") }
            try await Task.sleep(for: .milliseconds(2))
            model.heartbeat()
        }
        model.toggleTracking()
        let stored = try db.blocks(in: model.range)
        XCTAssertEqual(model.blocks.map(\.id), stored.map(\.id))
        XCTAssertEqual(model.blocks.map(\.activity), stored.map(\.activity))
        XCTAssertEqual(model.todayReport.active, Summary(stored).active, accuracy: 0.00001)
        XCTAssertEqual(Summary(model.blocks).active, Summary(stored).active, accuracy: 0.00001)
    }
}
