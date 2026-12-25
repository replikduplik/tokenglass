import Foundation

/// The race page: the cumulative lines of two weeks and the details of each day.
public struct RaceReport: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        /// Days since Monday 00:00 (0–7).
        public var day: Double
        public var tokens: Int
    }

    public struct Day: Equatable, Sendable, Identifiable {
        public enum State: Equatable, Sendable { case past, today, future }
        /// 0 = Monday
        public var id: Int
        public var state: State
        public var this = Summary()
        public var last = Summary()
        public var chats = 0
        /// That day of this week, by cost, largest first.
        public var projects: [(name: String, cost: Double)] = []

        public static func == (a: Day, b: Day) -> Bool {
            a.id == b.id && a.state == b.state && a.this == b.this && a.last == b.last && a.chats == b.chats
                && a.projects.elementsEqual(b.projects) { $0 == $1 }
        }
    }

    /// 4 points a day (one every 6 hours).
    public static let perDay = 4

    public var now: Date
    /// All of last week.
    public var lastLine: [Point] = []
    /// This week until now; the last point is exactly now.
    public var thisLine: [Point] = []
    public var this = Summary()
    public var last = Summary()
    /// Last week's total up to this very moment. The race is run against it.
    public var lastSoFar = 0
    public var days: [Day]

    /// Positive: ahead of last week.
    public var lead: Int { this.tokens.total - lastSoFar }

    /// `week`: Monday of the week that races; nil = the week of `now`. A finished week races as a whole against all of the one before.
    public init(messages: [Message], now: Date, week: Date? = nil, calendar: Calendar = .current, prices: PriceTable = .builtin) {
        self.now = now
        let start = week.map { calendar.adding(days: -7, to: $0) } ?? WeekReport.start(for: now, calendar: calendar)
        let bounds = calendar.dayBounds(from: start, count: 14)
        /// Position by calendar day: each day is 1 unit, even when the clocks change.
        func place(_ t: Date) -> Double? {
            guard let i = bounds.lastIndex(where: { $0 <= t }), i < 14 else { return nil }
            return Double(i) + t.timeIntervalSince(bounds[i]) / bounds[i + 1].timeIntervalSince(bounds[i])
        }
        let here = now >= bounds[14] ? 7 : place(now)! - 7
        days = (0..<7).map { Day(id: $0, state: Double($0) > here ? .future : Int(here) == $0 ? .today : .past) }

        var lastAt: [(Double, Int)] = [], thisAt: [(Double, Int)] = []
        var chats = [Set<String>](repeating: [], count: 7)
        var projects = [[String: Double]](repeating: [:], count: 7)
        for m in messages where m.time >= start && m.time <= now {
            guard let p = place(m.time) else { continue }
            let d = Int(p) % 7
            if p < 7 {
                lastAt.append((p, m.tokens.total))
                last.add(m, prices)
                days[d].last.add(m, prices)
                if p <= here { lastSoFar += m.tokens.total }
            } else {
                thisAt.append((p - 7, m.tokens.total))
                this.add(m, prices)
                days[d].this.add(m, prices)
                chats[d].insert(m.chatID)
                projects[d][ProjectName.display(m.project), default: 0] += prices.cost(of: m) ?? 0
            }
        }
        for i in 0..<7 {
            days[i].chats = chats[i].count
            days[i].projects = projects[i].map { (name: $0.key, cost: $0.value) }.sorted { ($1.cost, $0.name) < ($0.cost, $1.name) }
        }
        let ticks = (0...(7 * Self.perDay)).map { Double($0) / Double(Self.perDay) }
        func line(_ at: [(Double, Int)], _ xs: [Double]) -> [Point] {
            let sorted = at.sorted { $0.0 < $1.0 }
            var i = 0, sum = 0
            return xs.map { x in
                while i < sorted.count, sorted[i].0 <= x { sum += sorted[i].1; i += 1 }
                return Point(day: x, tokens: sum)
            }
        }
        lastLine = line(lastAt, ticks)
        thisLine = line(thisAt, ticks.filter { $0 < here } + [here])
    }

    /// Axis lines: at most 5 round values, starting at 0.
    public static func ticks(upTo top: Int) -> [Int] {
        guard top > 0 else { return [0] }
        var step = 1
        while true {
            for m in [1, 2, 5] where top / (step * m) < 5 { return Array(stride(from: 0, through: top, by: step * m)) }
            step *= 10
        }
    }
}
