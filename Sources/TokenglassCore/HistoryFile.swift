import Foundation
import GRDB

/// Dışa aktarılan geçmiş dosyası: deponun log konumları olmayan, sıkıştırılmış kopyası (SQLite).
public enum HistoryFile {
    public static let ext = "tokenglass"
    public static let notice = "The file includes project names, folder paths, session titles and SSH connection names. It doesn't include your conversations."

    public enum Failure: Error, Equatable { case notHistory, newer }

    /// "TKGL": başka bir SQLite dosyası geçmiş sanılmasın.
    static let id = 0x544B_474C
    /// Codex adımı taşıyan dosyanın göçlerine yazılır: Codex'i bilmeyen sürüm (1.1.1 ve öncesi) onu Claude'a katmasın, "newer" desin.
    static let codexMark = "codex"

    /// Dosyadaki ilk ve son kullanımın anı; boşsa nil. Geçmiş dosyası değilse `Failure` atar.
    public static func range(of url: URL) throws -> ClosedRange<Date>? {
        try withChecked(url) { copy in
            try copy.read { db in
                let r = try Row.fetchOne(db, sql: "SELECT min(time) AS a, max(time) AS b FROM message")!
                guard let a = r["a"] as Double?, let b = r["b"] as Double? else { return nil }
                return Date(timeIntervalSince1970: a)...Date(timeIntervalSince1970: b)
            }
        }
    }

    /// Kullanıcının dosyası hiç açılmaz: geçici kopyası denetlenir ve okunur.
    static func withChecked<T>(_ url: URL, _ body: (DatabaseQueue) throws -> T) throws -> T {
        try withTemporary { copy in
            try FileManager.default.copyItem(at: url, to: copy)
            let q: DatabaseQueue
            do {
                q = try DatabaseQueue(path: copy.path(percentEncoded: false))
                try q.read(checkSchema)
                // Eski sürümün dosyası: şeması o sürümünkiyle birebir aynı bulundu, bugünküne taşınır.
                try Store.migrator.migrate(q)
                try q.read(checkValues)
            } catch is DatabaseError { throw Failure.notHistory }
            return try body(q)
        }
    }

    static func withTemporary<T>(_ body: (URL) throws -> T) throws -> T {
        let dir = FileManager.default.temporaryDirectory.appending(path: "tokenglass-history-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        return try body(dir.appending(path: "history.sqlite"))
    }

    /// Dosya dışarıdan gelir: şema onu yazan sürümünkiyle birebir aynı olmalı (tetik, görünüm yok).
    private static func checkSchema(_ db: Database) throws {
        guard try Int.fetchOne(db, sql: "PRAGMA application_id") == id else { throw Failure.notHistory }
        guard try String.fetchOne(db, sql: "PRAGMA quick_check") == "ok" else { throw Failure.notHistory }
        guard try db.tableExists("grdb_migrations") else { throw Failure.notHistory }
        let found = try Set(String.fetchAll(db, sql: "SELECT CAST(identifier AS TEXT) FROM grdb_migrations WHERE identifier IS NOT NULL"))
            .subtracting([codexMark])
        let versions = Store.migrator.migrations
        if !found.isSubset(of: versions) { throw Failure.newer }
        guard let last = versions.prefix(found.count).last, found == Set(versions.prefix(found.count)),
              try schema(db) == Store.schema(upTo: last) else { throw Failure.notHistory }
    }

    /// Her değer beklenen türde ve aralıkta mı?
    private static func checkValues(_ db: Database) throws {
        for table in Store.historyTables {
            for c in try Row.fetchAll(db, sql: "PRAGMA table_info(\(table))") {
                let name: String = c["name"]
                let valid = switch c["type"] as String {
                case "TEXT": "typeof(\(name)) = 'text'"
                case "REAL": "typeof(\(name)) = 'real' AND \(name) BETWEEN 0 AND 1e11"
                default: "typeof(\(name)) = 'integer' AND \(name) BETWEEN 0 AND "
                    + (["subagent", "custom", "error"].contains(name) ? "1" : "1000000000000")
                }
                let required: Bool = (c["notnull"] as Int) != 0 || (c["pk"] as Int) != 0
                let bad = "NOT (\(valid))" + (required ? "" : " AND \(name) IS NOT NULL")
                if try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM \(table) WHERE \(bad))")! { throw Failure.notHistory }
            }
        }
    }

