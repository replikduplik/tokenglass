import Foundation
import GRDB
import Testing
@testable import TokenglassCore

private let t1 = "2026-11-10T10:00:00.000Z", t2 = "2026-11-11T10:00:00.000Z", t3 = "2026-11-12T10:00:00.000Z"

private func step(_ id: String, _ t: String, read: Int = 100) -> String {
    #"{"type":"assistant","cwd":"/p/a","requestId":"r","timestamp":"\#(t)","message":{"id":"\#(id)","model":"claude-opus-5-5","stop_reason":"end_turn","usage":{"cache_read_input_tokens":\#(read)}}}"# + "\n"
}
private func total(_ read: Int) -> String {
    #"{"type":"cost-state","totalCostUSD":1,"modelUsage":{"claude-opus-5-5":{"inputTokens":0,"outputTokens":0,"cacheReadInputTokens":\#(read),"cacheCreationInputTokens":0}}}"# + "\n"
}

@Suite struct HistoryFileTests {
    let a = Sandbox(), b = Sandbox()
    private let folder = TempFolder()
    var dir: URL { folder.url }
    var file: URL { dir.appending(path: "backup.tokenglass") }
    let calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }()

    init() throws { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }

    private func load(_ s: Store) throws -> HistoryImport { try s.importHistory(from: file, calendar: calendar) }
    private func edit(_ sql: String) throws {
        let q = try DatabaseQueue(path: file.path(percentEncoded: false))
        try q.writeWithoutTransaction { try $0.execute(sql: sql) }
        try q.close()
    }
    private func tables(_ url: URL) throws -> [String: Int] {
        let q = try DatabaseQueue(path: url.path(percentEncoded: false))
        return try q.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
                .reduce(into: [:]) { $0[$1] = try Int.fetchOne(db, sql: "SELECT count(*) FROM \($1)") }
        }
    }

    @Test func anEmptyStoreGetsAnExactCopy() throws {
        try a.write("p/s1.jsonl", step("a", t1) + step("b", t2) + total(500))
        try a.scan()
        try a.store.label(chats: ["s1": "PC"])
        try a.store.exportHistory(to: file)
        #expect(try load(b.store) == HistoryImport(changed: true, daysAdded: 2, start: LogParser.date(t1)))
        #expect(try b.store.messages() == a.store.messages())
        #expect(try b.store.messages().contains(where: \.isExtra))
        #expect(try b.store.titles() == a.store.titles())
        #expect(try b.store.messages().allSatisfy { $0.machine == "PC" })
    }

    /// Turns (Claude at work) and add-ons are carried over too; even if only they were missing, the result says something was added.
    @Test func turnsAndAddonsAreCarriedOver() throws {
        let log = step("a", t1)
            + #"{"type":"user","timestamp":"\#(t1)","message":{"content":"x"}}"# + "\n"
            + attach(#"{"type":"deferred_tools_delta","addedNames":["mcp__b__y"]}"#)
            + use("u1", "Skill").replacing(#""input":{}"#, with: #""input":{"skill":"d:r"}"#)
        try a.write("p/s1.jsonl", log)
        try a.scan()
        try a.store.exportHistory(to: file)
        _ = try load(b.store)
        func turns(_ s: Store) throws -> [TurnStart] { try s.turnStarts(from: .distantPast, to: .distantFuture) }
        #expect(try turns(a.store).count == 1)
        #expect(try turns(b.store) == turns(a.store))
        #expect(try a.store.addonLoads(from: .distantPast).count == 1)
        #expect(try b.store.addonLoads(from: .distantPast) == a.store.addonLoads(from: .distantPast))
        #expect(try b.store.addonUses() == ["s1": ["plugin:d"]])

        // A store that 1.1.1 imported incompletely is completed by the same file.
        try b.store.db.write { try $0.execute(sql: "DELETE FROM prompt; UPDATE addonLoad SET tokens = 1") }
        #expect(try load(b.store).changed)
        #expect(try turns(b.store) == turns(a.store))
        #expect(try b.store.addonLoads(from: .distantPast) == a.store.addonLoads(from: .distantPast))
        #expect(try load(b.store).changed == false)
    }

    /// A backup exported before the schema changed opens too.
    @Test func aFileFromAnOlderVersionOpens() throws {
        try a.write("p/s1.jsonl", step("a", t1) + total(300))
        try a.scan()
        try a.store.exportHistory(to: file)
        try edit("DROP TABLE prompt; DELETE FROM grdb_migrations WHERE identifier = 'prompt'")
        #expect(try load(b.store).daysAdded == 1)
        #expect(try b.store.messages() == a.store.messages())
        try edit("DROP TABLE addonLoad; DROP TABLE addonUse; DELETE FROM grdb_migrations WHERE identifier = 'addons'")
        #expect(try load(b.store).changed == false)
        // No version ever wrote a file with a migration missing in the middle.
        try edit("DELETE FROM grdb_migrations WHERE identifier = 'v2'")
        #expect(throws: HistoryFile.Failure.notHistory) { try load(b.store) }
    }

    @Test func aSecondImportChangesNothing() throws {
        try a.write("p/s1.jsonl", step("a", t1) + total(300))
        try a.scan()
        try a.store.exportHistory(to: file)
        _ = try load(b.store)
        let before = try b.store.messages()
        #expect(try load(b.store) == HistoryImport(changed: false, daysAdded: 0, start: LogParser.date(t1)))
        #expect(try b.store.messages() == before)
        #expect(try load(a.store).changed == false)
    }

    /// Old backup + a log that went on: shared steps count once, the unlogged share is computed again.
    @Test func aHalfChatIsCompleted() throws {
        let first = step("a", t1) + total(300), rest = step("b", t2) + total(900)
        try a.write("p/s1.jsonl", first)
        try a.scan()
        try a.store.exportHistory(to: file)
        try b.write("p/s1.jsonl", first + rest)
        try b.scan()
        let whole = try b.store.messages()
        #expect(try load(b.store).changed == false)
        #expect(try b.store.messages() == whole)
        #expect(whole.summary().tokens.total == 900)
    }

    /// The step was written to different chats in the two stores (a copied chat): the result is as if both had been read together.
    @Test(arguments: [true, false]) func aStepWithDifferentOwners(_ olderImported: Bool) throws {
        let one = step("a", t1) + total(300), two = step("a", t1) + step("b", t2) + total(700)
        let both = Sandbox()
        for s in [a, both] { try s.write("p/s1.jsonl", one, birth: 1_000_000) }
        for s in [b, both] { try s.write("p/s2.jsonl", two, birth: 2_000_000) }
        for s in [a, b, both] { try s.scan() }
        let (from, into) = olderImported ? (a, b) : (b, a)
        try from.store.exportHistory(to: file)
        #expect(try load(into.store).changed)
        #expect(try into.store.messages() == both.store.messages())
    }

    @Test func logPositionsAreNotCarriedOver() throws {
        try a.write("p/s1.jsonl", step("a", t1))
        try a.scan()
        try a.store.exportHistory(to: file)
        let rows = try tables(file)
        #expect(rows["file"] == 0 && rows["fileTime"] == 0)
        // Deleted rows don't stay in the file's free pages either.
        #expect(try Data(contentsOf: file).range(of: Data("s1.jsonl".utf8)) == nil)
        _ = try load(b.store)
        try b.write("p/s1.jsonl", step("a", t1) + step("b", t2))
        try b.scan()
        #expect(try b.store.messages().count == 2)
    }

    @Test func addingToARecordedDayIsNotANewDay() throws {
        try a.write("p/s1.jsonl", step("a", t1))
        try b.write("p/s2.jsonl", step("b", t1))
        try a.scan(); try b.scan()
        try a.store.exportHistory(to: file)
        #expect(try load(b.store) == HistoryImport(changed: true, daysAdded: 0, start: LogParser.date(t1)))
    }

    @Test func aTitleGivenByHandStays() throws {
        try a.write("p/s1.jsonl", step("a", t1) + #"{"type":"ai-title","aiTitle":"auto","sessionId":"s1"}"# + "\n")
        try b.write("p/s1.jsonl", step("a", t1) + #"{"type":"custom-title","customTitle":"manual","sessionId":"s1"}"# + "\n")
        try a.scan(); try b.scan()
        let before = try b.store.titles()
        try a.store.exportHistory(to: file)
        _ = try load(b.store)
        #expect(before == ["s1": "manual"])
        #expect(try b.store.titles() == before)
    }

    @Test func aLabelAlreadyGivenStays() throws {
        for s in [a, b] { try s.write("ssh-x/s1.jsonl", step("a", t1)); try s.scan() }
        try a.store.label(chats: ["s1": "Old"])
        try b.store.label(chats: ["s1": "New"])
        try a.store.exportHistory(to: file)
        _ = try load(b.store)
        #expect(try b.store.messages().map(\.machine) == ["New"])
    }

    @Test func theRangeIsThatOfTheFile() throws {
        try a.write("p/s1.jsonl", step("a", t1) + step("b", t3))
        try a.scan()
        try a.store.exportHistory(to: file)
        #expect(try HistoryFile.range(of: file) == LogParser.date(t1)!...LogParser.date(t3)!)
    }

    @Test func anEmptyHistoryHasNoRange() throws {
        try a.store.exportHistory(to: file)
        #expect(try HistoryFile.range(of: file) == nil)
        #expect(try load(b.store).changed == false)
    }

    /// An existing file is overwritten; no half-written file is left.
    @Test func exportOverwritesAndLeavesNothingBehind() throws {
        try a.write("p/s1.jsonl", step("a", t1))
        try a.scan()
        try Data("old".utf8).write(to: file)
        try a.store.exportHistory(to: file)
        #expect(try HistoryFile.range(of: file) != nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path(percentEncoded: false)) == ["backup.tokenglass"])
    }

    @Test func importLeavesTheFileAlone() throws {
        try a.write("p/s1.jsonl", step("a", t1))
        try a.scan()
        try a.store.exportHistory(to: file)
        let before = try Data(contentsOf: file)
        _ = try load(b.store)
        #expect(try Data(contentsOf: file) == before)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path(percentEncoded: false)) == ["backup.tokenglass"])
    }

    @Test(arguments: ["", "this is not a backup", "SQLite format 3\u{0}broken"])
    func otherFilesAreRejected(_ text: String) throws {
        try Data(text.utf8).write(to: file)
        #expect(throws: HistoryFile.Failure.notHistory) { try load(b.store) }
        #expect(throws: HistoryFile.Failure.notHistory) { try HistoryFile.range(of: file) }
    }

    @Test func aPartlyDownloadedFileIsRejected() throws {
        try a.write("p/s1.jsonl", (0..<400).map { step("m\($0)", t1) }.joined())
        try a.scan()
        try a.store.exportHistory(to: file)
        let d = try Data(contentsOf: file)
        try d.prefix(d.count / 2).write(to: file)
        #expect(throws: HistoryFile.Failure.notHistory) { try load(b.store) }
        #expect(try b.store.isEmpty())
    }

    @Test func aFileFromANewerVersionIsRejected() throws {
        try a.store.exportHistory(to: file)
        try edit("INSERT INTO grdb_migrations VALUES ('v9'); ALTER TABLE message ADD COLUMN added TEXT")
        #expect(throws: HistoryFile.Failure.newer) { try load(b.store) }
    }

    /// A file edited by hand neither crashes the app nor corrupts the numbers.
    @Test(arguments: [
        "UPDATE message SET input = 'many'", "UPDATE message SET input = -5", "UPDATE message SET output = 9000000000000000000",
        "UPDATE message SET time = 'yesterday'", "UPDATE message SET time = 9e99", "UPDATE message SET model = x'00'",
        "UPDATE message SET subagent = 7", "INSERT INTO chat VALUES ('x', x'00', 0)",
        "INSERT INTO tool VALUES ('t', 1, 's1', 0, 1, 'Read', 'long', 0, 0)",
        "PRAGMA application_id = 0", "DROP TABLE tool", "ALTER TABLE chat ADD COLUMN extra TEXT",
        "ALTER TABLE chat RENAME TO actual; CREATE VIEW chat AS SELECT * FROM actual",
        "CREATE TRIGGER wipe AFTER INSERT ON chat BEGIN DELETE FROM message; END",
        "DELETE FROM grdb_migrations",
    ])
    func aTamperedFileIsRejected(_ sql: String) throws {
        try a.write("p/s1.jsonl", step("a", t1))
        try b.write("p/s2.jsonl", step("b", t2))
        try a.scan(); try b.scan()
        let before = try b.store.messages()
        try a.store.exportHistory(to: file)
        try edit(sql)
        #expect(throws: HistoryFile.Failure.notHistory) { try load(b.store) }
        #expect(try b.store.messages() == before)
    }

    @Test func worksOnAStoreOnDiskToo() throws {
        try a.write("p/s1.jsonl", step("a", t1) + total(300))
        try a.scan()
        try a.store.exportHistory(to: file)
        let disk = try Store(path: dir.appending(path: "store.sqlite").path(percentEncoded: false))
        #expect(try load(disk).daysAdded == 1)
        #expect(try disk.messages() == a.store.messages())
        // The connection was given back: it opens and exports a second time too.
        #expect(try load(disk).changed == false)
        try disk.exportHistory(to: file)
        #expect(try load(a.store).changed == false)
    }

    @Test func theFileNameHasTheDay() {
        #expect(HistoryFile.name(for: LogParser.date(t1)!, timeZone: .gmt) == "Tokenglass 2026-11-10.tokenglass")
    }

    @Test func resultTexts() {
        let d = LogParser.date(t1)!
        func text(_ i: HistoryImport) -> String { i.detail(timeZone: .gmt) }
        #expect(text(.init(changed: true, daysAdded: 27, start: d)) == "27 days were added. Your history now starts on Nov 10, 2026.")
        #expect(text(.init(changed: true, daysAdded: 1, start: d)) == "1 day was added. Your history now starts on Nov 10, 2026.")
        #expect(text(.init(changed: true, daysAdded: 0, start: d)) == "Some usage was added to days you already had.")
        #expect(text(.init(changed: false, daysAdded: 0, start: d)) == "This history is already on this Mac.")
        #expect(HistoryFile.question(for: d...LogParser.date(t3)!, timeZone: .gmt) ==
            "It has usage from Nov 10 to Nov 12, 2026. It is added to the history on this Mac, and nothing is counted twice. This can't be undone.")
        #expect(HistoryFile.question(for: d...d, timeZone: .gmt).hasPrefix("It has usage from Nov 10, 2026. "))
        #expect(HistoryFile.question(for: d...d.addingTimeInterval(86400 * 365), timeZone: .gmt).hasPrefix("It has usage from Nov 10, 2026 to Nov 10, 2027. "))
    }
}
