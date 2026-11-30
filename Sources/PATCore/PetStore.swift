import CSQLite
import Foundation

public enum PetPaths {
    /// Outside the app bundle, so deleting the app does not take the data with it.
    public static func applicationSupportDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/PAT", isDirectory: true)
    }
}

public struct StoredEvent: Equatable, Sendable {
    public var id: Int64
    public var kind: String
    public var payload: String
    public var createdAt: Date
}

public struct StoredApproval: Equatable, Sendable {
    public var id: String
    public var action: String
    public var detail: String?
    public var decision: String
    public var createdAt: Date
}

public enum PetStoreError: Error, CustomStringConvertible {
    case weakKey
    case openFailed(String)
    case notADatabase
    case notEncrypted
    case sqlite(String)

    public var description: String {
        switch self {
        case .weakKey:
            return "The database key is too short."
        case .openFailed(let message):
            return "Could not open the database. \(message)"
        case .notADatabase:
            return "The database could not be unlocked with this key."
        case .notEncrypted:
            return "The database is not SQLCipher. PAT will not open it as a plain file."
        case .sqlite(let message):
            return message
        }
    }
}

/// SQLCipher database. The key is a passphrase the caller keeps in the Keychain.
/// This type does not write the key into the file, a setting, or an error string.
public final class PetStore {
    public let databaseURL: URL
    public private(set) var cipherVersion: String = ""
    private var db: OpaquePointer?

