import Foundation

/// The big Rhythm page: the hours of the last four weeks, the profile and the last seven days. Only "when"; token amounts play no part.
public struct RhythmPageReport: Equatable, Sendable {
    /// nil = too few records or no usage; `headline` and `line` say why.
    public private(set) var profile: RhythmProfile?
    public private(set) var headline: String
    public private(set) var line: String
    /// The reason for the profile.
    public private(set) var why: Tip?
    public private(set) var periods: [Range<Int>] = []
    /// How many of the last 28 days are recorded.
    public private(set) var span = 0
    /// [day][hour]: days with usage in that hour over the last 28 days. Day 0 = Monday.
    public private(set) var map = [[Int]](repeating: [Int](repeating: 0, count: 24), count: 7)
    /// How often that day of the week occurs in the record.
    public private(set) var occurrences = [Int](repeating: 0, count: 7)
    /// The day's average time, in quarter hours.
    public private(set) var averages = [Int](repeating: 0, count: 7)
    /// Per hour, the days with usage in the last seven days.
    public private(set) var days = [Int](repeating: 0, count: 24)
    /// The seven days before, up to the same moment; nil if they aren't fully recorded.
    public private(set) var before: [Int]?
    public private(set) var weekHeadline: String
    public private(set) var longest: String?
    public private(set) var longestTip: Tip?
    public private(set) var late = "none"
    public private(set) var limitText: String?
    /// How long Claude worked in the last seven days; nil without turns.
    public private(set) var claudeWork: String?

    public var hasUsage: Bool { map.contains { $0.contains { $0 > 0 } } }

    /// The earliest moment needed: each of the seven days has its own 28 days.
    public static func from(now: Date, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(adding: -33, to: calendar.startOfDay(for: now))
    }

    /// Start of the last seven days (including today).
    public static func weekStart(now: Date, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(adding: -6, to: calendar.startOfDay(for: now))
    }

