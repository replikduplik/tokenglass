import Foundation

/// Rhythm: **when** Claude was used this week. Token amounts play no part.
public struct RhythmReport: Equatable, Sendable {
    public struct Week: Equatable, Sendable {
        /// [day][hour]: how many quarters of that hour have usage (0–4). Day 0 = Monday, the hour is the message's local hour.
        public var quarters = [[Int]](repeating: [Int](repeating: 0, count: 24), count: 7)

        /// Days with usage, per hour.
        public var days: [Int] { (0..<24).map { h in quarters.count { $0[h] > 0 } } }
        /// Hour slots with usage.
        public var slots: Int { quarters.reduce(0) { $0 + $1.count { $0 > 0 } } }

        /// Adjacent hours used on at least `minDays` days; the upper bound is excluded.
        public var blocks: [Range<Int>] {
            var out: [Range<Int>] = []
            for (h, n) in days.enumerated() where n >= RhythmReport.minDays {
                if let l = out.last, l.upperBound == h { out[out.count - 1] = l.lowerBound..<(h + 1) } else { out.append(h..<(h + 1)) }
            }
            return out
        }

        /// 9–13 and 20–22. nil if the blocks don't cover half of the usage or there are more than three: then there are no set hours.
        public var usual: String? {
            let b = blocks, d = days
            let covered = b.reduce(0) { $0 + d[$1].reduce(0, +) }
            guard !b.isEmpty, b.count <= 3, covered * 2 >= slots else { return nil }
            let names = b.map { "\($0.lowerBound)–\($0.upperBound)" }
            return names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last!
        }
    }

    public static let minDays = 3

    public var this = Week()
    /// All of last week.
    public var last = Week()
    /// Today; 0 = Monday.
    public var today: Int
    /// Hour slots that have begun so far.
    public var elapsedSlots: Int
    public var windows: Int
    public var lastWindows: Int
    public var limited: Int
    public var lastLimited: Int

    public init(sessions: SessionReport, messages: [Message], now: Date, calendar: Calendar = .current) {
        let start = WeekReport.start(for: now, calendar: calendar)
        let bounds = calendar.dayBounds(from: start, count: 14)
        today = (calendar.component(.weekday, from: now) + 5) % 7
        elapsedSlots = today * 24 + calendar.component(.hour, from: now) + 1
        (windows, lastWindows) = (sessions.thisCount, sessions.lastCount)
        (limited, lastLimited) = (sessions.thisLimited, sessions.lastLimited)
        var seen = Set<Int>()
        for m in messages where m.time >= start && m.time <= now {
            guard let d = bounds.lastIndex(where: { $0 <= m.time }), d < 14 else { continue }
            let c = calendar.dateComponents([.hour, .minute], from: m.time), h = c.hour!
            let new = seen.insert(d * 96 + h * 4 + c.minute! / 15).inserted
            if d < 7 {
                if new { last.quarters[d][h] += 1 }
            } else {
                if new { this.quarters[d - 7][h] += 1 }
            }
        }
    }

    /// This week shows no habit before three days have passed; until then last week's is given.
    public var headline: String {
        if let u = this.usual { return "Mostly \(u)" }
        if today < Self.minDays {
            guard last.slots > 0 else { return this.slots == 0 ? "No usage yet this week" : "Too early to tell" }
            return last.usual.map { "Last week: mostly \($0)" } ?? "Last week: no set hours"
        }
        return this.slots == 0 ? "No usage yet this week" : "No set hours"
    }

    /// While the headline is about last week, the map shows this week; the panel labels the map separately.
    public var headlineIsLastWeek: Bool { this.usual == nil && today < Self.minDays && last.slots > 0 }

    public var subtitle: String {
        "Used in \(this.slots) of \(elapsedSlots) hour slots so far, " + (last.slots == 0 ? "none last week." : "\(last.slots) of 168 last week.")
    }

    public var windowText: String {
        var s = "\(Format.count(windows, "five-hour window")) (estimated), \(lastWindows) last week."
        switch (limited, lastLimited) {
        case (0, 0): s += " No rate limits hit."
        case (let a, 0): s += " Rate limited \(Format.count(a, "time")) this week."
        case (0, let b): s += " Rate limited \(Format.count(b, "time")) last week."
        case (let a, let b): s += " Rate limited \(Format.count(a, "time")) this week, \(b) last week."
        }
        return s
    }
}
