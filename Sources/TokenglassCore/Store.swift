import Foundation
import GRDB

public struct Message: Equatable, Sendable {
    public var time: Date
    public var chatID: String
    public var isSubagent: Bool
    /// The file's first cwd. Turning it into a display name is the UI's job.
    public var project: String?
    public var model: String
    public var speed: String
    public var tokens: TokenCounts
    /// Not a step: the share of calls that aren't logged (`Unlogged`). Only counts toward tokens and cost.
    public var isExtra = false
    /// The computer the chat ran on; empty = this Mac.
    public var machine = ""
}

public struct ToolCall: Equatable, Sendable {
    public var time: Date
    public var chatID: String
    public var isSubagent: Bool
    public var name: String
    public var chars: Int
    public var images: Int
}

/// The prompt that started a turn; `next`: the one after it in the same chat.
public struct TurnStart: Equatable, Sendable {
    public var chatID: String
    public var time: Date
    public var next: Date?
}

public struct LimitEvent: Codable, Equatable, Sendable {
    public var at: Date
    public var resetsAt: Date

    public init(at: Date, resetsAt: Date) {
        self.at = at
        self.resetsAt = resetsAt
    }
}

/// The permanent store. Claude Code deletes old logs, so messages stay here even when the log file is gone.
/// No conversation text is kept; only numbers, the project's path, the chat's title and the names of tools and MCPs.
public final class Store: Sendable {
    let db: any DatabaseWriter

    public convenience init(path: String) throws { try self.init(DatabasePool(path: path)) }
    public static func inMemory() throws -> Store { try Store(DatabaseQueue()) }

    private init(_ db: any DatabaseWriter) throws {
        self.db = db
        try Self.migrator.migrate(db)
    }

    static let migrator: DatabaseMigrator = {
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
        // Tool data. Logs are read again from the start (cwd and inode stay); safe, because records are deduplicated.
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
        // Calls that aren't logged. Separate tables, so that the previous version can open the same store.
        m.registerMigration("v3") { db in
            try db.execute(sql: """
                CREATE TABLE fileTime (path TEXT PRIMARY KEY, offset INTEGER NOT NULL, last TEXT);
                CREATE TABLE turnEnd (key TEXT PRIMARY KEY);
                CREATE TABLE copied (chat TEXT NOT NULL, key TEXT NOT NULL, PRIMARY KEY (chat, key));
                CREATE TABLE costState (
                    chat TEXT NOT NULL, at REAL NOT NULL, model TEXT NOT NULL,
                    input INTEGER NOT NULL, output INTEGER NOT NULL,
                    write5m INTEGER NOT NULL, write1h INTEGER NOT NULL, cacheRead INTEGER NOT NULL,
                    PRIMARY KEY (chat, at, model));
                CREATE TABLE extra (
                    chat TEXT NOT NULL, key TEXT NOT NULL, model TEXT NOT NULL,
                    input INTEGER NOT NULL, output INTEGER NOT NULL,
                    write5m INTEGER NOT NULL, write1h INTEGER NOT NULL, cacheRead INTEGER NOT NULL,
                    PRIMARY KEY (chat, key, model));
                CREATE TABLE pending (chat TEXT PRIMARY KEY);
                UPDATE file SET offset = 0;
                """)
        }
        // The desktop app's SSH sessions. A separate table, so that the previous version can open the same store.
        m.registerMigration("chatMachine") { db in
            try db.execute(sql: "CREATE TABLE chatMachine (chat TEXT PRIMARY KEY, machine TEXT NOT NULL)")
        }
        // Fixed extras of add-ons, and skill calls. Logs are read again from the start; safe, because records are deduplicated.
        m.registerMigration("addons") { db in
            try db.execute(sql: """
                CREATE TABLE addonLoad (
                    chat TEXT NOT NULL, name TEXT NOT NULL, source TEXT NOT NULL,
                    tokens INTEGER NOT NULL, items INTEGER NOT NULL, PRIMARY KEY (chat, name, source));
                CREATE TABLE addonUse (chat TEXT NOT NULL, name TEXT NOT NULL, PRIMARY KEY (chat, name));
                UPDATE file SET offset = 0;
                """)
        }
        // Messages that start a turn (Claude at work). Logs are read again from the start; safe, because records are deduplicated.
        m.registerMigration("prompt") { db in
            try db.execute(sql: """
                CREATE TABLE prompt (chat TEXT NOT NULL, time REAL NOT NULL, PRIMARY KEY (chat, time));
                UPDATE file SET offset = 0;
                """)
        }
        return m
    }()

