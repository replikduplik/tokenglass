import Foundation
import GRDB
import Testing
@testable import TokenglassCore

func use(_ id: String, _ name: String, t: String = "2026-11-10T10:00:00Z") -> String {
    #"{"type":"assistant","timestamp":"\#(t)","message":{"id":"m\#(id)","model":"claude-opus-5-5","content":[{"type":"tool_use","id":"\#(id)","name":"\#(name)","input":{}}],"usage":{"input_tokens":1}}}"# + "\n"
}
func result(_ id: String, _ content: String, error: Bool = false) -> String {
    #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"\#(id)","content":\#(content),"is_error":\#(error)}]}}"# + "\n"
}

@Suite struct ToolScanTests {
    let s = Sandbox()
    func calls() throws -> [ToolCall] { try s.store.toolCalls(from: .distantPast, to: .distantFuture) }

    @Test func textAndImagesAreCountedSeparately() throws {
        try s.write("p/s1.jsonl", use("a", "Bash") + result("a", #""çğ👍🏽x""#) + use("b", "Read")
            + result("b", #"[{"type":"text","text":"abc"},{"type":"image","source":{}},{"type":"text","text":"de"}]"#))
        try s.scan()
        #expect(try calls().map(\.chars) == [5, 5] && calls().map(\.images) == [0, 1])
    }

    /// A call and its result in separate scans; a call without a result isn't listed.
    @Test func theResultComesLater() throws {
        try s.write("p/s1.jsonl", use("a", "Bash"))
        try s.scan()
        #expect(try calls().isEmpty)
        try s.append("p/s1.jsonl", result("a", #""abcd""#))
        try s.scan()
        #expect(try calls().map(\.name) == ["Bash"])
    }

    @Test func aCopyCountsOnceForTheOlderChat() throws {
        try s.write("p/new.jsonl", use("a", "Bash") + result("a", #""abcd""#), birth: 2000)
        try s.scan()
        try s.write("p/old.jsonl", use("a", "Bash") + result("a", #""abcd""#), birth: 1000)
        try s.scan()
        #expect(try calls().map(\.chatID) == ["old"] && calls()[0].chars == 4)
    }

    @Test func mcpLoadsComeFromTheMainChat() throws {
        let d = #"{"type":"attachment","attachment":{"type":"deferred_tools_delta","addedNames":["mcp__x__a","mcp__x__b","mcp__y_z__c","Cron"]}}"# + "\n"
        try s.write("p/s1.jsonl", d)
        try s.write("p/s1/subagents/agent.jsonl", d.replacing("mcp__x", with: "mcp__alt"))
        try s.scan()
        #expect(try s.store.mcpLoads() == ["s1": ["x", "y_z"]])
    }

    @Test func brokenToolLinesAreSkipped() throws {
        try s.write("p/s1.jsonl", #"{"type":"user","message":{"content":"tool_result"}}"# + "\n"
            + #"{"type":"user","message":{"content":[{"type":"tool_result"}]}}"# + "\n" + use("a", "Bash") + result("a", "null"))
        try s.scan()
        #expect(try calls().map(\.chars) == [0])
    }

    @Test(arguments: [("mcp__a__b", "a"), ("mcp__a_b__c__d", "a_b"), ("Bash", nil), ("mcp____x", nil), ("mcp__a", nil)] as [(String, String?)])
    func serverName(name: String, server: String?) { #expect(ToolName.server(name) == server) }

    /// A v1 store: a message whose log was deleted stays, an existing file is read from the start, and no number changes.
    @Test func migrationFromV1() throws {
        let path = FileManager.default.temporaryDirectory.appending(path: "tg-\(UUID()).sqlite").path
        defer { for x in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + x) } }
        try s.write("p/deleted.jsonl", msg("old"))
        try s.write("p/s1.jsonl", msg("a", out: 5) + use("t", "Bash") + result("t", #""abcd""#))
        let before: [Message]
        do {
            let store = try Store(path: path)
            try LogScanner(root: s.root, store: store, sessions: nil).scan()
            before = try store.messages()
        }
        do { // back to the v1 state
            let q = try DatabaseQueue(path: path)
            try q.write { try $0.execute(sql: "DROP TABLE tool; DROP TABLE mcpLoaded; DELETE FROM grdb_migrations WHERE identifier = 'v2'") }
        }
        try FileManager.default.removeItem(at: s.root.appending(path: "p/deleted.jsonl"))
        let store = try Store(path: path)
        let r = try LogScanner(root: s.root, store: store, sessions: nil).scan()
        #expect(r.newMessages == 0 && r.changedFiles == 1)
        #expect(try store.messages() == before && before.count == 3)
        #expect(try store.toolCalls(from: .distantPast, to: .distantFuture).map(\.chars) == [4])
        #expect(try LogScanner(root: s.root, store: store, sessions: nil).scan().changedFiles == 0)
    }
}

@Suite struct WhyPageTests {
    var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return c
    }
    let now = LogParser.date("2026-11-25T12:00:00Z")!
    let t = LogParser.date("2026-11-24T10:00:00Z")!
    func m(_ chat: String, _ tokens: TokenCounts, sub: Bool = false, model: String = "claude-opus-5-5", plus: Double = 0) -> Message {
        Message(time: t + plus, chatID: chat, isSubagent: sub, project: "/Users/x/Projects/p", model: model, speed: "standard", tokens: tokens)
    }
    func call(_ name: String, _ chars: Int, chat: String = "a", sub: Bool = false, images: Int = 0, days: Double = 0) -> ToolCall {
        ToolCall(time: t + days * 86400, chatID: chat, isSubagent: sub, name: name, chars: chars, images: images)
    }
    func report(_ m: [Message], _ tools: [ToolCall] = [], prompts: [TurnStart] = []) -> WhyPageReport {
        WhyPageReport(messages: m, titles: [:], tools: tools, prompts: prompts, now: now, calendar: cal)
    }

    @Test func theFiveMostExpensive() {
        let r = report((1...7).map { m("c\($0)", TokenCounts(output: $0 * 1000)) } + [m("x", TokenCounts(output: 9_000_000), model: "claude-new-9")])
        #expect(r.sessions.map(\.id) == ["c7", "c6", "c5", "c4", "c3"] && r.sessionCount == 7 && r.unpricedMessages == 1)
        #expect(r.headline == "89% of this week went to 5 sessions")
        #expect(report([m("a", TokenCounts(output: 1))]).headline == "All of this week, session by session")
        #expect(report([]).headline == "No priced usage yet this week")
    }

    /// Subagents count toward cost and steps, not toward context and tool sizes.
    @Test func subagent() {
        let s = report([m("a", TokenCounts(input: 100)), m("a", TokenCounts(input: 900), sub: true, plus: 1)],
                       [call("Bash", 400), call("WebFetch", 99_999, sub: true, images: 3)]).sessions[0]
        #expect(s.steps == 2 && s.context == [100] && abs(s.costs.total - 0.004) < 1e-12)
        #expect(s.tools == [.init(name: "Bash", tokens: 181)] && s.images == 0)
    }

    /// All steps on the card, only main steps in the growth sentence.
    @Test func growthSentenceWithSubagents() {
        let s = report([m("a", TokenCounts(cacheRead: 60_000)), m("a", TokenCounts(cacheRead: 240_000), plus: 1),
                        m("a", TokenCounts(cacheRead: 10_000), sub: true, plus: 2)]).sessions[0]
        #expect(s.steps == 3 && s.why == "Context grew from 60k to 240k over 2 main steps. 100% of the cost was cache reads.")
    }

    @Test func threeToolsAndOther() {
        let s = report([m("a", TokenCounts(input: 1))], [
            call("Bash", 400), call("mcp__x__b", 200), call("mcp__x__c", 600, images: 2), call("Read", 300), call("Edit", 80),
            call("Write", 40), call("Skill", 2), call("Bash", 9999, days: -3), call("Bash", 9999, chat: "b")]).sessions[0]
        #expect(s.tools == [.init(name: "x (MCP)", tokens: 363), .init(name: "Bash", tokens: 181),
                            .init(name: "Read", tokens: 136), .init(name: "Other", tokens: 54)] && s.images == 2)
    }

    @Test func theMostExpensiveTurn() {
        let msgs = [m("a", TokenCounts(input: 400_000)), m("a", TokenCounts(input: 1_000_000), sub: true, plus: 60), // $5.60
                    m("a", TokenCounts(input: 1_000_000), plus: 400), m("b", TokenCounts(input: 1_200_000))]
        let r = report(msgs, prompts: [TurnStart(chatID: "a", time: t, next: t + 300), TurnStart(chatID: "a", time: t + 300, next: nil),
                                       TurnStart(chatID: "b", time: t, next: nil)])
        let turn = try! #require(r.topTurn)
        #expect(turn.chatID == "a" && abs(turn.cost - 5.6) < 1e-9)
        #expect(turn.detail == "Tue 13:00 · 2 steps in 1 min at 400k context")
        #expect(turn.tip.text.hasSuffix("This one was in p, Tue 24 Nov, 13:00–13:01."))
        #expect(report(msgs).topTurn == nil)
    }

    @Test func whySentences() {
        func why(_ x: [TokenCounts]) -> String { report(x.enumerated().map { m("a", $1, plus: Double($0)) }).sessions[0].why }
        #expect(why([TokenCounts(cacheRead: 60_000), TokenCounts(cacheRead: 240_000)])
            == "Context grew from 60k to 240k over 2 steps. 100% of the cost was cache reads.")
        #expect(why([TokenCounts(cacheRead: 60_000)]) == "100% of the cost was cache reads over 1 step.")
        #expect(why([TokenCounts(input: 10)]) == "Mostly uncached input: 100% of the cost was input and cache writes.")
        #expect(why([TokenCounts(output: 10)]) == "Mostly writing: 100% of the cost was output.")
        #expect(why([TokenCounts(input: 500, output: 100, cacheRead: 10_000)]) == "No single cause: cache reads 33%, input 34%, output 33%."
            || why([TokenCounts(input: 500, output: 100, cacheRead: 10_000)]) == "No single cause: cache reads 34%, input 33%, output 33%.")
    }
}