    /// Nesneler ve tanımları; girinti farkı sayılmaz.
    static func schema(_ db: Database) throws -> Set<String> {
        try Set(Row.fetchAll(db, sql: "SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\'").map {
            "\($0["type"] as String) \($0["name"] as String) \(($0["sql"] as String).split(whereSeparator: \.isWhitespace).joined(separator: " "))"
        })
    }

    // MARK: Metinler

    public static func name(for date: Date, timeZone: TimeZone = .current) -> String {
        "Tokenglass \(date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())).\(ext)"
    }

    public static func question(for range: ClosedRange<Date>, timeZone: TimeZone = .current) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        let a = range.lowerBound, b = range.upperBound
        let span = c.isDate(a, inSameDayAs: b) ? day(b, timeZone)
            : c.isDate(a, equalTo: b, toGranularity: .year) ? "\(day(a, timeZone, year: false)) to \(day(b, timeZone))"
            : "\(day(a, timeZone)) to \(day(b, timeZone))"
        return "It has usage from \(span). It is added to the history on this Mac, and nothing is counted twice. This can't be undone."
    }

    static func day(_ date: Date, _ timeZone: TimeZone, year: Bool = true) -> String {
        var f = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: timeZone)
            .month(.abbreviated).day()
        if year { f = f.year() }
        return date.formatted(f)
    }
}

public struct HistoryImport: Equatable, Sendable {
    public var changed: Bool
    /// Daha önce hiç kullanım kaydı olmayan günler.
    public var daysAdded: Int
    /// Birleşen geçmişin başı.
    public var start: Date?

    /// Dosya boş.
    public static let nothing = HistoryImport(changed: false, daysAdded: 0)

    public var title: String { changed ? "History imported" : "Nothing new to import" }

    public func detail(timeZone: TimeZone = .current) -> String {
        guard changed else { return "This history is already on this Mac." }
        guard daysAdded > 0, let start else { return "Some usage was added to days you already had." }
        return "\(Format.count(daysAdded, "day")) \(daysAdded == 1 ? "was" : "were") added. Your history now starts on \(HistoryFile.day(start, timeZone))."
    }
}

extension Store {
    /// `file` ve `fileTime` dışında hepsi: log konumları başka Mac'te satır atlatır.
    static let historyTables = ["message", "chat", "limitEvent", "tool", "mcpLoaded", "turnEnd", "copied", "costState", "extra", "chatMachine",
                                "addonLoad", "addonUse", "prompt"]

    /// Son göçü `last` olan sürümün şeması.
    static func schema(upTo last: String) throws -> Set<String> {
        let q = try DatabaseQueue()
        try migrator.migrate(q, upTo: last)
        return try q.read(HistoryFile.schema)
    }

    public func exportHistory(to url: URL) throws {
        try HistoryFile.withTemporary { copy in
            try db.writeWithoutTransaction { try $0.execute(sql: "VACUUM INTO ?", arguments: [copy.path(percentEncoded: false)]) }
            let q = try DatabaseQueue(path: copy.path(percentEncoded: false))
            try q.writeWithoutTransaction {
                // Son VACUUM silinen yolları dosyadan da çıkarır.
                try $0.execute(sql: """
                    DELETE FROM file; DELETE FROM fileTime; DELETE FROM pending;
                    INSERT INTO grdb_migrations SELECT '\(HistoryFile.codexMark)' WHERE EXISTS (SELECT 1 FROM message WHERE chat GLOB 'codex:*');
                    PRAGMA application_id = \(HistoryFile.id);
                    VACUUM;
                    """)
            }
            try q.close()
            try Data(contentsOf: copy).write(to: url, options: .atomic)
        }
    }

    /// Dosyadaki geçmişi depoya katar: aynı kayıt bir kez sayılır. Tek işlem: hata olursa hiçbir şey değişmez.
    public func importHistory(from url: URL, calendar: Calendar = .current) throws -> HistoryImport {
        try HistoryFile.withChecked(url) { source in
            let path = source.path
            try source.close()
            return try db.writeWithoutTransaction { db in
                try db.execute(sql: "ATTACH DATABASE ? AS imported", arguments: [path])
                defer { try? db.execute(sql: "DETACH DATABASE imported") }
                var result = HistoryImport(changed: false, daysAdded: 0)
                try db.inTransaction {
                    // Bekleyen hesap içe aktarmanın değişikliği sayılmasın.
                    try Self.updateUnlogged(db)
                    let state = try Self.state(db), days = try Self.days(db, calendar)
                    try Self.merge(db)
                    try Self.updateUnlogged(db)
                    let after = try Self.days(db, calendar)
                    result.changed = try Self.state(db) != state
                    result.daysAdded = after.subtracting(days).count
                    result.start = try Double.fetchOne(db, sql: "SELECT min(time) FROM message").map { Date(timeIntervalSince1970: $0) }
                    return .commit
                }
                return result
            }
        }
    }

