import Foundation
import SQLite3

public struct HistoryError: LocalizedError {
    public let errorDescription: String?
    public let isBusy: Bool
    init(_ message: String, code: Int32 = SQLITE_ERROR) {
        errorDescription = message
        isBusy = code == SQLITE_BUSY || code == SQLITE_LOCKED
    }
}

/// Single-writer store. Every heartbeat commits independently so a crash can
/// lose the current sample but cannot extend a session across a relaunch.
public final class History {
    private let db: OpaquePointer
    private var tail: Block?
    private var latestEnd: Date?

    public init(path: String) throws {
        var connection: OpaquePointer?
        guard sqlite3_open(path, &connection) == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw HistoryError("Unable to open the database.")
        }
        db = connection
        sqlite3_busy_timeout(db, 150)
        try execute("PRAGMA secure_delete=ON")
        try execute("""
            CREATE TABLE IF NOT EXISTS blocks(
              id INTEGER PRIMARY KEY, start REAL NOT NULL, end REAL NOT NULL CHECK(end > start),
              app TEXT NOT NULL, bundle TEXT NOT NULL, domain TEXT NOT NULL, project TEXT NOT NULL
            )
            """)
        try execute("CREATE INDEX IF NOT EXISTS by_end ON blocks(end)")
        var hasIssueColumn = false
        try execute("PRAGMA table_info(blocks)") { row in
            if String(cString: sqlite3_column_text(row, 1)) == "issue" { hasIssueColumn = true }
        }
        if !hasIssueColumn { try execute("ALTER TABLE blocks ADD COLUMN issue TEXT NOT NULL DEFAULT ''") }
        try execute("CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)")
        try execute("""
            CREATE TABLE IF NOT EXISTS inferred_domains(
              domain TEXT PRIMARY KEY, category TEXT NOT NULL, revision INTEGER NOT NULL DEFAULT 0
            )
            """)
        var hasRevision = false
        try execute("PRAGMA table_info(inferred_domains)") { row in
            if String(cString: sqlite3_column_text(row, 1)) == "revision" { hasRevision = true }
        }
        if !hasRevision { try execute("ALTER TABLE inferred_domains ADD COLUMN revision INTEGER NOT NULL DEFAULT 0") }
    }

    deinit { sqlite3_close(db) }

    private var error: HistoryError {
        HistoryError(String(cString: sqlite3_errmsg(db)), code: sqlite3_errcode(db))
    }

    private enum Param { case text(String), time(Date), id(Int64) }

    private func execute(_ sql: String, _ params: [Param] = [], row: (OpaquePointer) -> Void = { _ in }) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw error }
        defer { sqlite3_finalize(statement) }
        for (offset, param) in params.enumerated() {
            let index = Int32(offset + 1)
            let status: Int32
            switch param {
            case .text(let value):
                status = sqlite3_bind_text(statement, index, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            case .time(let value): status = sqlite3_bind_double(statement, index, value.timeIntervalSince1970)
            case .id(let value): status = sqlite3_bind_int64(statement, index, value)
            }
            guard status == SQLITE_OK else { throw error }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: row(statement)
            case SQLITE_DONE: return
            default: throw error
            }
        }
    }

    /// Returns the stored row (including any merged prefix) for an incremental view update.
    /// A split or ignored interval needs a fresh read instead.
    @discardableResult
    public func append(_ incoming: Block, calendar: Calendar = .current) throws -> Block? {
        var block = incoming
        if latestEnd == nil {
            try execute("SELECT end FROM blocks ORDER BY end DESC LIMIT 1") { row in
                self.latestEnd = Date(timeIntervalSince1970: sqlite3_column_double(row, 0))
            }
        }
        if let latestEnd, latestEnd > block.start {
            if latestEnd <= block.end {
                block.start = latestEnd
            } else {
                // A wall-clock correction can leave rows in the future, even after
                // relaunch. Preserve them and only trim actual overlaps.
                try execute("SELECT end FROM blocks WHERE end>? AND start<? ORDER BY end DESC LIMIT 1",
                            [.time(block.start), .time(block.end)]) { row in
                    block.start = Date(timeIntervalSince1970: sqlite3_column_double(row, 0))
                }
            }
        }
        guard block.seconds > 0 else { return nil }
        if let midnight = calendar.dateInterval(of: .day, for: block.start)?.end, midnight < block.end {
            var first = block, second = block
            first.end = midnight
            second.start = midnight
            try append(first, calendar: calendar)
            try append(second, calendar: calendar)
            return nil
        }
        if let previous = tail, previous.end == block.start, previous.activity == block.activity,
           calendar.isDate(previous.start, inSameDayAs: block.start) {
            try execute("UPDATE blocks SET end=? WHERE id=?", [.time(block.end), .id(previous.id)])
            tail?.end = block.end
        } else {
            let a = block.activity
            try execute("INSERT INTO blocks(start,end,app,bundle,domain,project,issue) VALUES(?,?,?,?,?,?,?)",
                        [.time(block.start), .time(block.end), .text(a.app), .text(a.bundle), .text(a.domain), .text(a.project), .text(a.issueID ?? "")])
            tail = Block(id: sqlite3_last_insert_rowid(db), start: block.start, end: block.end, activity: a)
        }
        latestEnd = max(latestEnd ?? block.end, block.end)
        return tail
    }

    public func blocks(in range: DateInterval) throws -> [Block] {
        var blocks: [Block] = []
        try execute("SELECT id,start,end,app,bundle,domain,project,issue FROM blocks WHERE end>? AND start<? ORDER BY start,id",
                    [.time(range.start), .time(range.end)]) { s in
            func text(_ index: Int32) -> String { String(cString: sqlite3_column_text(s, index)) }
            func date(_ index: Int32) -> Date { Date(timeIntervalSince1970: sqlite3_column_double(s, index)) }
            let activity = Activity(app: text(3), bundle: text(4), domain: text(5), project: text(6),
                                    issueID: text(7).isEmpty ? nil : text(7))
            // Count legacy overlaps once without rewriting the original log.
            let start = max(date(1), blocks.last?.end ?? range.start)
            if let b = Block(id: sqlite3_column_int64(s, 0), start: start, end: date(2), activity: activity).clipped(to: range),
               b.seconds > 0 {
                blocks.append(b)
            }
        }
        return blocks
    }

    public func hasActivity() throws -> Bool {
        var found = false
        try execute("SELECT 1 FROM blocks LIMIT 1") { _ in found = true }
        return found
    }

    public func assign(_ id: Int64, project: String) throws {
        try assign([id], project: project)
    }

    public func assign(_ ids: [Int64], project: String) throws {
        guard !ids.isEmpty else { return }
        try transaction {
            for id in ids {
                try execute("UPDATE blocks SET project=? WHERE id=?", [.text(project), .id(id)])
                guard sqlite3_changes(db) == 1 else { throw HistoryError("Activity not found.") }
            }
        }
        if let tail, ids.contains(tail.id) { self.tail = nil }
    }

    private func transaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    public func clear() throws {
        try transaction {
            try execute("DELETE FROM blocks")
            try execute("DELETE FROM inferred_domains")
            // Only an explicit Clear History removes totals from experimental builds.
            try execute("DROP TABLE IF EXISTS attention")
        }
        tail = nil
        latestEnd = nil
    }

    public func remember(_ category: ActivityCategory, forDomain domain: String, revision: Int) throws {
        try execute("INSERT OR REPLACE INTO inferred_domains(domain,category,revision) VALUES(?,?,?)",
                    [.text(domain), .text(category.rawValue), .id(Int64(revision))])
    }

    public func cachedPredictions() throws -> [String: (category: ActivityCategory, revision: Int)] {
        var labels: [String: (category: ActivityCategory, revision: Int)] = [:]
        try execute("SELECT domain,category,revision FROM inferred_domains") { row in
            let domain = String(cString: sqlite3_column_text(row, 0))
            if let category = ActivityCategory(rawValue: String(cString: sqlite3_column_text(row, 1))) {
                labels[domain] = (category, Int(sqlite3_column_int64(row, 2)))
            }
        }
        return labels
    }

    public func inferredDomains() throws -> [String: ActivityCategory] {
        try cachedPredictions().mapValues(\.category)
    }

    public func save<T: Encodable>(_ settings: T, forgetInferences: Bool = false) throws {
        let string = String(decoding: try JSONEncoder().encode(settings), as: UTF8.self)
        try transaction {
            try execute("INSERT OR REPLACE INTO settings(key,value) VALUES('preferences',?)", [.text(string)])
            if forgetInferences { try execute("DELETE FROM inferred_domains") }
        }
    }

    public func load<T: Decodable>(_ type: T.Type) throws -> T? {
        var json: String?
        try execute("SELECT value FROM settings WHERE key='preferences'") { s in
            json = String(cString: sqlite3_column_text(s, 0))
        }
        guard let json else { return nil }
        return try JSONDecoder().decode(type, from: Data(json.utf8))
    }
}
