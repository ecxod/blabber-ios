import Foundation
import SQLite3

enum MessageSearchChecks {
    static func run() throws {
        var db: OpaquePointer?
        guard sqlite3_open(":memory:", &db) == SQLITE_OK else { throw failure("Cannot open fixture") }
        defer { sqlite3_close(db) }
        func execute(_ sql: String) throws {
            var message: UnsafeMutablePointer<CChar>?
            guard sqlite3_exec(db, sql, nil, nil, &message) == SQLITE_OK else {
                let reason = message.map { String(cString: $0) } ?? "SQLite failure"
                sqlite3_free(message)
                throw failure(reason)
            }
        }
        func ids(_ query: String) throws -> [Int] {
            guard let expression = MessageSearchQuery.expression(query) else { return [] }
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT rowid FROM blabber_message_fts WHERE blabber_message_fts MATCH ? ORDER BY rowid", -1, &statement, nil) == SQLITE_OK else { throw failure("Prepare failed") }
            defer { sqlite3_finalize(statement) }
            return try expression.withCString { pointer in
                defer { sqlite3_clear_bindings(statement) }
                guard sqlite3_bind_text(statement, 1, pointer, -1, nil) == SQLITE_OK else { throw failure("Bind failed") }
                var result: [Int] = []
                var step = sqlite3_step(statement)
                while step == SQLITE_ROW { result.append(Int(sqlite3_column_int64(statement, 0))); step = sqlite3_step(statement) }
                guard step == SQLITE_DONE else { throw failure("FTS input failed") }
                return result
            }
        }
        try execute("CREATE TABLE chat_history(id INTEGER PRIMARY KEY, data TEXT); INSERT INTO chat_history VALUES(1, 'Hallo schöne Welt'), (2, 'Bună ziua școală'), (3, 'hello from England');")
        guard let migration = Bundle.main.url(forResource: "message-search-index", withExtension: "sql") else { throw failure("Missing production migration") }
        try execute(String(contentsOf: migration, encoding: .utf8))
        guard try ids("schone") == [1], try ids("scoala") == [2], try ids("hell from") == [3] else { throw failure("Old history/Unicode/prefix search failed") }
        guard try ids("📷 *** \"").isEmpty, try ids("\" OR not").isEmpty else { throw failure("Punctuation or FTS operators must be harmless") }
        try execute("UPDATE chat_history SET data='Neue Nachricht' WHERE id=1; DELETE FROM chat_history WHERE id=2; INSERT INTO chat_history VALUES(4, 'Recovered text');")
        guard try ids("schone").isEmpty, try ids("scoala").isEmpty, try ids("Nachricht") == [1], try ids("Recovered") == [4] else { throw failure("Edited/deleted/recovered message index is stale") }
        print("PASS: native SQLite FTS migration, old history, Unicode, literal queries and edit/delete recovery")
    }
    private static func failure(_ text: String) -> NSError { NSError(domain: "MessageSearchSmoke", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }
}
