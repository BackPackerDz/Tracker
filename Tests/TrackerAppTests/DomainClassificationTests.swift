import SQLite3
import XCTest
import TrackerCore
@testable import Tracker

final class DomainClassificationTests: XCTestCase {
    private func history(_ hosts: [String]) throws -> History {
        let db = try History(path: ":memory:")
        let now = Calendar.current.startOfDay(for: Date()) + 60
        for (index, host) in hosts.enumerated() {
            let start = now + Double(index * 120)
            let activity = Activity(app: "Browser", domain: host, project: "Private project")
            try db.append(Block(start: start, end: start + 90, activity: activity))
        }
        return db
    }

    func testRejectsURLsAddressesAndLocalOrReservedNames() {
        for host in ["", "local", "192.168.0.1", "fd00::1", "test.local", "wiki.internal", "sub.example.com",
                     "a..net", "https://site.org/path", "name@site.org", "site.org/path", "site.org?q=x",
                     "site.org:443", "site.org#title", "site.org\ntext", "-site.org", String(repeating: "a", count: 64) + ".org"] {
            XCTAssertNil(DomainClassifier.candidate(host), host)
        }
        XCTAssertEqual(DomainClassifier.candidate("Docs.Swift.org"), "docs.swift.org")
    }

    @MainActor
    func testUpgradeRefreshesOnlyEligibleOldPredictionsOnceAndPreservesCorrections() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
        defer { try? FileManager.default.removeItem(at: file) }
        var legacy: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &legacy), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(legacy, """
            CREATE TABLE inferred_domains(domain TEXT PRIMARY KEY, category TEXT NOT NULL);
            INSERT INTO inferred_domains VALUES ('swift.org','other'),('accounts.google.com','social'),
                ('platform.claude.com','career'),('vimeo.com','research'),('unseen.org','other');
            """, nil, nil, nil), SQLITE_OK)
        sqlite3_close(legacy)
        let db = try History(path: file.path)
        var settings = Preferences()
        settings.classifyDomains = true
        settings.categories = ["web:vimeo.com": .design]
        try db.save(settings)
        let day = Calendar.current.startOfDay(for: Date())
        for (index, domain) in ["swift.org", "accounts.google.com", "platform.claude.com", "vimeo.com"].enumerated() {
            let start = day + Double(index * 30)
            try db.append(Block(start: start, end: start + 10, activity: Activity(app: "Chrome", domain: domain)))
        }
        var calls = [String]()
        let classifier = DomainClassifier(available: { true }) { host in
            calls.append(host)
            if calls.count == 1 { throw CancellationError() }
            return .development
        }
        let model = TrackerModel(store: db, classifier: classifier)
        await model.classificationTask?.value
        XCTAssertEqual(calls, ["swift.org"])
        XCTAssertEqual(model.inferred["web:swift.org"], .other)
        XCTAssertEqual(try db.cachedPredictions()["swift.org"]?.revision, 0)
        XCTAssertEqual(model.categories["web:vimeo.com"], .design)
        let labels = model.blocks.map { ActivityCategory.detect($0.activity, overrides: model.categories) }
        XCTAssertEqual(labels, [.other, .other, .development, .design])
        model.retryClassification()
        await model.classificationTask?.value
        XCTAssertEqual(model.inferred["web:swift.org"], .development)
        XCTAssertEqual(try db.cachedPredictions()["swift.org"]?.revision, DomainClassifier.revision)
        let reopened = TrackerModel(store: try History(path: file.path), classifier: classifier)
        XCTAssertNil(reopened.classificationTask)
        XCTAssertEqual(calls, ["swift.org", "swift.org"])
        XCTAssertEqual(reopened.preferences.categories, settings.categories)
        XCTAssertEqual(reopened.blocks, model.blocks)
    }

    @MainActor
    func testOptInOnlyClassifiesUnknownHostsOnceAndKeepsManualChangesSeparate() async throws {
        let db = try history(["swift.org", "SWIFT.ORG", "github.com", "test.local", "vimeo.com", ""])
        var calls = [String]()
        let classifier = DomainClassifier(available: { true }) { host in
            calls.append(host)
            return .development
        }
        let model = TrackerModel(store: db, classifier: classifier)
        let original = model.blocks
        let video = try XCTUnwrap(original.first { $0.activity.domain == "vimeo.com" }?.activity)
        let site = try XCTUnwrap(original.first?.activity)
        model.categorize(video, as: .other)
        XCTAssertNil(model.classificationTask)
        model.update { $0.classifyDomains = true }
        model.classifyVisibleDomains()
        await model.classificationTask?.value
        XCTAssertEqual(calls, ["swift.org"])
        XCTAssertEqual(Productivity(model.blocks, overrides: model.categories).focused, 270)
        model.categorize(site, as: .career)
        XCTAssertEqual(Productivity(model.blocks, overrides: model.categories).focused, 90)
        model.categorize(site, as: nil)
        XCTAssertEqual(model.categories["web:swift.org"], .development)
        let restored = TrackerModel(store: db, classifier: classifier)
        XCTAssertNil(restored.classificationTask)
        XCTAssertEqual(restored.inferred, ["web:swift.org": .development])
        XCTAssertEqual(restored.preferences.categories, ["web:vimeo.com": .other])
        restored.update { $0.classifyDomains = false }
        XCTAssertTrue(try db.inferredDomains().isEmpty)
        XCTAssertEqual(restored.categories, ["web:vimeo.com": .other])
        XCTAssertEqual(restored.blocks, original)
    }

    @MainActor
    func testUnavailabilityAndTransientErrorsDoNotPoisonCache() async throws {
        let db = try history(["swift.org"])
        var available = false
        var calls = 0
        let classifier = DomainClassifier(available: { available }) { _ in
            calls += 1
            if calls == 1 { throw CancellationError() }
            return .other
        }
        let model = TrackerModel(store: db, classifier: classifier)
        model.update { $0.classifyDomains = true }
        XCTAssertNil(model.classificationTask)
        available = true
        model.classifyVisibleDomains()
        await model.classificationTask?.value
        XCTAssertTrue(try db.inferredDomains().isEmpty)
        model.classifyVisibleDomains()
        XCTAssertNil(model.classificationTask)
        model.retryClassification()
        await model.classificationTask?.value
        XCTAssertEqual(try db.inferredDomains(), ["swift.org": .other])
        XCTAssertEqual(calls, 2)
        model.clear()
        XCTAssertTrue(try db.inferredDomains().isEmpty)
        XCTAssertTrue(model.categories.isEmpty)
    }

    @MainActor
    func testLateResultCannotOverwriteCorrectionOrRecreateDeletedData() async throws {
        for action in ["correct", "disable", "clear"] {
            let db = try history(["swift.org"])
            let started = expectation(description: action)
            let (stream, continuation) = AsyncStream.makeStream(of: ActivityCategory.self)
            let classifier = DomainClassifier(available: { true }) { _ in
                started.fulfill()
                for await label in stream { return label }
                return .development // Simulate a model returning despite cancellation.
            }
            let model = TrackerModel(store: db, classifier: classifier)
            model.update { $0.classifyDomains = true }
            let task = try XCTUnwrap(model.classificationTask)
            await fulfillment(of: [started], timeout: 2)
            switch action {
            case "correct": model.categorize(try XCTUnwrap(model.blocks.first?.activity), as: .career)
            case "disable": model.update { $0.classifyDomains = false }
            default: model.clear()
            }
            continuation.yield(.development)
            continuation.finish()
            await task.value
            XCTAssertTrue(try db.inferredDomains().isEmpty)
            XCTAssertEqual(model.categories["web:swift.org"], action == "correct" ? .career : nil)
        }
    }
}
