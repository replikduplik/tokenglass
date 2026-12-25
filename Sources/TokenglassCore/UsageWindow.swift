import Foundation

/// A five-hour usage window ("session"). Its start is the first local message rounded down to 10 minutes: an ESTIMATE;
/// if there is a limit event inside it, its end is the `resetsAt` the server reported.
public struct UsageWindow: Equatable, Sendable {
    public static let length: TimeInterval = 5 * 3600
    public var start: Date
    public var end: Date
    public var confirmed: Bool
    public var messages: [Message]

    /// `messages` must be in order of time.
    public static func build(_ messages: [Message], limits: [LimitEvent] = []) -> [UsageWindow] {
        var out: [UsageWindow] = []
        for m in messages {
            if out.isEmpty || m.time >= out[out.count - 1].end {
                // The server rounds windows to 10 minutes: 09:19 → 09:10 (limit record), 11:09 → 11:00, 20:31 → 20:30,
                // 18:10 → 18:10 (Settings → Usage). It doesn't reach into the previous window.
                let start = max(Date(timeIntervalSince1970: (m.time.timeIntervalSince1970 / 600).rounded(.down) * 600), out.last?.end ?? .distantPast)
                var w = UsageWindow(start: start, end: start + length, confirmed: false, messages: [])
                if let l = limits.first(where: {
                    $0.at >= w.start && $0.at < w.end && $0.resetsAt > $0.at && $0.resetsAt <= $0.at + length
                }) {
                    let serverStart = l.resetsAt - length
                    if serverStart > m.time + 60 {
                        // The server's window opened after this message: the message falls at the end of an earlier window
                        // opened by usage that isn't in the logs (claude.ai, another device). That one ends when the server's opens.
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
