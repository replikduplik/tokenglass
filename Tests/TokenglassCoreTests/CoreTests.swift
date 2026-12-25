import Foundation
import Testing
@testable import TokenglassCore

/// A temp folder path, not created here, removed with its owner.
final class TempFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "tokenglass-\(UUID())")
    deinit { try? FileManager.default.removeItem(at: url) }
}

/// Empty defaults for one test. The suite is named by a path, so its plist is written there: a plain name
/// leaves one in ~/Library/Preferences, even after its domain is removed.
func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
    let folder = TempFolder()
    try withExtendedLifetime(folder) {
        try body(#require(UserDefaults(suiteName: folder.url.appending(path: "defaults").path(percentEncoded: false))))
    }
}

/// A temporary log root. The samples are synthetic and contain no real logs.
final class Sandbox {
    private let folder = TempFolder()
    var root: URL { folder.url }
    let store = try! Store.inMemory()

    func write(_ rel: String, _ text: String, birth: Double? = nil) throws {
        let url = root.appending(path: rel)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        if let birth {
            try FileManager.default.setAttributes([.creationDate: Date(timeIntervalSince1970: birth)], ofItemAtPath: url.path)
        }
    }
    func append(_ rel: String, _ text: String) throws {
        let h = try FileHandle(forWritingTo: root.appending(path: rel))
        try h.seekToEnd()
        try h.write(contentsOf: Data(text.utf8))
        try h.close()
    }
    @discardableResult func scan(chunk: Int = 4 << 20) throws -> ScanResult {
        // The default sessions are the real desktop app's records on this Mac.
        try LogScanner(root: root, store: store, sessions: nil, chunkSize: chunk).scan()
    }
}

