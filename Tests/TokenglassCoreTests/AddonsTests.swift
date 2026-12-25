import Foundation
import Testing
@testable import TokenglassCore

func attach(_ body: String) -> String { #"{"type":"attachment","attachment":\#(body)}"# + "\n" }

@Suite struct AddonScanTests {
    let s = Sandbox()

    @Test func piecesAddUpWithoutSubagents() throws {
        let snap = attach(#"{"type":"prompt_snapshot","tools":[{"name":"Bash","description":"x"},{"name":"mcp__a__x"}]}"#)
        try s.write("p/s1.jsonl", msg("m1") + snap
            + attach(#"{"type":"prompt_snapshot","tools":[]}"#) // a smaller copy later doesn't overwrite it
            + attach(#"{"type":"mcp_instructions_delta","addedNames":["a"],"addedBlocks":["\#(String(repeating: "x", count: 40))"]}"#)
            + attach(#"{"type":"deferred_tools_delta","addedNames":["mcp__b__y","Cron"]}"#)
            + attach(#"{"type":"skill_listing","content":"- d:r: abcdefgh\n- solo: xyz\nnot a skill","isInitial":true}"#)
            + use("u1", "Skill").replacing(#""input":{}"#, with: #""input":{"skill":"d:r"}"#))
        try s.write("p/s1/subagents/agent.jsonl", snap.replacing("mcp__a__x", with: "mcp__sub__x")
            + use("u2", "Skill").replacing(#""input":{}"#, with: #""input":{"skill":"solo"}"#))
        try s.scan()
        // {"name":"mcp__a__x"} is 20 bytes → 5; instructions 40 → 10; the name "mcp__b__y" 9/4 + 1 → 3
        #expect(try s.store.addonLoads(from: .distantPast) == [
            AddonLoad(chat: "s1", name: "mcp:a", tokens: 15, items: 1),
            AddonLoad(chat: "s1", name: "mcp:b", tokens: 3, items: 1),
            AddonLoad(chat: "s1", name: "plugin:d", tokens: 4, items: 1),
            AddonLoad(chat: "s1", name: "skill:solo", tokens: 3, items: 1),
        ])
        #expect(try s.store.addonUses() == ["s1": ["plugin:d", "skill:solo"]])
        #expect(try s.store.addonLoads(from: LogParser.date("2026-11-11T00:00:00Z")!).isEmpty)
    }

    @Test(arguments: [("design:review", "plugin:design"), ("loop", "skill:loop"), (":x", "skill::x")])
    func skillKey(skill: String, key: String) { #expect(Addon.skillKey(skill) == key) }
}

@Suite struct AddonsReportTests {
    var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return c
    }
    let now = LogParser.date("2026-11-25T12:00:00Z")!
    let t = LogParser.date("2026-11-24T10:00:00Z")!

    func m(_ chat: String, _ project: String, sub: Bool = false) -> Message {
        Message(time: t, chatID: chat, isSubagent: sub, project: project, model: "claude-opus-5-5", speed: "standard",
                tokens: TokenCounts(output: 1))
    }
    func l(_ chat: String, _ name: String, _ tokens: Int, _ items: Int = 1) -> AddonLoad {
        AddonLoad(chat: chat, name: name, tokens: tokens, items: items)
    }

    var report: AddonsReport {
        let loads = [
            l("c1", "mcp:Claude_Browser", 1000), l("c1", "mcp:mine", 500), l("c1", "mcp:loc", 300), l("c1", "mcp:computer-use", 2),
            l("c1", "plugin:design", 200, 9), l("c1", "plugin:anthropic-skills", 400, 20),
            l("c1", "skill:security-audit", 50), l("c1", "skill:loop", 30),
            l("c2", "mcp:Claude_Browser", 1000), l("c2", "plugin:anthropic-skills", 400, 20), l("c2", "skill:loop", 30),
            l("old", "mcp:mine", 9999),
        ]
        let config = AddonConfig(userMCPs: ["mine"], projectMCPs: ["/p/a": ["loc"]], userSkills: ["security-audit"], plugins: [
            "design": .init(projects: ["/p/a"]),
            "ponytail": .init(projects: ["/p/a"], background: "hook"),
            "swift-lsp": .init(projects: ["/p/b"], background: "LSP"),
            "unused": .init(projects: ["/p/z"], background: "hook"),
        ])
        let call = ToolCall(time: t, chatID: "c1", isSubagent: true, name: "mcp__Claude_Browser__nav", chars: 1, images: 0)
        return AddonsReport(messages: [m("c1", "/p/a"), m("c1", "/p/a"), m("c1", "/p/a", sub: true), m("c2", "/p/b")],
                            loads: loads, uses: ["c1": ["plugin:design"], "old": ["mcp:mine"]], tools: [call],
                            config: config, now: now, calendar: cal)
    }

    @Test func groupsAndStatuses() {
        let r = report
        #expect(r.app.map(\.name) == ["Claude_Browser", "Skill list", "computer-use"])
        #expect(r.app[0].status == .used(1, of: 2) && r.app[0].tokens == 1000)
        #expect(r.app[1].kind == "21 skills" && r.app[1].tokens == 430 && r.app[1].status == .never(2))
        #expect(r.user.map(\.name) == ["mine", "security-audit"] && r.user.map(\.kind) == ["MCP", "Skill"])
        #expect(r.projects.map(\.name) == ["a", "b"])
        #expect(r.projects[0].items.map(\.name) == ["loc", "design", "ponytail"])
        #expect(r.projects[0].items[1].status == .used(1, of: 1) && r.projects[0].items[1].kind == "Plugin · 9 skills")
        #expect(r.projects[0].items[2].status == .background && r.projects[0].items[2].tokens == nil
            && r.projects[0].items[2].kind == "Plugin · hook")
        #expect(r.projects[1].items.map(\.kind) == ["Plugin · LSP"])
    }

    /// Size × main steps × cache read ($0.20/M); subagent steps don't count.
    @Test func costAndTexts() {
        let r = report
        #expect(abs(r.app[0].cost - 1000 * 3 * 0.2e-6) < 1e-12)
        #expect(abs(r.total - (1000 * 3 + 500 * 2 + 300 * 2 + 2 * 2 + 200 * 2 + 430 * 3 + 50 * 2) * 0.2e-6) < 1e-12)
        #expect(r.neverCalled == 5 && r.subtitle == "Every step rereads their tool lists. 5 were never called.")
        #expect(r.headline == "Add-ons cost \(Format.dollars(r.total)) this week just by being loaded")
        let empty = AddonsReport(messages: [], loads: [], uses: [:], tools: [], config: AddonConfig(), now: now, calendar: cal)
        #expect(empty.isEmpty && empty.headline == "No add-ons loaded this week" && empty.subtitle == "Every step rereads their tool lists.")
    }

    @Test func settingsAreRead() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "tg-home-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        func put(_ rel: String, _ text: String) throws {
            let u = home.appending(path: rel)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: u)
        }
        try put(".claude.json", #"{"mcpServers":{"m":{}},"projects":{"/x/proj":{"mcpServers":{"pm":{}},"enabledMcpjsonServers":["shared"]}}}"#)
        try put(".claude/skills/s1/SKILL.md", "")
        try put("px/hooks/h.json", "{}")
        try put("py/.claude-plugin/plugin.json", #"{"lspServers":{}}"#)
        let root = home.path(percentEncoded: false)
        try put(".claude/plugins/installed_plugins.json", """
            {"plugins":{"x@mk":[{"scope":"local","projectPath":"/p/a","installPath":"\(root)/px"}],
             "y@mk":[{"scope":"user","installPath":"\(root)/py"}],
             "z@mk":[{"scope":"local","projectPath":"/p/b","installPath":"\(root)/nope"}]}}
            """)
        let c = AddonConfig.read(projects: ["/x/proj", "/x/other"], home: home)
        #expect(c.projectMCPs == ["/x/proj": ["pm", "shared"], "/x/other": []])
        #expect(c.userMCPs == ["m"] && c.userSkills == ["s1"])
        #expect(c.plugins == ["x": .init(projects: ["/p/a"], background: "hook"), "y": .init(background: "LSP"),
                              "z": .init(projects: ["/p/b"])])
    }
}
