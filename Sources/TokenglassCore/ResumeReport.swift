import Foundation

/// The state of a session's cache: from the context and time of its last main step.
public struct SessionHeat: Equatable, Sendable, Identifiable {
    public var id: String
    public var project: String
    public var title: String?
    /// Computer it runs on; empty = this Mac.
    public var machine = ""
    public var context: Int
    public var last: Date
    public var warmUntil: Date
    /// Extra cost of returning when cold (writing again − reading); nil if the price is unknown.
    public var resumeCost: Double?
    /// Cost of reading the context again at each step while warm.
    public var stepCost: Double?

    /// Where the cost per step rises clearly (measured on December 2: 100–200k $0.075, 300–500k $0.119).
    public static let big = 300_000
    /// Cold sessions smaller than this aren't shown: the cost of returning doesn't matter.
    public static let coldFloor = 100_000
    /// 31 of 32 returns after a break of more than an hour come within 24 hours (measured on December 2).
    public static let lookback: TimeInterval = 24 * 3600

    public func isWarm(at now: Date) -> Bool { now < warmUntil }
    public func minutesLeft(at now: Date) -> Int { max(1, Int((warmUntil.timeIntervalSince(now) / 60).rounded(.up))) }
    public var isBig: Bool { context >= Self.big }
    /// Those that call for action first: big and warm; then warm.
    func rank(_ now: Date) -> Int { isWarm(at: now) ? (isBig ? 2 : 1) : 0 }

    /// Reading renews the time too; the kind of the last write sets its length. 5 min if no write was seen.
    static func ttl(_ t: TokenCounts, else old: TimeInterval?) -> TimeInterval? {
        t.write1h > 0 ? 3600 : t.write5m > 0 ? 300 : old
    }

    /// From each session's last main step, without subagents and the unlogged share. Order: `rank`, then newest.
    /// `excluding`: CLI sessions the desktop app left behind within a chat; there is no way back to them.
    public static func sessions(_ messages: [Message], now: Date, titles: [String: String] = [:], excluding: Set<String> = [],
                                prices: PriceTable = .builtin) -> [SessionHeat] {
        var last: [String: Message] = [:], ttl: [String: TimeInterval] = [:]
        for m in messages where !m.isSubagent && !m.isExtra && m.time <= now && !excluding.contains(m.chatID) {
            if let old = last[m.chatID], old.time > m.time { continue }
            ttl[m.chatID] = Self.ttl(m.tokens, else: ttl[m.chatID])
            last[m.chatID] = m
        }
        return last.map { chat, m in
            let t = ttl[chat] ?? 300, context = m.tokens.prompt + m.tokens.wrote, p = prices.price(for: m)
            return SessionHeat(id: chat, project: ProjectName.display(m.project), title: titles[chat], machine: m.machine, context: context,
                               last: m.time, warmUntil: m.time + t,
                               resumeCost: p.map { Double(context) * ((t == 3600 ? $0.write1h : $0.write5m) - $0.cacheRead) / 1e6 },
                               stepCost: p.map { Double(context) * $0.cacheRead / 1e6 })
        }
        .sorted { ($0.rank(now), $0.last, $0.id) > ($1.rank(now), $1.last, $1.id) }
    }

    /// The last 24 hours: warm always, cold if big enough.
    static func recent(_ h: SessionHeat, _ now: Date) -> Bool {
        now.timeIntervalSince(h.last) < lookback && (h.isWarm(at: now) || h.context >= coldFloor)
    }

    /// For Today's project rows; within each project the order of `sessions` is kept.
    public static func byProject(_ all: [SessionHeat], now: Date) -> [String: [SessionHeat]] {
        Dictionary(grouping: all.filter { recent($0, now) }, by: \.project)
    }

    /// Returns to a session after its cache expired: how many, and the extra cost of writing it again (priced ones only).
    /// Measured: what is written on return equals the previous context (median ratio 1.00 over 31 returns).
    public static func coldRestarts(_ messages: [Message], from: Date, to: Date,
                                    prices: PriceTable = .builtin) -> (count: Int, cost: Double) {
        var byChat: [String: [Message]] = [:]
        for m in messages where !m.isSubagent && !m.isExtra && m.time <= to { byChat[m.chatID, default: []].append(m) }
        var count = 0, cost = 0.0
        for list in byChat.values {
            var ttl: TimeInterval?
            let sorted = list.sorted { $0.time < $1.time }
            for (a, b) in zip(sorted, sorted.dropFirst()) {
                ttl = Self.ttl(a.tokens, else: ttl)
                let before = a.tokens.prompt + a.tokens.wrote, written = b.tokens.write5m + b.tokens.write1h
                guard b.time >= from, b.time.timeIntervalSince(a.time) >= (ttl ?? 300),
                      b.tokens.cacheRead * 2 < before, written > 0, let p = prices.price(for: b) else { continue }
                count += 1
                cost += Double(min(written, before)) * ((b.tokens.write1h >= b.tokens.write5m ? p.write1h : p.write5m) - p.cacheRead) / 1e6
            }
        }
        return (count, cost)
    }
}

/// "Where do I pick up": live, cold and earlier sessions.
public struct ResumeReport: Equatable, Sendable {
    public var live: [SessionHeat] = []
    /// Last 24 hours, big ones.
    public var cold: [SessionHeat] = []
    /// The latest session of projects not touched in the last 24 hours. Temporary sessions are one-off jobs and are left out.
    public var earlier: [SessionHeat] = []
    /// This week's typical opening context: what a new session costs.
    public var newStart: Int?
    public var now: Date

    public init(_ all: [SessionHeat], now: Date, newStart: Int? = nil) {
        self.now = now
        self.newStart = newStart
        live = all.filter { $0.isWarm(at: now) }
        cold = all.filter { !$0.isWarm(at: now) && SessionHeat.recent($0, now) }
        let touched = Set(all.filter { now.timeIntervalSince($0.last) < SessionHeat.lookback }.map(\.project))
        var seen = Set<String>()
        earlier = all.filter { !touched.contains($0.project) && $0.project != ProjectName.temp }
            .sorted { ($0.last, $0.id) > ($1.last, $1.id) }
            .filter { seen.insert($0.project).inserted }
    }

    public var isEmpty: Bool { live.isEmpty && cold.isEmpty && earlier.isEmpty }
    public var coldCost: Double { cold.compactMap(\.resumeCost).reduce(0, +) }
}