func msg(_ id: String, out: Int = 10, req: String? = "r", cwd: String = "/p/a", model: String = "claude-opus-5-5",
         t: String = "2026-11-10T10:00:00.123Z") -> String {
    let r = req.map { #""requestId":"\#($0)","# } ?? ""
    return #"{"type":"assistant","cwd":"\#(cwd)",\#(r)"timestamp":"\#(t)","message":{"id":"\#(id)","model":"\#(model)","usage":{"input_tokens":1,"output_tokens":\#(out),"cache_creation_input_tokens":30,"cache_creation":{"ephemeral_1h_input_tokens":20,"ephemeral_5m_input_tokens":10},"cache_read_input_tokens":100,"speed":"standard"}}}"# + "\n"
}

@Suite struct ScanTests {
    let s = Sandbox()

    @Test func repeatedLinesKeepTheLargestValue() throws {
        try s.write("p/s1.jsonl", msg("a", out: 5) + msg("a", out: 50) + msg("a", out: 7))
        try s.scan()
        #expect(try s.store.messages().map(\.tokens) == [TokenCounts(input: 1, output: 50, write5m: 10, write1h: 20, cacheRead: 100)])
    }

    @Test func aHalfLineIsReadInTheNextScan() throws {
        let l = msg("b")
        try s.write("p/s1.jsonl", msg("a") + l.prefix(60))
        #expect(try s.scan().newMessages == 1)
        try s.append("p/s1.jsonl", String(l.dropFirst(60)))
        #expect(try s.scan().newMessages == 1)
        #expect(try s.scan().changedFiles == 0)
    }

    @Test(arguments: [1, 7, 100, 333, 4096]) func chunkSizeDoesNotChangeTheResult(chunk: Int) throws {
        try s.write("p/s1.jsonl", (0..<20).map { msg("m\($0)", cwd: "/p/çğış") }.joined())
        #expect(try s.scan(chunk: chunk).newMessages == 20)
        #expect(try s.store.messages().allSatisfy { $0.project == "/p/çğış" })
    }

    @Test func aShortenedFileIsReadFromTheStart() throws {
        try s.write("p/s1.jsonl", msg("a") + msg("b"))
        try s.scan()
        try s.write("p/s1.jsonl", msg("c"))
        try s.scan()
        #expect(try s.store.messages().count == 3)
    }

    @Test func recordsStayWhenTheFileIsDeleted() throws {
        try s.write("p/s1.jsonl", msg("a"))
        try s.scan()
        try FileManager.default.removeItem(at: s.root.appending(path: "p/s1.jsonl"))
        try s.scan()
        #expect(try s.store.messages().count == 1)
    }

    @Test func aCopiedMessageBelongsToTheOldestFile() throws {
        try s.write("p/old.jsonl", msg("a"), birth: 1000)
        try s.write("p/new.jsonl", msg("a") + msg("b"), birth: 2000)
        try s.scan()
        #expect(try s.store.messages().map(\.chatID) == ["old", "new"])
    }

    @Test func ownershipIsCorrectedWhenTheOlderFileComesLater() throws {
        try s.write("p/new.jsonl", msg("a", out: 99, cwd: "/p/new"), birth: 2000)
        try s.scan()
        try s.write("p/old.jsonl", msg("a", cwd: "/p/old"), birth: 1000)
        #expect(try s.scan().newMessages == 0)
        let m = try #require(try s.store.messages().first)
        #expect(m.chatID == "old" && m.project == "/p/old" && m.tokens.output == 99)
    }

    @Test func subagentsCountTowardTheMainChat() throws {
        try s.write("p/s1/subagents/agent-x.jsonl", msg("a"))
        try s.scan()
        let m = try #require(try s.store.messages().first)
        #expect(m.chatID == "s1" && m.isSubagent)
    }

    @Test func brokenAndIncompleteLinesAreSkipped() throws {
        let bad = "{broken \"usage\"\n[1]\n\n{\"type\":\"assistant\",\"message\":{\"usage\":5}}\n{\"type\":\"assistant\",\"usage\":\"usage\"}\n"
        try s.write("p/s1.jsonl", bad + msg("a", req: nil) + msg("x", model: "<synthetic>"))
        #expect(try s.scan().newMessages == 1)
    }

    @Test func aTitleGivenByHandIsNotOverwritten() throws {
        let ai = #"{"type":"ai-title","aiTitle":"auto"}"# + "\n"
        let custom = #"{"type":"custom-title","customTitle":"manual"}"# + "\n"
        try s.write("p/s1.jsonl", ai + custom + ai)
        try s.scan()
        #expect(try s.store.titles() == ["s1": "manual"])
    }

    @Test func aMessageWithoutCwdIsFilledInLater() throws {
        try s.write("p/s1.jsonl", msg("a").replacing(#""cwd":"/p/a","#, with: ""))
        try s.scan()
        try s.append("p/s1.jsonl", #"{"type":"user","cwd":"/p/z"}"# + "\n")
        try s.scan()
        #expect(try s.store.messages().first?.project == "/p/z")
    }

    @Test func aTurnRunsFromThePromptToTheLastMainStep() throws {
        func user(_ t: String, _ content: String, _ extra: String = "") -> String {
            #"{"type":"user",\#(extra)"timestamp":"2026-11-10T10:\#(t)Z","message":{"role":"user","content":\#(content)}}"# + "\n"
        }
        func at(_ t: String) -> String { "2026-11-10T10:\(t).000Z" }
        try s.write("p/s1.jsonl", user("00:00", #""first""#) + msg("a", t: at("00:05"))
            + user("00:10", #"[{"type":"tool_result","tool_use_id":"x","content":"ok"}]"#, #""toolUseResult":{},"#)
            + msg("b", t: at("01:00"))
            + user("01:30", #""[Request interrupted by user]""#) + user("02:00", #""meta""#, #""isMeta":true,"#)
            + user("05:00", #"[{"type":"text","text":"second"}]"#) + msg("c", t: at("05:30"))
            + user("09:00", #""<local-command-stdout>x</local-command-stdout>""#))
        // A subagent's prompt and step don't extend the turn.
        try s.write("p/s1/subagents/agent-x.jsonl", user("06:00", #""sub""#) + msg("d", t: at("07:00")))
        try s.scan()
        let t = { Date(timeIntervalSince1970: 1_794_304_800 + $0) } // 2026-11-10 10:00:00Z
        #expect(try s.store.turns(from: t(0), to: t(3600)) == [t(0)...t(60), t(300)...t(330)])
        #expect(try s.store.turns(from: t(1), to: t(3600)) == [t(300)...t(330)])
        #expect(try s.store.turnStarts(from: t(0), to: t(3600)) == [TurnStart(chatID: "s1", time: t(0), next: t(300)),
                                                                    TurnStart(chatID: "s1", time: t(300), next: nil)])
    }

    @Test func limitEventsAreRead() throws {
        try s.write("p/s1.jsonl", #"{"type":"assistant","error":"rate_limit","quotaLimits":{"rateLimitType":"five_hour","resetsAt":1794395400},"timestamp":"2026-11-11T06:43:51.975Z"}"# + "\n")
        try s.scan()
        #expect(try s.store.limitEvents().map(\.resetsAt.timeIntervalSince1970) == [1794395400])
    }
}

func message(_ t: Double, _ model: String = "claude-opus-5-5", speed: String = "standard",
             tokens: TokenCounts = TokenCounts(input: 1_000_000)) -> Message {
    Message(time: Date(timeIntervalSince1970: t), chatID: "s", isSubagent: false, project: "/p", model: model, speed: speed, tokens: tokens)
}

@Suite struct SummaryTests {
    /// Exactly the amounts in Claude Code's cost-state record.
    @Test func pricesMatchClaudeCode() {
        let opus = message(0, tokens: TokenCounts(input: 9272, output: 92587, write1h: 166397, cacheRead: 13202156))
        let sonnet = message(0, "claude-sonnet-5-5", tokens: TokenCounts(input: 6, output: 3682, write5m: 21597, cacheRead: 16775))
        let haiku = message(0, "claude-haiku-5-5", tokens: TokenCounts(input: 1207, output: 214))
        #expect(abs(PriceTable.builtin.cost(of: opus)! - 5.8604352) < 1e-9)
        #expect(abs(PriceTable.builtin.cost(of: sonnet)! - 0.092502) < 1e-9)
        #expect(abs(PriceTable.builtin.cost(of: haiku)! - 0.0002277) < 1e-9)
    }

    @Test(arguments: [("claude-opus-5-6", 37.2), ("claude-sonnet-5-6", 18.6)])
    func version56Prices(model: String, cost: Double) {
        let m = 1_000_000
        let t = TokenCounts(input: m, output: m, write5m: m, write1h: m, cacheRead: m)
        #expect(abs(PriceTable.builtin.cost(of: message(0, model, tokens: t))! - cost) < 1e-9)
    }

    @Test func longPromptRate() {
        let m = message(0, "claude-haiku-5-5-20261001", tokens: TokenCounts(input: 1, cacheRead: 100_000))
        #expect(abs(PriceTable.builtin.cost(of: m)! - (0.5 + 100_000 * 0.05) / 1e6) < 1e-12)
    }

    @Test func unknownPricesAreCountedSeparately() {
        let s = [message(0), message(1, "claude-new-9"), message(2, speed: "fast")].summary()
        #expect(s.cost == 4 && s.unpricedMessages == 2 && s.tokens.input == 3_000_000)
    }

    @Test func dayBoundsAreLocal() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        // 20:59 and 21:00 UTC = 23:59 and 00:00 local
        let t = LogParser.date("2026-11-10T21:00:00Z")!.timeIntervalSince1970
        let days = [message(t - 60), message(t)].byDay(calendar: c)
        #expect(days.count == 2)
    }

    @Test func aWindowRenewsAfterFiveHours() {
        let w = UsageWindow.build([message(0), message(17_999), message(18_000)])
        #expect(w.map(\.messages.count) == [2, 1])
    }

    @Test func aLimitEventCorrectsTheEnd() {
        let l = LimitEvent(at: Date(timeIntervalSince1970: 10_000), resetsAt: Date(timeIntervalSince1970: 17_000))
        let w = UsageWindow.build([message(0), message(17_500)], limits: [l])
        #expect(w.count == 2 && w[0].confirmed && w[0].end == l.resetsAt && !w[1].confirmed)
    }
}

@Suite struct ModelNameTests {
    @Test(arguments: [("claude-x", "claude-x"), ("claude-x-20260101", "claude-x"), ("claude-x[1m]", "claude-x"),
                      ("claude-x-20260101[1m]", "claude-x"), ("claude-x-2026010", "claude-x-2026010"), ("", ""), ("[1m]", ""),
                      ("claude-x-2026010a", "claude-x-2026010a")])
    func modelNamesAreSimplified(model: String, name: String) { #expect(PriceTable.normalize(model) == name) }
}
