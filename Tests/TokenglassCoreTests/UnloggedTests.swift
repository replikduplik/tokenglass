import Foundation
import GRDB
import Testing
@testable import TokenglassCore

/// A step that ends a turn; its prompt is `read` tokens.
private func turn(_ id: String, read: Int = 100, t: String, model: String = "claude-opus-5-5", end: Bool = true) -> String {
    #"{"type":"assistant","cwd":"/p/a","requestId":"r","timestamp":"\#(t)","message":{"id":"\#(id)","model":"\#(model)","stop_reason":"\#(end ? "end_turn" : "tool_use")","usage":{"cache_read_input_tokens":\#(read)}}}"# + "\n"
}
private func state(_ read: Int, model: String = "claude-opus-5-5", input: Int = 0) -> String {
    #"{"type":"cost-state","totalCostUSD":1,"modelUsage":{"\#(model)":{"inputTokens":\#(input),"outputTokens":0,"cacheReadInputTokens":\#(read),"cacheCreationInputTokens":0}}}"# + "\n"
}
private let t1 = "2026-11-10T10:00:00.000Z", t2 = "2026-11-11T10:00:00.000Z", t3 = "2026-11-12T10:00:00.000Z"

@Suite struct UnloggedTests {
    let s = Sandbox()
    func extras(_ store: Store? = nil) throws -> [String] {
        try (store ?? s.store).messages().filter(\.isExtra).map {
            "\($0.chatID) \(Int(($0.time.timeIntervalSince1970 - LogParser.date(t1)!.timeIntervalSince1970) / 86400) + 10) \($0.tokens.total)" }
    }

    @Test func theDifferenceIsSpreadOverTurnEndsByContext() throws {
        try s.write("p/s1.jsonl", turn("a", read: 100, t: t1) + turn("x", read: 500, t: t1, end: false) + turn("b", read: 300, t: t2) + state(1300))
        try s.scan()
        #expect(try extras() == ["s1 10 100", "s1 11 300"])
        #expect(try s.store.messages().summary().tokens.total == 1300)
        #expect(try s.store.messages(extras: false).count == 3)
    }

    @Test func nothingIsAddedWithoutADifference() throws {
        try s.write("p/s1.jsonl", turn("a", t: t1) + state(100))
        try s.write("p/s2.jsonl", turn("b", t: t1) + state(60))
        try s.write("p/s3.jsonl", turn("c", t: t1))
        try s.scan()
        #expect(try extras().isEmpty)
    }

    @Test func theTotalIsNeverLost() throws {
        try s.write("p/s1.jsonl", (0..<7).map { turn("m\($0)", read: 10 + $0, t: t1) }.joined() + state(1091))
        try s.scan()
        #expect(try s.store.messages().summary().tokens.total == 1091)
    }

    /// A subtotal pins the difference to its own day.
    @Test func subtotalsAreSpreadOverTheirOwnSpan() throws {
        try s.write("p/s1.jsonl", turn("a", t: t1) + state(105) + turn("b", t: t2) + state(290))
        try s.scan()
        #expect(try extras() == ["s1 10 5", "s1 11 85"])
    }

    /// Steps after a total don't affect the difference until a new total is written.
    @Test func anOngoingChat() throws {
        try s.write("p/s1.jsonl", turn("a", t: t1) + state(150))
        try s.scan()
        try s.append("p/s1.jsonl", turn("b", t: t2))
        try s.scan()
        #expect(try extras() == ["s1 10 50"])
        try s.append("p/s1.jsonl", state(350))
        try s.scan()
        #expect(try extras() == ["s1 10 50", "s1 11 100"])
    }

    @Test func subagentStepsDoNotCountAsMissing() throws {
        // The subagent's file is read after the main one.
        try s.write("p/s1.jsonl", turn("a", t: t1) + turn("b", t: t2) + state(400), birth: 1000)
        try s.write("p/s1/subagents/agent-x.jsonl", turn("k", read: 150, t: t1), birth: 2000)
        try s.scan()
        #expect(try extras() == ["s1 10 25", "s1 11 25"])
    }

