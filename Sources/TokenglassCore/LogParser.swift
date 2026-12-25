import Foundation

public struct UsageRecord: Equatable, Sendable {
    public var key: String
    public var time: Date
    public var model: String
    public var speed: String
    public var tokens: TokenCounts
    /// The last step of a turn.
    public var endsTurn = false
}

public enum ToolName {
    /// mcp__server__tool → server; nil for other tools.
    public static func server(_ name: String) -> String? {
        guard name.hasPrefix("mcp__") else { return nil }
        let rest = name.dropFirst(5)
        guard let r = rest.range(of: "__"), r.lowerBound > rest.startIndex else { return nil }
        return String(rest[..<r.lowerBound])
    }

    /// For the UI: MCP tools are grouped by server.
    public static func display(_ name: String) -> String {
        server(name).map { UUID(uuidString: $0) == nil ? "\($0) (MCP)" : "connector (MCP)" } ?? name
    }

    /// Brought by the Claude app or by connectors: not counted as an MCP the user added.
    static func isBuiltIn(_ server: String) -> Bool {
        server.hasPrefix("ccd_") || server.hasPrefix("Claude_") || UUID(uuidString: server) != nil
            || ["visualize", "terminal", "mcp-registry", "scheduled-tasks", "claude-in-chrome"].contains(server)
    }
}

public enum LogEvent: Equatable, Sendable {
    case usage(UsageRecord)
    case cwd(String)
    /// The chat of the events that follow. Codex only: there the chat can't be read from the file path.
    case chat(String, isSubagent: Bool)
    case title(String, custom: Bool)
    case limit(at: Date, resetsAt: Date)
    case toolUse(id: String, time: Date, name: String)
    /// Only the size: the text of a result isn't kept. Images can't be measured in characters and are counted separately.
    case toolResult(id: String, chars: Int, images: Int, error: Bool)
    case mcpLoaded(server: String)
    /// A fixed extra that goes with every step: `mcp:<server>`, `plugin:<name>` (skills with a prefix), `skill:<name>`.
    /// `source` tells apart the pieces of one add-on (schema, names, instructions, skill list).
    case addonLoaded(name: String, source: String, tokens: Int, items: Int)
    case addonUsed(name: String)
    /// The chat's total up to that point, per model. The line has no time; the scanner supplies it from earlier lines.
    case costState(at: Date?, totals: [String: TokenCounts])
    /// Time of the message that started the turn (Claude at work).
    case prompt(Date)
}

/// Turns JSONL lines into events. The log format is not an official API: lines that are unknown,
/// broken or incomplete are skipped silently; it never throws.
public enum LogParser {
    // A filter on bytes: most lines are never opened as JSON.
    // Quotes inside text don't match, because they are escaped as \"usage\".
    private static let usage = Data("\"usage\"".utf8)
    private static let aiTitle = Data("\"ai-title\"".utf8)
    private static let customTitle = Data("\"custom-title\"".utf8)
    private static let quota = Data("\"quotaLimits\"".utf8)
    private static let toolResult = Data("\"tool_result\"".utf8)
    private static let toolDelta = Data("\"deferred_tools_delta\"".utf8)
    private static let costState = Data("\"cost-state\"".utf8)
    private static let snapshot = Data("\"prompt_snapshot\"".utf8)
    private static let instructions = Data("\"mcp_instructions_delta\"".utf8)
    private static let skills = Data("\"skill_listing\"".utf8)
    private static let cwd = Data("\"cwd\"".utf8)
    private static let user = Data("\"type\":\"user\"".utf8)

    public static func parse(line: Data, needsCwd: Bool) -> [LogEvent] {
        func has(_ d: Data) -> Bool { line.range(of: d) != nil }
        guard has(usage) || has(aiTitle) || has(customTitle) || has(quota) || has(toolResult) || has(toolDelta) || has(costState)
                || has(snapshot) || has(instructions) || has(skills) || has(user) || (needsCwd && has(cwd)),
              let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any]
        else { return [] }

