import Foundation

/// Turns Codex's session records (`rollout-*.jsonl`) and title list (`session_index.jsonl`) into events.
/// The format is not an official API: a line it doesn't know is skipped silently.
///
/// Only `token_usage_record` counts. `token_count` lines are also in the Claude Code chats that
/// Codex imports; counting them would show the same work twice.
// shortcut: older Codex versions that don't write this record aren't counted; if such a log turns up, compute it from the `token_count` differences.
// shortcut: the fast tier (`service_tier`) isn't read and counts at the standard price; take it from `thread_settings_applied` if someone uses it.
enum CodexParser {
    private static let usage = Data("\"token_usage_record\"".utf8)
    private static let meta = Data("\"session_meta\"".utf8)
    private static let title = Data("\"thread_name\"".utf8)

    static func parse(line: Data, needsCwd: Bool) -> [LogEvent] {
        func has(_ d: Data) -> Bool { line.range(of: d) != nil }
        guard has(usage) || (needsCwd && has(meta)) || has(title),
              let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return [] }
        let p = o["payload"] as? [String: Any] ?? [:]
        switch o["type"] as? String {
        case "session_meta":
            guard needsCwd, let c = p["cwd"] as? String, !c.isEmpty else { return [] }
            return [.cwd(c)]
        case "token_usage_record":
            guard let time = (o["timestamp"] as? String).flatMap(LogParser.date), let u = p["usage"] as? [String: Any],
                  let id = p["response_id"] as? String, let model = p["model"] as? String,
                  let thread = p["thread_id"] as? String else { return [] }
            func n(_ k: String) -> Int { max(0, (u[k] as? NSNumber)?.intValue ?? 0) }
            let read = n("cached_input_tokens"), written = n("cache_write_input_tokens")
            // Input includes what was read from and written to the cache; output includes thinking.
            let tokens = TokenCounts(input: max(0, n("input_tokens") - read - written), output: n("output_tokens"),
                                     write5m: written, cacheRead: read)
            // Subagents write to their own file and carry the main chat's id.
            let chat = p["session_id"] as? String ?? thread
            return [.chat(UsageSource.codexPrefix + chat, isSubagent: chat != thread),
                    .usage(UsageRecord(key: UsageSource.codexPrefix + id, time: time, model: model, speed: "standard", tokens: tokens))]
        case nil:
            guard let id = o["id"] as? String, let t = o["thread_name"] as? String, !t.isEmpty else { return [] }
            return [.chat(UsageSource.codexPrefix + id, isSubagent: false), .title(t, custom: false)]
        default: return []
        }
    }
}