    /// `times`: moments of usage (order and repeats don't matter). `limited`: starts of the sessions that hit the limit.
    /// `turns`: Claude's turns (`Store.turns`).
    public init(times: [Date], first: Date?, limited: [Date], turns: [ClosedRange<Date>] = [], now: Date, calendar: Calendar = .current) {
        // January 1, 2001 is a Monday: day number % 7 = day of the week.
        let monday = calendar.date(from: DateComponents(year: 2001, month: 1, day: 1))!
        func number(_ d: Date) -> Int { calendar.dateComponents([.day], from: monday, to: calendar.startOfDay(for: d)).day! }
        func quarter(_ d: Date) -> Int {
            let c = calendar.dateComponents([.hour, .minute], from: d)
            return c.hour! * 4 + c.minute! / 15
        }
        let today = number(now), nowQuarter = quarter(now), oldest = Self.from(now: now, calendar: calendar)
        var slots: [Int: Set<Int>] = [:]
        for t in times where t >= oldest && t <= now { slots[number(t), default: []].insert(quarter(t)) }
        let firstDay = first.flatMap { $0 <= now ? number($0) : nil } ?? today + 1
        let start = max(firstDay, today - 27)
        span = today - start + 1

        var total = [Int](repeating: 0, count: 7)
        for d in start..<(start + span) {
            occurrences[d % 7] += 1
            total[d % 7] += slots[d]?.count ?? 0
            for h in Set((slots[d] ?? []).map { $0 / 4 }) { map[d % 7][h] += 1 }
        }
        for w in 0..<7 where occurrences[w] > 0 { averages[w] = Int((Double(total[w]) / Double(occurrences[w])).rounded()) }

        let week = today - 6
        var now7 = 0, before7 = 0, lateCount = 0, previous = [Int](repeating: 0, count: 24)
        for d in (week - 7)...today {
            let q = (slots[d] ?? []).filter { d != week - 1 || $0 <= nowQuarter }
            if d >= week {
                now7 += q.count
                lateCount += q.count { $0 >= 88 || $0 < 20 }
                for h in Set(q.map { $0 / 4 }) { days[h] += 1 }
            } else {
                before7 += q.count
                for h in Set(q.map { $0 / 4 }) { previous[h] += 1 }
            }
        }
        let comparable = firstDay <= week - 7
        if comparable { before = previous }
        let length = now7 == 0 ? "no usage" : Self.duration(now7)
        let change = switch (comparable, now7 - before7) {
        case (false, _): ""
        case (_, 0): ", same as the 7 days before"
        case _ where before7 == 0: ", none the 7 days before"
        case _ where now7 == 0: ", \(Self.duration(before7)) the 7 days before"
        case (_, let d): ", \(Self.duration(abs(d))) \(d < 0 ? "less" : "more") than the 7 days before"
        }
        weekHeadline = "Last 7 days: \(length)\(change)"
        if now7 > 0 {
            if lateCount > 0 { late = "\(Self.duration(lateCount)), \(TodayReport.share(Double(lateCount), of: Double(now7))) of your time" }
            let all = Stretch.all(slots, from: week, to: today), best = all.map(\.count).max()!
            // The latest one on a tie.
            let l = all.last { $0.count == best }!
            longest = Self.duration(l.count)
            func date(_ i: Int) -> String {
                let c = calendar.dateComponents([.day, .month], from: calendar.adding(days: i, to: monday))
                return "\(dayNames[i % 7]) \(c.day!) \(monthNames[c.month! - 1])"
            }
            let a = l.start / 96, b = (l.end - 1) / 96, end = Self.clock(l.end - b * 96)
            longestTip = Tip("Longest stretch", (a == b ? "\(date(a)), \(Self.clock(l.start % 96))–\(end)" : "\(date(a)) \(Self.clock(l.start % 96)) to \(date(b)) \(end)")
                             + ". A pause of up to 15 minutes doesn't end a stretch.")
        }
        let weekStart = Self.weekStart(now: now, calendar: calendar)
        let hits = limited.count { $0 >= weekStart && $0 <= now }
        if hits > 0 { limitText = "Rate limited \(Format.count(hits, "time"))" } // the section's title already says "Last 7 days"
        let work = Int(Self.covered(turns.filter { $0.lowerBound >= weekStart && $0.lowerBound <= now }
            .map { $0.lowerBound...min($0.upperBound, now) }) / 60)
        if work > 0 { claudeWork = Self.minutes(work) }

        guard map.contains(where: { $0.contains { $0 > 0 } }) else {
            headline = "No usage in the last 4 weeks"
            line = "Your hours appear here once there is usage."
            return
        }
        // The one shown is the most frequent profile of the last seven days (the latest on a tie); no state is kept.
        let recent = (week...today).compactMap { ProfileBasis(slots, first: firstDay, day: $0) }
        let tally = Dictionary(recent.map { ($0.profile, 1) }, uniquingKeysWith: +)
        guard let top = tally.values.max(), let basis = recent.last(where: { tally[$0.profile] == top }) else {
            headline = "Getting to know you"
            line = "Your profile takes shape after 14 days. \(span) so far."
            return
        }
        profile = basis.profile
        periods = basis.periods
        headline = basis.profile.rawValue
        line = basis.profile.line
        let since = basis.span == 28 ? "Over the last 4 weeks" : "Over the last \(basis.span) days"
        why = Tip("Why \(headline)?", since + basis.evidence + " Just for fun. It changes when your hours do.")
    }

    /// The "Usual" lines above the map: a period that crosses midnight is two pieces.
    public var marks: [Range<Int>] {
        periods.flatMap { $0.upperBound > 24 ? [$0.lowerBound..<24, 0..<($0.upperBound - 24)] : [$0] }.sorted { $0.lowerBound < $1.lowerBound }
    }

    static func duration(_ quarters: Int) -> String { minutes(quarters * 15) }

    static func minutes(_ n: Int) -> String {
        let h = n / 60, m = n % 60
        return h == 0 ? "\(m)m" : m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    /// The time the ranges cover: parallel sessions count once.
    static func covered(_ ranges: [ClosedRange<Date>]) -> TimeInterval {
        var total = 0.0, end = Date.distantPast
        for r in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            total += max(0, r.upperBound.timeIntervalSince(max(r.lowerBound, end)))
            end = max(end, r.upperBound)
        }
        return total
    }

    public func average(_ day: Int) -> String { averages[day] == 0 ? "–" : Self.duration(averages[day]) }

    private static func clock(_ q: Int) -> String { String(format: "%02d:%02d", q / 4 % 24, q % 4 * 15) }
}