        var events: [LogEvent] = []
        if needsCwd, let c = o["cwd"] as? String, !c.isEmpty { events.append(.cwd(c)) }

        switch o["type"] as? String {
        case "ai-title":
            if let t = o["aiTitle"] as? String, !t.isEmpty { events.append(.title(t, custom: false)) }
        case "custom-title":
            if let t = o["customTitle"] as? String, !t.isEmpty { events.append(.title(t, custom: true)) }
        case "assistant":
            guard let time = (o["timestamp"] as? String).flatMap(date) else { break }
            if o["error"] as? String == "rate_limit",
               let q = o["quotaLimits"] as? [String: Any],
               q["rateLimitType"] as? String ?? "five_hour" == "five_hour",
               let r = (q["resetsAt"] as? NSNumber)?.doubleValue {
                events.append(.limit(at: time, resetsAt: Date(timeIntervalSince1970: r)))
            }
            if let u = usageRecord(o, time) { events.append(.usage(u)) }
            for b in blocks(o) where b["type"] as? String == "tool_use" {
                if let id = b["id"] as? String, let name = b["name"] as? String {
                    events.append(.toolUse(id: id, time: time, name: name))
                    if name == "Skill", let skill = (b["input"] as? [String: Any])?["skill"] as? String, !skill.isEmpty {
                        events.append(.addonUsed(name: Addon.skillKey(skill)))
                    }
                }
            }
        case "user":
            for b in blocks(o) where b["type"] as? String == "tool_result" {
                guard let id = b["tool_use_id"] as? String else { continue }
                let parts = b["content"] as? [[String: Any]] ?? []
                // A character = a Unicode code point; `WhyPageReport.charsPerToken` turns them into an estimate of tokens.
                let text = (b["content"] as? String).map { [$0] } ?? parts.compactMap { $0["text"] as? String }
                events.append(.toolResult(id: id, chars: text.reduce(0) { $0 + $1.unicodeScalars.count },
                                          images: parts.count { $0["type"] as? String == "image" },
                                          error: b["is_error"] as? Bool ?? false))
            }
            if let t = promptTime(o) { events.append(.prompt(t)) }
        case "attachment":
            guard let a = o["attachment"] as? [String: Any] else { break }
            events += attachment(a)
        case "cost-state":
            var totals: [String: TokenCounts] = [:]
            for (model, v) in o["modelUsage"] as? [String: Any] ?? [:] {
                guard let u = v as? [String: Any] else { continue }
                func n(_ k: String) -> Int { max(0, (u[k] as? NSNumber)?.intValue ?? 0) }
                let h = n("cacheCreationEphemeral1hInputTokens")
                totals[PriceTable.normalize(model), default: TokenCounts()] += TokenCounts(
                    input: n("inputTokens"), output: n("outputTokens"),
                    write5m: max(n("cacheCreationInputTokens") - h, n("cacheCreationEphemeral5mInputTokens")),
                    write1h: h, cacheRead: n("cacheReadInputTokens"))
            }
            if !totals.isEmpty { events.append(.costState(at: nil, totals: totals)) }
        default: break
        }
        return events
    }

    private static func attachment(_ a: [String: Any]) -> [LogEvent] {
        func tokens(_ s: String) -> Int { s.unicodeScalars.count / 4 }
        var events: [LogEvent] = []
        var sizes: [String: (tokens: Int, items: Int)] = [:]
        func add(_ key: String, _ t: Int) { sizes[key, default: (0, 0)].tokens += t; sizes[key, default: (0, 0)].items += 1 }
        let source: String
        switch a["type"] as? String {
        case "deferred_tools_delta":
            let names = a["addedNames"] as? [String] ?? []
            events += Set(names.compactMap(ToolName.server)).sorted().map { .mcpLoaded(server: $0) }
            source = "names"
            for n in names { if let s = ToolName.server(n) { add("mcp:" + s, tokens(n) + 1) } }
        case "mcp_instructions_delta":
            source = "instructions"
            for (n, block) in zip(a["addedNames"] as? [String] ?? [], a["addedBlocks"] as? [String] ?? []) { add("mcp:" + n, tokens(block)) }
        case "prompt_snapshot":
            // Tool definitions loaded from the start; Claude Code's own tools are not add-ons.
            source = "schema"
            for t in a["tools"] as? [[String: Any]] ?? [] {
                guard let s = (t["name"] as? String).flatMap(ToolName.server),
                      let d = try? JSONSerialization.data(withJSONObject: t) else { continue }
                add("mcp:" + s, d.count / 4)
            }
        case "skill_listing":
            source = "skills"
            for line in (a["content"] as? String ?? "").split(separator: "\n") where line.hasPrefix("- ") {
                guard let r = line.range(of: ": ") else { continue }
                add(Addon.skillKey(String(line[line.index(line.startIndex, offsetBy: 2)..<r.lowerBound])), tokens(String(line)) + 1)
            }
        default: return events
        }
        return events + sizes.sorted { $0.key < $1.key }.map { .addonLoaded(name: $0.key, source: source, tokens: $0.value.tokens, items: $0.value.items) }
    }

    /// Text from the user or the system that starts a turn; not a tool result, meta, a summary, an interruption note or local command output.
    private static func promptTime(_ o: [String: Any]) -> Date? {
        guard o["toolUseResult"] == nil, o["isMeta"] as? Bool != true, o["isCompactSummary"] as? Bool != true,
              let content = (o["message"] as? [String: Any])?["content"] else { return nil }
        let text = content as? String ?? blocks(o).first { $0["type"] as? String == "text" }?["text"] as? String
        guard let s = text?.drop(while: \.isWhitespace), !s.isEmpty,
              !s.hasPrefix("[Request interrupted"), !s.hasPrefix("<local-command") else { return nil }
        return (o["timestamp"] as? String).flatMap(date)
    }

    private static let stamp = Data("\"timestamp\":\"".utf8)

    /// The line's time without opening the JSON; only the UTC form ("…Z"), which sorts as text.
    static func timestamp(_ line: Data) -> String? {
        guard let r = line.range(of: stamp), let end = line[r.upperBound...].prefix(32).firstIndex(of: 34) else { return nil }
        let s = String(decoding: line[r.upperBound..<end], as: UTF8.self)
        return s.hasSuffix("Z") && s.utf8.count >= 20 ? s : nil
    }

    private static func blocks(_ o: [String: Any]) -> [[String: Any]] {
        (o["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
    }

    private static func usageRecord(_ o: [String: Any], _ time: Date) -> UsageRecord? {
        guard let m = o["message"] as? [String: Any],
              let u = m["usage"] as? [String: Any],
              let model = m["model"] as? String, model != "<synthetic>",
              let id = (m["id"] as? String) ?? (o["uuid"] as? String)
        else { return nil }
        func n(_ d: [String: Any], _ k: String) -> Int { max(0, (d[k] as? NSNumber)?.intValue ?? 0) }
        let written = n(u, "cache_creation_input_tokens")
        let split = u["cache_creation"] as? [String: Any] ?? [:]
        let h = n(split, "ephemeral_1h_input_tokens")
        // If the split is missing or incomplete, the rest counts as 5 min (the API's default).
        let tokens = TokenCounts(input: n(u, "input_tokens"), output: n(u, "output_tokens"),
                                 write5m: max(written - h, n(split, "ephemeral_5m_input_tokens")),
                                 write1h: h, cacheRead: n(u, "cache_read_input_tokens"))
        return UsageRecord(key: id + "|" + (o["requestId"] as? String ?? ""), time: time, model: model,
                           speed: u["speed"] as? String ?? "standard", tokens: tokens,
                           endsTurn: m["stop_reason"] as? String == "end_turn")
    }

    static func date(_ s: String) -> Date? {
        (try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(s, strategy: Date.ISO8601FormatStyle()))
    }
}
