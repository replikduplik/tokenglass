import Foundation

/// Recap of the week that closed: all of last week against all of the week before.
public struct RecapReport: Equatable, Sendable {
    public var now: Date
    /// Last week's Monday and Sunday at 00:00.
    public var start: Date
    public var end: Date
    public var last = Summary()
    public var before = Summary()
    /// Tokens from Monday to Sunday.
    public var days = [Int](repeating: 0, count: 7)
    /// The top project by cost; nil if there is no priced usage.
    public var topProject: String?
    public var topCost = 0.0
    /// Number of active days in a row ending today (or yesterday, if today is empty).
    public var streak = 0
    /// The streak reaches back to the first record: the real number may be higher.
    public var streakIsMinimum = false
    /// Today is the first day of the week: the card opens by itself.
    public var isMonday: Bool
    /// Recording began last week (or the week before): that week is incomplete.
    public var lastIsPartial = false
    public var beforeIsPartial = false

    private let calendar: Calendar

    /// `messages` at least from `from(now:)`; `activity`: times that stand for every active moment, from the very first.
    public init(messages: [Message], activity: [Date], now: Date, calendar: Calendar = .current, prices: PriceTable = .builtin) {
        self.now = now
        self.calendar = calendar
        let start = WeekReport.start(for: now, calendar: calendar)
        self.start = start
        end = calendar.adding(days: 6, to: start)
        isMonday = calendar.component(.weekday, from: now) == 2
        let beforeStart = calendar.adding(days: -7, to: start)
        let bounds = calendar.dayBounds(from: start, count: 7)
        var projects: [String: Double] = [:]
        for m in messages where m.time >= beforeStart && m.time < bounds[7] {
            if m.time < start { before.add(m, prices); continue }
            last.add(m, prices)
            days[bounds.lastIndex { $0 <= m.time }!] += m.tokens.total
            projects[ProjectName.display(m.project), default: 0] += prices.cost(of: m) ?? 0
        }
        if let top = projects.filter({ $0.value > 0 }).max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) {
            (topProject, topCost) = (top.key, top.value)
        }

        let active = Set(activity.lazy.filter { $0 <= now }.map { calendar.startOfDay(for: $0) })
        guard let first = active.min() else { return }
        lastIsPartial = first > start
        beforeIsPartial = first > beforeStart
        let today = calendar.startOfDay(for: now)
        func previous(_ d: Date) -> Date { calendar.adding(days: -1, to: d) }
        var d = active.contains(today) ? today : previous(today)
        while active.contains(d) {
            streak += 1
            streakIsMinimum = d == first
            d = previous(d)
        }
    }

    /// The moment to read messages from: Monday of the week before last.
    public static func from(now: Date, calendar: Calendar = .current) -> Date {
        calendar.adding(days: -7, to: WeekReport.start(for: now, calendar: calendar))
    }

    public var activeDays: Int { days.count { $0 > 0 } }
    public var busiest: Int? { days.max().flatMap { $0 > 0 ? days.firstIndex(of: $0) : nil } }

    public var comparison: String {
        let b = before.tokens.total, n = last.tokens.total
        if lastIsPartial { return "Records started that week" }
        if b == 0 { return "No usage the week before" }
        if beforeIsPartial { return "The week before is incomplete" }
        return TodayReport.capitalized(TodayReport.comparison(n, b, "the week before (\(Format.tokens(b)))"))
    }

    public var activity: String {
        var s = "Active \(activeDays) of 7 days"
        // A streak of one day says nothing.
        if streak > 1 { s += " · \(streak)\(streakIsMinimum ? "+" : "") days in a row" }
        return s
    }

    /// Nov 23–29 · Nov 30–Dec 6
    public var range: String { HistoryReport.range(start, calendar) }

    /// The choice to open or close it counts only on the day it was made.
    public var dayKey: String {
        let c = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}