    /// Çatışma kuralları `ingest` ile aynı; logsuz pay taşınmaz, yeniden hesaplanır.
    private static func merge(_ db: Database) throws {
        // Adım iki depoda farklı sohbete yazılmışsa ikisi de onu görür (bkz. `ingest`). Birleşmeden önce: sahip değişir.
        try db.execute(sql: """
            INSERT OR IGNORE INTO main.copied
                SELECT i.chat, i.key FROM imported.message i JOIN main.message m USING (key) WHERE i.chat != m.chat
                UNION SELECT m.chat, m.key FROM imported.message i JOIN main.message m USING (key) WHERE i.chat != m.chat;
            """)
        try db.execute(sql: """
            INSERT INTO main.message SELECT * FROM imported.message WHERE true
            ON CONFLICT(key) DO UPDATE SET
                time = min(time, excluded.time),
                chat = iif(excluded.ownerBirth < ownerBirth, excluded.chat, chat),
                subagent = iif(excluded.ownerBirth < ownerBirth, excluded.subagent, subagent),
                project = coalesce(iif(excluded.ownerBirth < ownerBirth, excluded.project, project), project, excluded.project),
                ownerBirth = min(ownerBirth, excluded.ownerBirth),
                input = max(input, excluded.input), output = max(output, excluded.output),
                write5m = max(write5m, excluded.write5m), write1h = max(write1h, excluded.write1h),
                cacheRead = max(cacheRead, excluded.cacheRead);
            INSERT INTO main.tool SELECT * FROM imported.tool WHERE true
            ON CONFLICT(id) DO UPDATE SET
                chat = iif(excluded.ownerBirth < ownerBirth, excluded.chat, chat),
                subagent = iif(excluded.ownerBirth < ownerBirth, excluded.subagent, subagent),
                ownerBirth = min(ownerBirth, excluded.ownerBirth),
                time = coalesce(time, excluded.time), name = coalesce(name, excluded.name),
                chars = coalesce(chars, excluded.chars), images = coalesce(images, excluded.images),
                error = coalesce(error, excluded.error);
            INSERT INTO main.chat SELECT * FROM imported.chat WHERE true
            ON CONFLICT(id) DO UPDATE SET title = excluded.title, custom = excluded.custom WHERE excluded.custom > custom;
            INSERT INTO main.addonLoad SELECT * FROM imported.addonLoad WHERE true
            ON CONFLICT DO UPDATE SET tokens = max(tokens, excluded.tokens), items = max(items, excluded.items);
            """)
        for table in historyTables where !["message", "tool", "chat", "extra", "addonLoad"].contains(table) {
            try db.execute(sql: "INSERT OR IGNORE INTO main.\(table) SELECT * FROM imported.\(table)")
        }
        try db.execute(sql: """
            INSERT OR IGNORE INTO main.pending SELECT chat FROM imported.message UNION SELECT chat FROM imported.costState;
            INSERT OR IGNORE INTO main.pending SELECT c.chat FROM main.copied c JOIN imported.message m USING (key);
            """)
    }

    private static func state(_ db: Database) throws -> String {
        try String.fetchOne(db, sql: """
            SELECT (SELECT count(*) || '/' || count(project) || '/' || total(input + output + write5m + write1h + cacheRead) FROM message)
            || '/' || (SELECT count(*) || '/' || total(input + output + write5m + write1h + cacheRead) FROM extra)
            || '/' || (SELECT count(*) || '/' || count(name) || '/' || count(chars) FROM tool)
            || '/' || (SELECT count(*) || '/' || total(custom) FROM chat)
            || '/' || (SELECT count(*) FROM limitEvent) || '/' || (SELECT count(*) FROM mcpLoaded)
            || '/' || (SELECT count(*) FROM chatMachine)
            || '/' || (SELECT count(*) || '/' || total(tokens + items) FROM addonLoad)
            || '/' || (SELECT count(*) FROM addonUse) || '/' || (SELECT count(*) FROM prompt)
            """)!
    }

    private static func days(_ db: Database, _ calendar: Calendar) throws -> Set<Date> {
        try Set(Double.fetchAll(db, sql: "SELECT DISTINCT CAST(time / 900 AS INTEGER) * 900.0 FROM message")
            .map { calendar.startOfDay(for: Date(timeIntervalSince1970: $0)) })
    }
}
