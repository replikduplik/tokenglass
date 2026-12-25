import Foundation

/// Data of the Week tab: this week from Monday to today, beside all of last week.
public struct WeekReport: Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        /// 0 = Monday
        public var id: Int
        public var this = Summary()
        public var last = Summary()
        /// A day of this week that hasn't come yet: no data, not zero usage.
        public var isFuture: Bool
    }

    public var this = Summary()
    public var last = Summary()
    public var days: [Day]
    /// This week's shares per computer; empty if there is only one.
    public var machines: [MachinePart] = []

    /// `messages` must go back at least to `start(for:)`; the rest is filtered out.
    public init(messages: [Message], now: Date, calendar: Calendar = .current, prices: PriceTable = .builtin) {
        // Weeks start on Monday whatever the system setting. Bounds come from the calendar: a day isn't always 24 hours.
        let start = Self.start(for: now, calendar: calendar)
        let bounds = calendar.dayBounds(from: start, count: 14)
        days = (0..<7).map { Day(id: $0, isFuture: bounds[7 + $0] > now) }
        machines = messages.filter { $0.time >= bounds[7] && $0.time <= now }.machineParts(prices)
        for m in messages where m.time >= start && m.time <= now {
            guard let i = bounds.lastIndex(where: { $0 <= m.time }), i < 14 else { continue }
            if i < 7 {
                days[i].last.add(m, prices)
                last.add(m, prices)
            } else {
                days[i - 7].this.add(m, prices)
                this.add(m, prices)
            }
        }
    }

    /// Last week's Monday at 00:00.
    public static func start(for now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let sinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        return calendar.startOfDay(adding: -sinceMonday - 7, to: today)
    }

    public var peak: Int { days.map { max($0.this.tokens.total, $0.last.tokens.total) }.max() ?? 0 }
}

extension TokenCounts {
    /// New work: read + wrote (without remembered).
    public var fresh: Int { read + wrote }
}

extension Calendar {
    /// Adding days or months never returns nil in practice; this is the only place with a force unwrap.
    func adding(days: Int, to date: Date) -> Date { self.date(byAdding: .day, value: days, to: date)! }

    /// Counts days from the start of a day. If the day starts at 01:00 (clocks moved ahead at midnight), that hour isn't carried over.
    func startOfDay(adding days: Int, to date: Date) -> Date { startOfDay(for: adding(days: days, to: date)) }

    func adding(months: Int, to date: Date) -> Date { self.date(byAdding: .month, value: months, to: date)! }

    /// `count + 1` starts of days from `start` on; the last one closes the range.
    func dayBounds(from start: Date, count: Int) -> [Date] { (0...count).map { adding(days: $0, to: start) } }
}
