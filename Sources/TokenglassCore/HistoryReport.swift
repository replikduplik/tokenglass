import Foundation

/// The wheel of weeks: every week from the first record to this one, each racing the one before it.
public struct HistoryReport: Equatable, Sendable {
    public struct Week: Equatable, Sendable {
        /// Monday 00:00.
        public var start: Date
        /// Nov 16–22 · Nov 30–Dec 6 · This week
        public var name: String
        public var isCurrent: Bool
        /// Recording began in this week and doesn't cover its Monday.
        public var isPartial: Bool
        public var race: RaceReport

        /// The busiest day in a closed week, today in this week.
        public var defaultDay: Int {
            if isCurrent { return race.days.firstIndex { $0.state == .today } ?? 0 }
            let top = race.days.map(\.this.tokens.total).max() ?? 0
            return race.days.firstIndex { $0.this.tokens.total == top } ?? 0
        }
    }

    /// Oldest to newest; the last one is this week.
    public var weeks: [Week]

    public init(closed: [Week], messages: [Message], first: Date, now: Date, calendar: Calendar = .current, prices: PriceTable = .builtin) {
        let monday = Self.monday(of: now, calendar: calendar)
        weeks = closed + [Week(start: monday, name: "This week", isCurrent: true,
                               isPartial: calendar.startOfDay(for: first) > monday,
                               race: RaceReport(messages: messages, now: now, calendar: calendar, prices: prices))]
    }

    /// Empty weeks aren't skipped. `messages` must be in order of time.
    public static func closedWeeks(messages: [Message], first: Date, now: Date, calendar: Calendar = .current,
                                   prices: PriceTable = .builtin) -> [Week] {
        let current = monday(of: now, calendar: calendar)
        var out: [Week] = []
        var start = monday(of: first, calendar: calendar)
        var before: ArraySlice<Message> = [], rest = messages[...]
        while start < current {
            let end = calendar.adding(days: 7, to: start)
            let own = rest.prefix { $0.time < end }
            rest = rest.dropFirst(own.count)
            out.append(Week(start: start, name: range(start, calendar), isCurrent: false,
                            isPartial: calendar.startOfDay(for: first) > start,
                            race: RaceReport(messages: Array(before) + own, now: end, week: start, calendar: calendar, prices: prices)))
            before = own
            start = end
        }
        return out
    }

    public static func monday(of date: Date, calendar: Calendar = .current) -> Date {
        calendar.adding(days: 7, to: WeekReport.start(for: date, calendar: calendar))
    }

    /// Is the difference in the headline a number, or does comparing make no sense?
    public func isComparable(_ i: Int) -> Bool {
        i > 0 && !weeks[i - 1].isPartial && weeks[i - 1].race.this.tokens.total > 0
    }

    /// `lead`: the value between two weeks while the wheel turns; nil = the week's own.
    public func headline(_ i: Int, lead: Int? = nil) -> String {
        let w = weeks[i], before = i > 0 ? weeks[i - 1] : nil
        guard let before else {
            let that = w.isCurrent ? "this week" : "that week"
            if w.race.this.tokens.total == 0 { return "No usage \(that)" }
            return w.isPartial ? "Records started \(that)" : "First recorded week"
        }
        let previous = w.isCurrent ? "last week" : "the week before"
        if w.race.this.tokens.total == 0, before.race.this.tokens.total == 0 { return "No usage in these two weeks" }
        if before.isPartial { return w.isCurrent ? "Last week is incomplete" : "The week before is incomplete" }
        if before.race.this.tokens.total == 0 { return w.isCurrent ? "No one was running last week" : "No usage the week before" }
        let n = lead ?? w.race.lead
        if n == 0 { return w.isCurrent ? "Neck and neck with last week" : "Same as the week before" }
        let a = Format.tokens(abs(n))
        return w.isCurrent ? "\(a) \(n < 0 ? "behind" : "ahead of") \(previous)" : "\(a) \(n < 0 ? "less" : "more") than \(previous)"
    }

    /// The Week panel's comparison: the race's headline. No percentage; early in the week the small base makes it explode.
    public var weekAnswer: String {
        let i = weeks.count - 1, w = weeks[i].race
        // If last week was empty up to this moment, the "by now" difference is this week itself; still right.
        return headline(i) + (isComparable(i) && w.lead != 0 ? " by now" : "")
    }

    /// Nov 23–29 · Nov 30–Dec 6
    static func range(_ start: Date, _ calendar: Calendar) -> String {
        let a = calendar.dateComponents([.month, .day], from: start)
        let b = calendar.dateComponents([.month, .day], from: calendar.adding(days: 6, to: start))
        return "\(monthNames[a.month! - 1]) \(a.day!)–\(a.month == b.month ? "" : monthNames[b.month! - 1] + " ")\(b.day!)"
    }
}
