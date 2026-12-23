import Foundation

/// Codex'in oturum kayıtlarını (`rollout-*.jsonl`) ve başlık listesini (`session_index.jsonl`) olaylara çevirir.
/// Biçim resmî API değil: tanımadığı satırı sessizce atlar.
///
/// Yalnız `token_usage_record` sayılır. `token_count` satırları, Codex'in içe aktardığı Claude Code sohbetlerinde de
/// vardır; onlar sayılsa aynı iş iki kez görünürdü.
// shortcut: bu kaydı yazmayan eski Codex sürümleri sayılmaz; öyle bir log görülürse `token_count` farklarından hesapla.
// shortcut: hızlı katman (`service_tier`) okunmaz, standart fiyattan sayılır; kullanan çıkarsa `thread_settings_applied`'dan al.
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
            // Girdi, cache'ten okunanı ve cache'e yazılanı da içerir; çıktı düşünmeyi de.
            let tokens = TokenCounts(input: max(0, n("input_tokens") - read - written), output: n("output_tokens"),
                                     write5m: written, cacheRead: read)
            // Alt ajanlar kendi dosyasına yazar, ana sohbetin kimliğini taşır.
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