    // MARK: Writing

    /// If not `complete`, an earlier version (before v3) moved the position on: the totals in those lines weren't read.
    func position(of path: String) throws -> (inode: UInt64, offset: UInt64, cwd: String?, last: String?, complete: Bool)? {
        try db.read { db in
            try Row.fetchOne(db, sql: "SELECT f.*, t.last, t.offset IS f.offset AS complete FROM file f LEFT JOIN fileTime t USING (path) WHERE path = ?", arguments: [path])
                .map { (UInt64(bitPattern: $0["inode"] as Int64), UInt64($0["offset"] as Int64), $0["cwd"], $0["last"], $0["complete"]) }
        }
    }

    /// Returns the number of new messages added.
    func ingest(_ events: [LogEvent], file: LogFile, cwd: String?, offset: UInt64, last: String? = nil) throws -> Int {
        var file = file
        var chats: Set<String> = []
        return try db.write { db in
            let count = { try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message") ?? 0 }
            let before = try count()
            for e in events {
                switch e {
                case .usage(let u):
                    chats.insert(file.chatID)
                    let owner = try String.fetchOne(db, sql: "SELECT chat FROM message WHERE key = ?", arguments: [u.key])
                    if let owner, owner != file.chatID {
                        for chat in [owner, file.chatID] {
                            try db.execute(sql: "INSERT OR IGNORE INTO copied VALUES (?,?)", arguments: [chat, u.key])
                            try db.execute(sql: "INSERT OR IGNORE INTO pending VALUES (?)", arguments: [chat])
                        }
                    }
                    if u.endsTurn, !file.isSubagent {
                        try db.execute(sql: "INSERT OR IGNORE INTO turnEnd VALUES (?)", arguments: [u.key])
                    }
                    // On a conflict the file with the oldest birthtime becomes the owner; each count keeps its largest value.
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
                    // A title given by hand isn't overwritten by an automatic one.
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
                case .addonLoaded(let name, let source, let tokens, let items):
                    // Compacting and restarting send the extra again; the largest stays.
                    guard !file.isSubagent else { break }
                    try db.execute(sql: """
                        INSERT INTO addonLoad VALUES (?,?,?,?,?)
                        ON CONFLICT DO UPDATE SET tokens = max(tokens, excluded.tokens), items = max(items, excluded.items)
                        """, arguments: [file.chatID, name, source, tokens, items])
                case .addonUsed(let name):
                    try db.execute(sql: "INSERT OR IGNORE INTO addonUse VALUES (?,?)", arguments: [file.chatID, name])
                case .costState(let at, let totals):
                    guard let at, !file.isSubagent else { break }
                    for (model, t) in totals {
                        try db.execute(sql: "INSERT OR REPLACE INTO costState VALUES (?,?,?,?,?,?,?,?)", arguments: [
                            file.chatID, at.timeIntervalSince1970, model, t.input, t.output, t.write5m, t.write1h, t.cacheRead])
                    }
                case .prompt(let t):
                    guard !file.isSubagent else { break }
                    try db.execute(sql: "INSERT OR IGNORE INTO prompt VALUES (?,?)", arguments: [file.chatID, t.timeIntervalSince1970])
                case .chat(let id, let sub): (file.chatID, file.isSubagent) = (id, sub)
                case .cwd: break
                }
            }
            if let machine = file.machine { try Self.label(db, chats, machine) }
            // If a message came before any cwd was seen, it is filled in later.
            if let cwd {
                try db.execute(sql: """
                    UPDATE message SET project = ? WHERE chat = ? AND project IS NULL AND ownerBirth = ?
                    """, arguments: [cwd, file.chatID, file.birth.timeIntervalSince1970])
            }
            try db.execute(sql: "INSERT OR REPLACE INTO file VALUES (?,?,?,?)",
                           arguments: [file.path, Int64(bitPattern: file.inode), Int64(offset), cwd])
            try db.execute(sql: "INSERT OR REPLACE INTO fileTime VALUES (?,?,?)", arguments: [file.path, Int64(offset), last])
            try db.execute(sql: "INSERT OR IGNORE INTO pending VALUES (?)", arguments: [file.chatID])
            return try count() - before
        }
    }

    /// Computes the unlogged share of changed chats again.
    func updateUnlogged() throws {
        guard try db.read({ try Bool.fetchOne($0, sql: "SELECT EXISTS (SELECT 1 FROM pending)")! }) else { return }
        try db.write { try Self.updateUnlogged($0) }
    }

    static func updateUnlogged(_ db: Database) throws {
        let chats = try String.fetchAll(db, sql: "SELECT chat FROM pending")
        for chat in chats {
            var states: [Double: [String: TokenCounts]] = [:]
            for r in try Row.fetchAll(db, sql: "SELECT * FROM costState WHERE chat = ?", arguments: [chat]) {
                states[r["at"], default: [:]][r["model"]] = Self.tokens(r)
            }
            if !states.isEmpty {
                let steps = try Row.fetchAll(db, sql: """
                    SELECT m.*, t.key IS NOT NULL AS ends FROM message m LEFT JOIN turnEnd t ON t.key = m.key
                    WHERE m.chat = ? OR m.key IN (SELECT key FROM copied WHERE chat = ?) ORDER BY m.time, m.key
                    """, arguments: [chat, chat]).map { r in
                    Unlogged.Step(key: r["key"], time: r["time"], model: r["model"], tokens: Self.tokens(r),
                                  isSubagent: r["subagent"], endsTurn: r["ends"], isCopy: r["chat"] as String != chat)
                }
                try db.execute(sql: "DELETE FROM extra WHERE chat = ?", arguments: [chat])
                for e in Unlogged.extras(states: states.map { .init(at: $0.key, totals: $0.value) }, steps: steps) {
                    let t = e.tokens
                    try db.execute(sql: "INSERT INTO extra VALUES (?,?,?,?,?,?,?,?)", arguments: [
                        chat, e.key, e.model, t.input, t.output, t.write5m, t.write1h, t.cacheRead])
                }
            }
            try db.execute(sql: "DELETE FROM pending WHERE chat = ?", arguments: [chat])
        }
    }

    private static func tokens(_ r: Row) -> TokenCounts {
        TokenCounts(input: r["input"], output: r["output"], write5m: r["write5m"], write1h: r["write1h"], cacheRead: r["cacheRead"])
    }

    /// A call and its result are on separate lines and can come in separate scans: the half that comes completes the other.
    /// For a copied line the oldest file is the owner, as with messages.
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

    // MARK: Reading

    /// If `only` is nil, all tools.
    private static func filter(_ only: UsageSource?) -> String {
        only.map { "AND chat \($0 == .codex ? "" : "NOT ")GLOB '\(UsageSource.codexPrefix)*'" } ?? ""
    }

    /// Tool calls whose result has arrived.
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

    /// Chat → MCP servers loaded.
    public func mcpLoads() throws -> [String: Set<String>] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT chat, server FROM mcpLoaded")
                .reduce(into: [:]) { $0[$1["chat"] as String, default: []].insert($1["server"]) }
        }
    }

    /// Add-ons of the chats with a main step since `from`, their pieces added up.
    public func addonLoads(from: Date) throws -> [AddonLoad] {
        try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT chat, name, sum(tokens) AS tokens, max(items) AS items FROM addonLoad
                WHERE chat IN (SELECT chat FROM message WHERE time >= ? AND subagent = 0)
                GROUP BY chat, name ORDER BY chat, name
                """, arguments: [from.timeIntervalSince1970]).map {
                AddonLoad(chat: $0["chat"], name: $0["name"], tokens: $0["tokens"], items: $0["items"])
            }
        }
    }

    /// Chat → skill add-ons called (`plugin:`, `skill:`). MCP calls are in the tool table.
    public func addonUses() throws -> [String: Set<String>] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT chat, name FROM addonUse")
                .reduce(into: [:]) { $0[$1["chat"] as String, default: []].insert($1["name"]) }
        }
    }

    /// Steps in [from, to), in order of time; with `extras` also the unlogged shares (`isExtra`), at the time of the step they belong to.
    public func messages(from: Date = .distantPast, to: Date = .distantFuture, extras: Bool = true, only: UsageSource? = nil) throws -> [Message] {
        try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT key, time, chat, subagent, project, model, speed, input, output, write5m, write1h, cacheRead, 0 AS extra,
                       coalesce(cm.machine, '') AS machine
                FROM message LEFT JOIN chatMachine cm USING (chat)
                WHERE time >= :from AND time < :to \(Self.filter(only))
                UNION ALL
                SELECT m.key, m.time, m.chat, m.subagent, m.project, e.model, 'standard',
                       e.input, e.output, e.write5m, e.write1h, e.cacheRead, 1, coalesce(cm.machine, '')
                FROM extra e JOIN message m ON m.key = e.key LEFT JOIN chatMachine cm ON cm.chat = m.chat
                WHERE :extras AND m.time >= :from AND m.time < :to \(Self.filter(only).replacing("chat", with: "m.chat"))
                ORDER BY time, key, extra
                """, arguments: ["from": from.timeIntervalSince1970, "to": to.timeIntervalSince1970, "extras": extras]).map {
                Message(time: Date(timeIntervalSince1970: $0["time"]), chatID: $0["chat"],
                        isSubagent: $0["subagent"], project: $0["project"], model: $0["model"], speed: $0["speed"],
                        tokens: Self.tokens($0), isExtra: $0["extra"], machine: $0["machine"])
            }
        }
    }

    /// Starts of the quarter hours with usage in [from, to]; time zones fall on quarters, so they match local quarters.
    public func usedQuarters(from: Date, to: Date, only: UsageSource? = nil) throws -> [Date] {
        try db.read {
            try Int.fetchAll($0, sql: "SELECT DISTINCT CAST(time / 900 AS INTEGER) FROM message WHERE time >= ? AND time <= ? \(Self.filter(only))",
                             arguments: [from.timeIntervalSince1970, to.timeIntervalSince1970])
        }.map { Date(timeIntervalSince1970: Double($0) * 900) }
    }

    /// Claude's turns: from a prompt to the last main-conversation step before the next prompt in the same chat. No turns without steps.
    public func turns(from: Date, to: Date) throws -> [ClosedRange<Date>] {
        try db.read {
            try Row.fetchAll($0, sql: """
                SELECT p.time AS start, (SELECT max(m.time) FROM message m WHERE m.chat = p.chat AND m.subagent = 0
                    AND m.time >= p.time AND m.time < ifnull(p.next, 1e18)) AS end
                FROM (SELECT chat, time, lead(time) OVER (PARTITION BY chat ORDER BY time) AS next FROM prompt) p
                WHERE p.time >= ? AND p.time <= ?
                """, arguments: [from.timeIntervalSince1970, to.timeIntervalSince1970])
        }.compactMap { r in
            (r["end"] as Double?).map { Date(timeIntervalSince1970: r["start"])...Date(timeIntervalSince1970: $0) }
        }
    }

    public func turnStarts(from: Date, to: Date) throws -> [TurnStart] {
        try db.read {
            try Row.fetchAll($0, sql: """
                SELECT * FROM (SELECT chat, time, lead(time) OVER (PARTITION BY chat ORDER BY time) AS next FROM prompt)
                WHERE time >= ? AND time <= ? ORDER BY time
                """, arguments: [from.timeIntervalSince1970, to.timeIntervalSince1970])
        }.map { TurnStart(chatID: $0["chat"], time: Date(timeIntervalSince1970: $0["time"]),
                          next: ($0["next"] as Double?).map { Date(timeIntervalSince1970: $0) }) }
    }

    /// Chats whose computer is known.
    func labelledChats() throws -> Set<String> {
        try db.read { try Set(String.fetchAll($0, sql: "SELECT chat FROM chatMachine")) }
    }

    /// Writes the computer of each chat; once written it doesn't change (even if the app deletes the session).
    func label(chats: [String: String]) throws {
        guard !chats.isEmpty else { return }
        try db.write { db in
            for (chat, machine) in chats {
                try db.execute(sql: "INSERT OR IGNORE INTO chatMachine VALUES (?,?)", arguments: [chat, machine])
            }
        }
    }

    /// Chats read from another computer. One this Mac has a log of as well (a copied `~/.claude`) stays this Mac's;
    /// the desktop app's `ssh-` copies don't count as such, their sessions ran on the other computer.
    private static func label(_ db: Database, _ chats: Set<String>, _ machine: String) throws {
        for chat in chats {
            let name = (chat.hasPrefix(UsageSource.codexPrefix) ? String(chat.dropFirst(UsageSource.codexPrefix.count)) : chat) + ".jsonl"
            try db.execute(sql: """
                INSERT OR IGNORE INTO chatMachine SELECT :chat, :machine WHERE NOT EXISTS (
                    SELECT 1 FROM file WHERE path GLOB '/*' AND path NOT GLOB '*/ssh-*' AND substr(path, -length(:name)) = :name)
                """, arguments: ["chat": chat, "machine": machine, "name": name])
        }
    }

    /// Time of the last message at or before `date` where the session chain is certainly broken; the very beginning if there is none.
    /// A session with a limit ends at most 10 hours after its last message, so a gap of that length resets the chain.
    /// Claude only: the five-hour window is its own, and Codex's usage must not extend the chain.
    public func sessionAnchor(before date: Date) throws -> Date {
        try db.read { db in
            let t = try Double.fetchOne(db, sql: """
                SELECT max(time) FROM (SELECT time, time - lag(time) OVER (ORDER BY time) AS gap
                                       FROM message WHERE time <= ? \(Self.filter(.claude))) WHERE gap >= ?
                """, arguments: [date.timeIntervalSince1970, 2 * UsageWindow.length])
            return t.map { Date(timeIntervalSince1970: $0) } ?? .distantPast
        }
    }

    /// Quarter hours with usage (their starts), oldest to newest. All time zones fall on quarters, so days come out right.
    public func activity(only: UsageSource? = nil) throws -> [Date] {
        try db.read { db in
            try Double.fetchAll(db, sql: "SELECT DISTINCT CAST(time / 900 AS INTEGER) * 900.0 AS t FROM message WHERE true \(Self.filter(only)) ORDER BY t")
                .map { Date(timeIntervalSince1970: $0) }
        }
    }

    /// Time of the first message.
    public func firstMessage(only: UsageSource? = nil) throws -> Date? {
        try db.read { try Double.fetchOne($0, sql: "SELECT min(time) FROM message WHERE true \(Self.filter(only))") }.map { Date(timeIntervalSince1970: $0) }
    }

    /// A digest of the messages before `date`: if it didn't change, closed weeks aren't computed again.
    public func fingerprint(before date: Date, only: UsageSource? = nil) throws -> String {
        try db.read { db in
            try Row.fetchOne(db, sql: """
                SELECT count(*) || '/' || count(project) || '/' || coalesce(sum(input), 0) || '/' || coalesce(sum(output), 0)
                    || '/' || coalesce(sum(write5m + write1h + cacheRead), 0) || '/' || coalesce(sum(ownerBirth), 0)
                    || '/' || (SELECT count(*) || '/' || coalesce(sum(input + output + write5m + write1h + cacheRead), 0) FROM extra) AS f
                FROM message WHERE time < ? \(Self.filter(only))
                """, arguments: [date.timeIntervalSince1970])!["f"]
        }
    }

    public func isEmpty() throws -> Bool {
        try db.read { try !(Bool.fetchOne($0, sql: "SELECT EXISTS (SELECT 1 FROM message)") ?? false) }
    }

    /// Time of each chat's first main (not subagent) message.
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
