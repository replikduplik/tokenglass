import Foundation
import GRDB

public struct Message: Equatable, Sendable {
    public var time: Date
    public var chatID: String
    public var isSubagent: Bool
    /// Dosyanın ilk cwd'si. Görünen ada çevirmek arayüzün işi.
    public var project: String?
    public var model: String
    public var speed: String
    public var tokens: TokenCounts
}

public struct ToolCall: Equatable, Sendable {
    public var time: Date
    public var chatID: String
    public var isSubagent: Bool
    public var name: String
    public var chars: Int
    public var images: Int
}

public struct LimitEvent: Equatable, Sendable {
    public var at: Date
    public var resetsAt: Date
}

/// Kalıcı depo. Claude Code eski logları sildiği için log dosyası kaybolsa da mesajlar kalır.
/// Konuşma metni saklanmaz; yalnızca sayılar, proje yolu, sohbet başlığı, araç ve MCP adları.
public final class Store: Sendable {
    private let db: any DatabaseWriter

    public convenience init(path: String) throws { try self.init(DatabasePool(path: path)) }
    public static func inMemory() throws -> Store { try Store(DatabaseQueue()) }

    private init(_ db: any DatabaseWriter) throws {
        self.db = db
        var m = DatabaseMigrator()
        m.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE file (
                    path TEXT PRIMARY KEY, inode INTEGER NOT NULL,
                    offset INTEGER NOT NULL, cwd TEXT);
                CREATE TABLE message (
                    key TEXT PRIMARY KEY, time REAL NOT NULL,
                    chat TEXT NOT NULL, subagent INTEGER NOT NULL, project TEXT,
                    ownerBirth REAL NOT NULL,
                    model TEXT NOT NULL, speed TEXT NOT NULL,
                    input INTEGER NOT NULL, output INTEGER NOT NULL,
                    write5m INTEGER NOT NULL, write1h INTEGER NOT NULL, cacheRead INTEGER NOT NULL);
                CREATE INDEX message_time ON message(time);
                CREATE INDEX message_chat ON message(chat);
                CREATE TABLE chat (
                    id TEXT PRIMARY KEY, title TEXT NOT NULL, custom INTEGER NOT NULL);
                CREATE TABLE limitEvent (
                    at REAL PRIMARY KEY, resetsAt REAL NOT NULL);
                """)
        }
        // Araç verisi. Loglar baştan okunur (cwd ve inode kalır); kayıtlar tekilleştiği için güvenli.
        m.registerMigration("v2") { db in
            try db.execute(sql: """
                CREATE TABLE tool (
                    id TEXT PRIMARY KEY, ownerBirth REAL NOT NULL,
                    chat TEXT NOT NULL, subagent INTEGER NOT NULL,
                    time REAL, name TEXT, chars INTEGER, images INTEGER, error INTEGER);
                CREATE INDEX tool_time ON tool(time);
                CREATE TABLE mcpLoaded (
                    chat TEXT NOT NULL, server TEXT NOT NULL, PRIMARY KEY (chat, server));
                UPDATE file SET offset = 0;
                """)
        }
        try m.migrate(db)
    }

    // MARK: Yazma

    func position(of path: String) throws -> (inode: UInt64, offset: UInt64, cwd: String?)? {
        try db.read { db in
            try Row.fetchOne(db, sql: "SELECT inode, offset, cwd FROM file WHERE path = ?", arguments: [path])
                .map { (UInt64(bitPattern: $0["inode"] as Int64), UInt64($0["offset"] as Int64), $0["cwd"]) }
        }
    }

    /// Eklenen yeni mesaj sayısını döndürür.
    func ingest(_ events: [LogEvent], file: LogFile, cwd: String?, offset: UInt64) throws -> Int {
        try db.write { db in
            let count = { try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message") ?? 0 }
            let before = try count()
            for e in events {
                switch e {
                case .usage(let u):
                    // Çatışmada sahiplik birthtime'ı en eski dosyaya geçer; sayılar alan başına en büyük.
                    try db.execute(sql: """
                        INSERT INTO message VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)
                        ON CONFLICT(key) DO UPDATE SET
                            time = min(time, excluded.time),
                            chat = iif(excluded.ownerBirth < ownerBirth, excluded.chat, chat),
                            subagent = iif(excluded.ownerBirth < ownerBirth, excluded.subagent, subagent),
                            project = iif(excluded.ownerBirth < ownerBirth, excluded.project, project),
                            ownerBirth = min(ownerBirth, excluded.ownerBirth),
                            input = max(input, excluded.input), output = max(output, excluded.output),
                            write5m = max(write5m, excluded.write5m), write1h = max(write1h, excluded.write1h),
                            cacheRead = max(cacheRead, excluded.cacheRead)
                        """, arguments: [
                            u.key, u.time.timeIntervalSince1970, file.chatID, file.isSubagent, cwd,
                            file.birth.timeIntervalSince1970, u.model, u.speed,
                            u.tokens.input, u.tokens.output, u.tokens.write5m, u.tokens.write1h, u.tokens.cacheRead])
                case .title(let t, let custom):
                    // Elle verilen başlık otomatik olanla ezilmez.
                    try db.execute(sql: """
                        INSERT INTO chat VALUES (?,?,?)
                        ON CONFLICT(id) DO UPDATE SET title = excluded.title, custom = excluded.custom
                        WHERE excluded.custom >= custom
                        """, arguments: [file.chatID, t, custom])
                case .limit(let at, let resetsAt):
                    try db.execute(sql: "INSERT OR IGNORE INTO limitEvent VALUES (?,?)",
                                   arguments: [at.timeIntervalSince1970, resetsAt.timeIntervalSince1970])
                case .toolUse(let id, let time, let name):
                    try tool(db, id, file, time: time.timeIntervalSince1970, name: name)
                case .toolResult(let id, let chars, let images, let error):
                    try tool(db, id, file, chars: chars, images: images, error: error)
                case .mcpLoaded(let server):
                    if !file.isSubagent {
                        try db.execute(sql: "INSERT OR IGNORE INTO mcpLoaded VALUES (?,?)", arguments: [file.chatID, server])
                    }
                case .cwd: break
                }
            }
            // Mesaj cwd görülmeden geldiyse sonradan tamamlanır.
            if let cwd {
                try db.execute(sql: """
                    UPDATE message SET project = ? WHERE chat = ? AND project IS NULL AND ownerBirth = ?
                    """, arguments: [cwd, file.chatID, file.birth.timeIntervalSince1970])
            }
            try db.execute(sql: "INSERT OR REPLACE INTO file VALUES (?,?,?,?)",
                           arguments: [file.path, Int64(bitPattern: file.inode), Int64(offset), cwd])
            return try count() - before
        }
    }

    /// Çağrı ve sonuç ayrı satırlarda, ayrı taramalarda gelebilir: gelen yarı diğerini tamamlar.
    /// Kopyalanan satırda sahiplik, mesajdaki gibi, en eski dosyanındır.
    private func tool(_ db: Database, _ id: String, _ file: LogFile, time: Double? = nil, name: String? = nil,
                      chars: Int? = nil, images: Int? = nil, error: Bool? = nil) throws {
        try db.execute(sql: """
            INSERT INTO tool VALUES (?,?,?,?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET
                chat = iif(excluded.ownerBirth < ownerBirth, excluded.chat, chat),
                subagent = iif(excluded.ownerBirth < ownerBirth, excluded.subagent, subagent),
                ownerBirth = min(ownerBirth, excluded.ownerBirth),
                time = coalesce(time, excluded.time), name = coalesce(name, excluded.name),
                chars = coalesce(chars, excluded.chars), images = coalesce(images, excluded.images),
                error = coalesce(error, excluded.error)
            """, arguments: [id, file.birth.timeIntervalSince1970, file.chatID, file.isSubagent, time, name, chars, images, error])
    }

    // MARK: Okuma

    /// Sonucu gelmiş araç çağrıları.
    public func toolCalls(from: Date, to: Date) throws -> [ToolCall] {
        try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM tool WHERE time >= ? AND time <= ? AND name IS NOT NULL AND chars IS NOT NULL ORDER BY time, id
                """, arguments: [from.timeIntervalSince1970, to.timeIntervalSince1970]).map {
                ToolCall(time: Date(timeIntervalSince1970: $0["time"]), chatID: $0["chat"], isSubagent: $0["subagent"],
                         name: $0["name"], chars: $0["chars"], images: $0["images"] ?? 0)
            }
        }
    }

    /// Sohbet → yüklenen MCP sunucuları.
    public func mcpLoads() throws -> [String: Set<String>] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT chat, server FROM mcpLoaded")
                .reduce(into: [:]) { $0[$1["chat"] as String, default: []].insert($1["server"]) }
        }
    }

    /// [from, to) aralığındaki mesajlar, zaman sırasıyla.
    public func messages(from: Date = .distantPast, to: Date = .distantFuture, chatID: String? = nil) throws -> [Message] {
        try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM message WHERE time >= ? AND time < ? AND (? IS NULL OR chat = ?) ORDER BY time, key
                """, arguments: [from.timeIntervalSince1970, to.timeIntervalSince1970, chatID, chatID]).map {
                Message(time: Date(timeIntervalSince1970: $0["time"]), chatID: $0["chat"],
                        isSubagent: $0["subagent"], project: $0["project"], model: $0["model"], speed: $0["speed"],
                        tokens: TokenCounts(input: $0["input"], output: $0["output"], write5m: $0["write5m"],
                                            write1h: $0["write1h"], cacheRead: $0["cacheRead"]))
            }
        }
    }

    /// `date` ve öncesinde oturum zincirinin kesin koptuğu son mesajın anı; yoksa en baş.
    /// Limitli bir oturum son mesajından en çok 10 saat sonra biter, o kadar boşluk zinciri sıfırlar.
    public func sessionAnchor(before date: Date) throws -> Date {
        try db.read { db in
            let t = try Double.fetchOne(db, sql: """
                SELECT max(time) FROM (SELECT time, time - lag(time) OVER (ORDER BY time) AS gap
                                       FROM message WHERE time <= ?) WHERE gap >= ?
                """, arguments: [date.timeIntervalSince1970, 2 * UsageWindow.length])
            return t.map { Date(timeIntervalSince1970: $0) } ?? .distantPast
        }
    }

    /// Kullanım olan çeyrek saatler (başlangıçları), eskiden yeniye. Bütün saat dilimleri çeyreğe denk geldiği için günler şaşmaz.
    public func activity() throws -> [Date] {
        try db.read { db in
            try Double.fetchAll(db, sql: "SELECT DISTINCT CAST(time / 900 AS INTEGER) * 900.0 AS t FROM message ORDER BY t")
                .map { Date(timeIntervalSince1970: $0) }
        }
    }

    /// İlk mesajın anı.
    public func firstMessage() throws -> Date? {
        try db.read { try Double.fetchOne($0, sql: "SELECT min(time) FROM message") }.map { Date(timeIntervalSince1970: $0) }
    }

    /// `date` öncesindeki mesajların özeti: değişmediyse kapanmış haftalar yeniden hesaplanmaz.
    public func fingerprint(before date: Date) throws -> String {
        try db.read { db in
            try Row.fetchOne(db, sql: """
                SELECT count(*) || '/' || count(project) || '/' || coalesce(sum(input), 0) || '/' || coalesce(sum(output), 0)
                    || '/' || coalesce(sum(write5m + write1h + cacheRead), 0) || '/' || coalesce(sum(ownerBirth), 0) AS f
                FROM message WHERE time < ?
                """, arguments: [date.timeIntervalSince1970])!["f"]
        }
    }

    public func isEmpty() throws -> Bool {
        try db.read { try !(Bool.fetchOne($0, sql: "SELECT EXISTS (SELECT 1 FROM message)") ?? false) }
    }

    /// Sohbetlerin ilk ana (alt ajan olmayan) mesajının anı.
    public func chatStarts() throws -> [String: Date] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT chat, min(time) AS t FROM message WHERE subagent = 0 GROUP BY chat")
                .reduce(into: [:]) { $0[$1["chat"]] = Date(timeIntervalSince1970: $1["t"]) }
        }
    }

    public func titles() throws -> [String: String] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT id, title FROM chat").reduce(into: [:]) { $0[$1["id"]] = $1["title"] as String }
        }
    }

    public func limitEvents() throws -> [LimitEvent] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT at, resetsAt FROM limitEvent ORDER BY at").map {
                LimitEvent(at: Date(timeIntervalSince1970: $0["at"]), resetsAt: Date(timeIntervalSince1970: $0["resetsAt"]))
            }
        }
    }
}
