import Foundation
import SQLite3

/// Tells SQLite to copy bound text immediately (the Swift string may not outlive the call).
private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum SQLiteDictionaryError: Error, Equatable, CustomStringConvertible {
    case openFailed(String)
    case statementFailed(String)
    case executionFailed(String)

    public var description: String {
        switch self {
        case .openFailed(let message): return "Failed to open dictionary database: \(message)"
        case .statementFailed(let message): return "SQLite statement failed: \(message)"
        case .executionFailed(let message): return "SQLite execution failed: \(message)"
        }
    }
}

public protocol DictionaryStoring: Sendable {
    func lookup(normalizedTerm: String) throws -> [DictionaryEntry]
}

/// Read-only SQLite-backed dictionary store. Thread safety is provided by `NSLock`.
public final class SQLiteDictionaryStore: DictionaryStoring, @unchecked Sendable {
    private let database: OpaquePointer
    private let lock = NSLock()

    public init(url: URL) throws {
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY, nil)
        guard status == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open \(url.path)"
            sqlite3_close(handle)
            throw SQLiteDictionaryError.openFailed(message)
        }
        self.database = handle
    }

    deinit {
        sqlite3_close(database)
    }

    public func lookup(normalizedTerm: String) throws -> [DictionaryEntry] {
        lock.lock()
        defer { lock.unlock() }

        let sql = """
        SELECT id, headword, normalized, pos, ipa, meanings_json, examples_json, freq_rank
        FROM entries
        WHERE normalized = ?
        ORDER BY freq_rank ASC, id ASC;
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw SQLiteDictionaryError.statementFailed(String(cString: sqlite3_errmsg(database)))
        }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, normalizedTerm, -1, sqliteTransient)

        var entries: [DictionaryEntry] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            entries.append(
                DictionaryEntry(
                    id: Int(sqlite3_column_int64(statement, 0)),
                    headword: Self.text(statement, 1) ?? "",
                    normalized: Self.text(statement, 2) ?? "",
                    pos: Self.text(statement, 3) ?? "",
                    ipa: Self.text(statement, 4),
                    meanings: Self.decodeStrings(Self.text(statement, 5)),
                    examples: Self.decodeStrings(Self.text(statement, 6)),
                    freqRank: sqlite3_column_type(statement, 7) == SQLITE_NULL
                        ? 999_999
                        : Int(sqlite3_column_int64(statement, 7))
                )
            )
        }
        return entries
    }

    /// Creates the `entries` table and its normalized index, then inserts all entries.
    public static func createDatabase(at url: URL, entries: [DictionaryEntry]) throws {
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard status == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open \(url.path)"
            sqlite3_close(handle)
            throw SQLiteDictionaryError.openFailed(message)
        }
        defer { sqlite3_close(handle) }

        try execute(handle, """
        CREATE TABLE IF NOT EXISTS entries (
            id INTEGER PRIMARY KEY,
            headword TEXT NOT NULL,
            normalized TEXT NOT NULL,
            pos TEXT NOT NULL,
            ipa TEXT,
            meanings_json TEXT NOT NULL,
            examples_json TEXT,
            freq_rank INTEGER DEFAULT 999999
        );
        """)
        try execute(handle, "CREATE INDEX IF NOT EXISTS idx_entries_normalized ON entries(normalized);")

        try execute(handle, "BEGIN IMMEDIATE TRANSACTION;")
        do {
            let sql = """
            INSERT OR REPLACE INTO entries
                (id, headword, normalized, pos, ipa, meanings_json, examples_json, freq_rank)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?);
            """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
                  let statement else {
                throw SQLiteDictionaryError.statementFailed(String(cString: sqlite3_errmsg(handle)))
            }
            defer { sqlite3_finalize(statement) }

            let encoder = JSONEncoder()
            for entry in entries {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)

                sqlite3_bind_int64(statement, 1, Int64(entry.id))
                sqlite3_bind_text(statement, 2, entry.headword, -1, sqliteTransient)
                sqlite3_bind_text(statement, 3, entry.normalized, -1, sqliteTransient)
                sqlite3_bind_text(statement, 4, entry.pos, -1, sqliteTransient)
                bindText(entry.ipa, to: statement, at: 5)
                sqlite3_bind_text(statement, 6, try encodeStrings(entry.meanings, using: encoder), -1, sqliteTransient)
                bindText(
                    entry.examples.isEmpty ? nil : try encodeStrings(entry.examples, using: encoder),
                    to: statement,
                    at: 7
                )
                sqlite3_bind_int64(statement, 8, Int64(entry.freqRank))

                guard sqlite3_step(statement) == SQLITE_DONE else {
                    throw SQLiteDictionaryError.executionFailed(String(cString: sqlite3_errmsg(handle)))
                }
            }
            try execute(handle, "COMMIT;")
        } catch {
            try? execute(handle, "ROLLBACK;")
            throw error
        }
    }

    private static func text(_ statement: OpaquePointer, _ column: Int32) -> String? {
        guard let pointer = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: pointer)
    }

    private static func decodeStrings(_ json: String?) -> [String] {
        guard let json, let data = json.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    private static func encodeStrings(_ values: [String], using encoder: JSONEncoder) throws -> String {
        String(decoding: try encoder.encode(values), as: UTF8.self)
    }

    private static func bindText(_ value: String?, to statement: OpaquePointer, at index: Int32) {
        if let value {
            sqlite3_bind_text(statement, index, value, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    private static func execute(_ database: OpaquePointer, _ sql: String) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(database, sql, nil, nil, &errorMessage) == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(database))
            sqlite3_free(errorMessage)
            throw SQLiteDictionaryError.executionFailed(message)
        }
    }
}
