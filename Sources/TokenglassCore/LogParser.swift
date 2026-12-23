import Foundation

public struct UsageRecord: Equatable, Sendable {
    public var key: String
    public var time: Date
    public var model: String
    public var speed: String
    public var tokens: TokenCounts
    /// Turun son adımı.
    public var endsTurn = false
}

public enum ToolName {
    /// mcp__sunucu__araç → sunucu; diğer araçlarda nil.
    public static func server(_ name: String) -> String? {
        guard name.hasPrefix("mcp__") else { return nil }
        let rest = name.dropFirst(5)
        guard let r = rest.range(of: "__"), r.lowerBound > rest.startIndex else { return nil }
        return String(rest[..<r.lowerBound])
    }

    /// Arayüzde: MCP araçları sunucuya toplanır.
    public static func display(_ name: String) -> String {
        server(name).map { UUID(uuidString: $0) == nil ? "\($0) (MCP)" : "connector (MCP)" } ?? name
    }

    /// Claude uygulamasının ya da bağlayıcıların getirdikleri: kullanıcının eklediği MCP sayılmaz.
    static func isBuiltIn(_ server: String) -> Bool {
        server.hasPrefix("ccd_") || server.hasPrefix("Claude_") || UUID(uuidString: server) != nil
            || ["visualize", "terminal", "mcp-registry", "scheduled-tasks", "claude-in-chrome"].contains(server)
    }
}

public enum LogEvent: Equatable, Sendable {
    case usage(UsageRecord)
    case cwd(String)
    /// Sonraki olayların sohbeti. Yalnız Codex: orada sohbet dosya yolundan okunamaz.
    case chat(String, isSubagent: Bool)
    case title(String, custom: Bool)
    case limit(at: Date, resetsAt: Date)
    case toolUse(id: String, time: Date, name: String)
    /// Yalnız boy: sonuç metni saklanmaz. Görseller karakterle ölçülmez, ayrı sayılır.
    case toolResult(id: String, chars: Int, images: Int, error: Bool)
    case mcpLoaded(server: String)
    /// Her adımda giden sabit ek: `mcp:<sunucu>`, `plugin:<ad>` (önekli skill'ler), `skill:<ad>`.
    /// `source` aynı eklentinin ayrı parçalarını ayırır (şema, adlar, talimat, skill listesi).
    case addonLoaded(name: String, source: String, tokens: Int, items: Int)
    case addonUsed(name: String)
    /// Sohbetin o ana kadarki toplamı, modele göre. Satırda zaman yok; tarayıcı önceki satırlardan verir.
    case costState(at: Date?, totals: [String: TokenCounts])
    /// Turu başlatan mesajın anı (Claude at work).
    case prompt(Date)
}

/// JSONL satırlarını olaylara çevirir. Log formatı resmî API değil: tanımadığı,
/// bozuk ya da eksik satırı sessizce atlar, asla hata fırlatmaz.
public enum LogParser {
    // Bayt ön elemesi: satırların çoğu JSON olarak hiç açılmaz.
    // Metin içindeki alıntılar \"usage\" biçiminde kaçırıldığı için eşleşmez.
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
                // Karakter = Unicode kod noktası; token tahmini bunun dörtte biri.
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
            // Baştan yüklü araç tanımları; Claude Code'un kendi araçları eklenti değil.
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

    /// Kullanıcının ya da sistemin turu başlatan metni; araç sonucu, meta, özet, kesinti notu ve yerel komut çıktısı değil.
    private static func promptTime(_ o: [String: Any]) -> Date? {
        guard o["toolUseResult"] == nil, o["isMeta"] as? Bool != true, o["isCompactSummary"] as? Bool != true,
              let content = (o["message"] as? [String: Any])?["content"] else { return nil }
        let text = content as? String ?? blocks(o).first { $0["type"] as? String == "text" }?["text"] as? String
        guard let s = text?.drop(while: \.isWhitespace), !s.isEmpty,
              !s.hasPrefix("[Request interrupted"), !s.hasPrefix("<local-command") else { return nil }
        return (o["timestamp"] as? String).flatMap(date)
    }

    private static let stamp = Data("\"timestamp\":\"".utf8)

    /// Satırın zamanı, JSON açılmadan; yalnız UTC ("…Z") biçimi, metin olarak sıralanabilir.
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
        // Dağılım yoksa ya da eksikse kalan 5 dk sayılır (API'nin varsayılanı).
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
