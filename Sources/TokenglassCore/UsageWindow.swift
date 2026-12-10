import Foundation

/// 5 saatlik kullanım penceresi ("oturum"). Başlangıç ilk yerel mesajın 10 dakikaya aşağı yuvarlanmışı: TAHMİN;
/// içinde limit olayı varsa bitiş sunucunun bildirdiği `resetsAt` olur.
public struct UsageWindow: Equatable, Sendable {
    public static let length: TimeInterval = 5 * 3600
    public var start: Date
    public var end: Date
    public var confirmed: Bool
    public var messages: [Message]

    /// `messages` zaman sıralı olmalı.
    public static func build(_ messages: [Message], limits: [LimitEvent] = []) -> [UsageWindow] {
        var out: [UsageWindow] = []
        for m in messages {
            if out.isEmpty || m.time >= out[out.count - 1].end {
                // Sunucu pencereyi 10 dakikaya yuvarlıyor: 09:19 → 09:10 (limit kaydı), 11:09 → 11:00, 20:31 → 20:30,
                // 18:10 → 18:10 (Ayarlar → Kullanım). Önceki pencerenin içine taşmaz.
                let start = max(Date(timeIntervalSince1970: (m.time.timeIntervalSince1970 / 600).rounded(.down) * 600), out.last?.end ?? .distantPast)
                var w = UsageWindow(start: start, end: start + length, confirmed: false, messages: [])
                if let l = limits.first(where: {
                    $0.at >= w.start && $0.at < w.end && $0.resetsAt > $0.at && $0.resetsAt <= $0.at + length
                }) {
                    let serverStart = l.resetsAt - length
                    if serverStart > m.time + 60 {
                        // Sunucunun penceresi bu mesajdan sonra açılmış: mesaj, loglarda görünmeyen kullanımın
                        // (claude.ai, başka cihaz) açtığı önceki pencerenin sonuna düşer. O pencere sunucununki açılınca biter.
                        w.end = serverStart
                    } else {
                        w.end = l.resetsAt
                        w.start = serverStart
                        w.confirmed = true
                        if let p = out.last, w.start < p.end { w.start = p.end }
                    }
                }
                out.append(w)
            }
            out[out.count - 1].messages.append(m)
        }
        return out
    }
}