    /// The copy's total includes its beginning; that beginning's share counts only in the original chat.
    @Test(arguments: [false, true]) func aCopyIsNotCountedTwice(reversed: Bool) throws {
        let files = [("p/old.jsonl", turn("a", t: t1) + state(150), 1000.0),
                     ("p/new.jsonl", turn("a", t: t1) + turn("b", t: t2) + state(300), 2000.0)]
        for f in reversed ? files.reversed() : files {
            try s.write(f.0, f.1, birth: f.2)
            try s.scan()
        }
        #expect(try extras() == ["old 10 50", "new 11 50"])
    }

    @Test func aModelWithoutTurnsUsesTheTurnsOfTheChat() throws {
        try s.write("p/s1.jsonl", turn("a", t: t1) + state(0, model: "claude-haiku-5-5-20261001", input: 200_000))
        try s.scan()
        let m = try #require(try s.store.messages().last)
        #expect(m.isExtra && m.model == "claude-haiku-5-5" && m.tokens.input == 200_000)
        #expect(abs(PriceTable.builtin.cost(of: m)! - 0.02) < 1e-12)
    }

    @Test func notPartOfTheStepCount() throws {
        let m = Message(time: .now, chatID: "s", isSubagent: false, project: nil, model: "unknown", speed: "standard",
                        tokens: TokenCounts(input: 5), isExtra: true)
        let sum = [m].summary()
        #expect(sum.messages == 0 && sum.unpricedMessages == 0 && sum.tokens.total == 5)
    }

    @Test(arguments: [1, 7, 64, 4096]) func chunkSizeDoesNotMatter(chunk: Int) throws {
        try s.write("p/s1.jsonl", turn("a", t: t1) + state(105) + turn("b", t: t2) + state(290))
        try s.scan(chunk: chunk)
        #expect(try extras() == ["s1 10 5", "s1 11 85"])
        #expect(try s.scan().changedFiles == 0)
        #expect(try extras().count == 2)
    }

    /// The added share stays even if the log is deleted; when a v2 store migrates, its history is corrected.
    @Test func migrationFromV2() throws {
        let path = FileManager.default.temporaryDirectory.appending(path: "tg-\(UUID()).sqlite").path
        defer { for x in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + x) } }
        try s.write("p/s1.jsonl", turn("a", t: t1) + turn("b", t: t2) + state(300))
        do {
            let store = try Store(path: path)
            try LogScanner(root: s.root, store: store, sessions: nil).scan()
        }
        do {
            let q = try DatabaseQueue(path: path)
            try q.write { try $0.execute(sql: """
                DROP TABLE fileTime; DROP TABLE turnEnd; DROP TABLE copied; DROP TABLE costState; DROP TABLE extra; DROP TABLE pending;
                DELETE FROM grdb_migrations WHERE identifier = 'v3'
                """) }
        }
        let store = try Store(path: path)
        let r = try LogScanner(root: s.root, store: store, sessions: nil).scan()
        #expect(r.newMessages == 0)
        #expect(try extras(store) == ["s1 10 50", "s1 11 50"])
        try FileManager.default.removeItem(at: s.root.appending(path: "p/s1.jsonl"))
        try LogScanner(root: s.root, store: store, sessions: nil).scan()
        #expect(try extras(store).count == 2)
    }

    /// If 0.2 runs in between, it moves the position on but doesn't write the total: the file is read from the start.
    @Test func whenAnEarlierVersionRunsInBetween() throws {
        let path = FileManager.default.temporaryDirectory.appending(path: "tg-\(UUID()).sqlite").path
        defer { for x in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + x) } }
        let store = try Store(path: path)
        func scan() throws -> ScanResult { try LogScanner(root: s.root, store: store, sessions: nil).scan() }
        try s.write("p/s1.jsonl", turn("a", t: t1))
        _ = try scan()
        let more = turn("b", t: t2) + state(300)
        try s.append("p/s1.jsonl", more)
        let q = try DatabaseQueue(path: path)
        try q.write { try $0.execute(sql: "UPDATE file SET offset = offset + ?", arguments: [more.utf8.count]) }
        #expect(try scan().changedFiles == 1)
        #expect(try extras(store) == ["s1 10 50", "s1 11 50"])
        #expect(try scan().changedFiles == 0)
    }
}
