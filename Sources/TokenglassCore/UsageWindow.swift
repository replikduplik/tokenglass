import Foundation

/// 5 saatlik kullanım penceresi ("oturum"). Başlangıç ilk yerel mesajdan TAHMİN;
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
                var w = UsageWindow(start: m.time, end: m.time + length, confirmed: false, messages: [])
                if let l = limits.first(where: {
                    $0.at >= w.start && $0.at < w.end && $0.resetsAt > $0.at && $0.resetsAt <= $0.at + length
                }) {
                    w.end = l.resetsAt
                    w.start = l.resetsAt - length
                    w.confirmed = true
                    if let p = out.last, w.start < p.end { w.start = p.end }
                }
                out.append(w)
            }
            out[out.count - 1].messages.append(m)
        }
        return out
    }
}