    public init(directory: URL, key: Data) throws {
        guard key.count >= 32 else { throw PetStoreError.weakKey }
        databaseURL = directory.appendingPathComponent("pat.sqlite")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        let opened = databaseURL.path.withCString { path in
            sqlite3_open_v2(path, &handle, flags, nil)
        }
        guard opened == SQLITE_OK, let handle else {
            let message = handle.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "unknown"
            if handle != nil { sqlite3_close(handle) }
            throw PetStoreError.openFailed(message)
        }
        db = handle
        sqlite3_busy_timeout(handle, 3_000)
        do {
            try silenceCipherLog()
            try applyKey(key)
            try probe()
            let version = try readCipherVersion()
            guard !version.isEmpty else { throw PetStoreError.notEncrypted }
            cipherVersion = version
            try migrate()
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: databaseURL.path
            )
        } catch {
            sqlite3_close(handle)
            db = nil
            throw error
        }
    }

    deinit { close() }

    public func close() {
        if db != nil {
            sqlite3_close_v2(db)
            db = nil
        }
    }

    public func recordEvent(kind: String, payload: String) throws {
        try insert(
            "INSERT INTO events (kind, payload, created_at) VALUES (?, ?, ?)",
            strings: [kind, payload, Self.timestamp()]
        )
    }

    public func recordApproval(_ request: ApprovalRequest, decision: ApprovalDecision) throws {
        try withStatement(
            """
            INSERT INTO approvals (id, action, detail, decision, created_at)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              action = excluded.action,
              detail = excluded.detail,
              decision = excluded.decision
            """
        ) { statement in
            try bind(statement, 1, request.id.uuidString)
            try bind(statement, 2, request.action)
            if let detail = request.detail {
                try bind(statement, 3, detail)
            } else {
                sqlite3_bind_null(statement, 3)
            }
            try bind(statement, 4, decision.rawValue)
            try bind(statement, 5, Self.timestamp())
            try stepDone(statement)
        }
    }

    public func setSetting(_ key: String, _ value: String) throws {
        try insert(
            """
            INSERT INTO settings (key, value) VALUES (?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value
            """,
            strings: [key, value]
        )
    }

    public func setting(_ key: String) throws -> String? {
        try withStatement("SELECT value FROM settings WHERE key = ? LIMIT 1") { statement in
            try bind(statement, 1, key)
            guard try stepRow(statement) else { return nil }
            return columnText(statement, 0)
        }
    }

    public func recentEvents(limit: Int) throws -> [StoredEvent] {
        let capped = Int32(max(1, min(limit, 200)))
        return try withStatement(
            "SELECT id, kind, payload, created_at FROM events ORDER BY id DESC LIMIT ?"
        ) { statement in
            sqlite3_bind_int(statement, 1, capped)
            var rows: [StoredEvent] = []
            while try stepRow(statement) {
                rows.append(
                    StoredEvent(
                        id: sqlite3_column_int64(statement, 0),
                        kind: columnText(statement, 1) ?? "",
                        payload: columnText(statement, 2) ?? "",
                        createdAt: Self.date(from: columnText(statement, 3))
                    )
                )
            }
            return rows
        }
    }

    public func recentApprovals(limit: Int) throws -> [StoredApproval] {
        let capped = Int32(max(1, min(limit, 200)))
        return try withStatement(
            """
            SELECT id, action, detail, decision, created_at
            FROM approvals ORDER BY created_at DESC LIMIT ?
            """
        ) { statement in
            sqlite3_bind_int(statement, 1, capped)
            var rows: [StoredApproval] = []
            while try stepRow(statement) {
                let detail = sqlite3_column_type(statement, 2) == SQLITE_NULL
                    ? nil
                    : columnText(statement, 2)
                rows.append(
                    StoredApproval(
                        id: columnText(statement, 0) ?? "",
                        action: columnText(statement, 1) ?? "",
                        detail: detail,
                        decision: columnText(statement, 3) ?? "",
                        createdAt: Self.date(from: columnText(statement, 4))
                    )
                )
            }
            return rows
        }
    }

    private func silenceCipherLog() throws {
        try run("PRAGMA cipher_log_level = NONE")
    }

    private func applyKey(_ key: Data) throws {
        let status = key.withUnsafeBytes { raw -> Int32 in
            sqlite3_key(db, raw.baseAddress, Int32(raw.count))
        }
        guard status == SQLITE_OK else { throw error(status) }
    }

    private func probe() throws {
        try run("SELECT count(*) FROM sqlite_master")
    }

    private func readCipherVersion() throws -> String {
        try withStatement("PRAGMA cipher_version") { statement in
            guard try stepRow(statement), let version = columnText(statement, 0), !version.isEmpty else {
                throw PetStoreError.notEncrypted
            }
            return version
        }
    }

    private func migrate() throws {
        try run(
            """
            CREATE TABLE IF NOT EXISTS events (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              kind TEXT NOT NULL,
              payload TEXT NOT NULL,
              created_at TEXT NOT NULL
            )
            """
        )
        try run(
            """
            CREATE TABLE IF NOT EXISTS approvals (
              id TEXT PRIMARY KEY,
              action TEXT NOT NULL,
              detail TEXT,
              decision TEXT NOT NULL,
              created_at TEXT NOT NULL
            )
            """
        )
        try run(
            """
            CREATE TABLE IF NOT EXISTS settings (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
            """
        )
    }

    private func insert(_ sql: String, strings: [String]) throws {
        try withStatement(sql) { statement in
            for (offset, value) in strings.enumerated() {
                try bind(statement, Int32(offset + 1), value)
            }
            try stepDone(statement)
        }
    }

    private func run(_ sql: String) throws {
        try withStatement(sql) { statement in
            while try stepRow(statement) {}
        }
    }

    private func withStatement<T>(_ sql: String, _ body: (OpaquePointer?) throws -> T) throws -> T {
        guard let db else { throw PetStoreError.openFailed("The database is closed.") }
        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        guard prepared == SQLITE_OK else { throw error(prepared) }
        defer { sqlite3_finalize(statement) }
        return try body(statement)
    }

    private func bind(_ statement: OpaquePointer?, _ index: Int32, _ value: String) throws {
        let status = value.withCString { pat_bind_text(statement, index, $0) }
        guard status == SQLITE_OK else { throw error(status) }
    }

    private func stepDone(_ statement: OpaquePointer?) throws {
        let status = sqlite3_step(statement)
        guard status == SQLITE_DONE else { throw error(status) }
    }

    private func stepRow(_ statement: OpaquePointer?) throws -> Bool {
        let status = sqlite3_step(statement)
        if status == SQLITE_ROW { return true }
        if status == SQLITE_DONE { return false }
        throw error(status)
    }

    private func columnText(_ statement: OpaquePointer?, _ index: Int32) -> String? {
        guard let bytes = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: bytes)
    }

    private func error(_ status: Int32) -> PetStoreError {
        let message = db.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "unknown"
        let lowered = message.lowercased()
        if status == SQLITE_NOTADB || lowered.contains("not a database") || lowered.contains("hmac") {
            return .notADatabase
        }
        return .sqlite("\(message) (\(status))")
    }

    private static let clock: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static func timestamp() -> String {
        clock.string(from: Date())
    }

    private static func date(from text: String?) -> Date {
        guard let text, let date = clock.date(from: text) else { return Date() }
        return date
    }
}
