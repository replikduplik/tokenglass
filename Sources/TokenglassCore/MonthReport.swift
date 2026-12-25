import Foundation

/// The Month tab: every month from the first record to this one, laid out as calendars.
public struct MonthReport: Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        /// `past` can also have zero usage; `unrecorded` is before the first record: no data, not zero.
        public enum State: Equatable, Sendable { case unrecorded, past, today, future }
        /// Day of the month, from 1.
        public var id: Int
        public var state: State
        public var summary = Summary()
        /// By tokens, largest first, all of them.
        public var projects: [TodayReport.Project] = []
        /// By cost, largest first, all of them.
        public var chats: [Chat] = []
    }

    /// Only the part of the chat on that day. Its title is in `titles`: closed months are kept while a title can change.
    public struct Chat: Equatable, Sendable, Identifiable {
        public var id: String
        public var project: String
        /// Time of the chat's first message that day.
        public var start: Date
        public var summary = Summary()
        public static let tip = Tip("Sessions on this day", "Cost and steps on this day only. A session that ran past midnight also counts on the next day.")
    }

    public struct Share: Equatable, Sendable {
        public var name: String
        public var cost: Double
    }

    public struct Month: Equatable, Sendable {
        public var start: Date
        /// November 2026
        public var name: String
        public var isCurrent: Bool
        /// Recording began in this month and doesn't cover the first.
        public var isPartial: Bool
        public var total = Summary()
        /// Empty cells before the 1st (weeks start on Monday).
        public var blanks: Int
        public var days: [Day]
        /// By tokens, largest first, all of them.
        public var projects: [TodayReport.Project] = []
        /// By cost, largest first; a model without priced usage isn't listed.
        public var models: [Share] = []
        public var answer = ""

        /// The day selected by itself on the wide page: today in this month, the busiest day in a closed one.
        public var defaultDay: Int {
            if let t = days.first(where: { $0.state == .today }) { return t.id }
            let top = peak
            return top == 0 ? 1 : days.first { $0.summary.tokens.total == top }!.id
        }

        /// 1.5B tokens in November
        public var headline: String {
            let month = name.prefix { $0 != " " }
            return total.tokens.total == 0 ? "No usage in \(month)" : "\(Format.tokens(total.tokens.total)) tokens in \(month)"
        }

        /// Saturday, Nov 7
        public func title(of d: Day) -> String {
            let week = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
            return "\(week[(blanks + d.id - 1) % 7]), \(MonthReport.names[MonthReport.index(name)].prefix(3)) \(d.id)"
        }

        public var peak: Int { days.map(\.summary.tokens.total).max() ?? 0 }

        /// Brightness of a cell, 0–1. A square root: on a linear scale one busy day would darken the whole month.
        public func level(_ d: Day) -> Double {
            peak == 0 ? 0 : (Double(d.summary.tokens.total) / Double(peak)).squareRoot()
        }

        /// Opus 90% · Fable 7% · Sonnet 3% of cost. A share that doesn't round to 1 percent is left out.
        public var modelLine: String? {
            let shown = models.filter { $0.cost / total.cost >= 0.005 }
            guard !shown.isEmpty else { return nil }
            return shown.map { "\($0.name) \(TodayReport.share($0.cost, of: total.cost))" }.joined(separator: " · ") + " of cost"
        }

        public func tip(for d: Day) -> Tip {
            let date = "\(MonthReport.names[MonthReport.index(name)].prefix(3)) \(d.id)"
            switch d.state {
            case .unrecorded: return Tip(date, "Before your first record.")
            case .future: return Tip(date, "Not yet.")
            case .past, .today:
                let s = d.summary
                if s.tokens.total == 0 { return Tip(date, "No usage.") }
                return Tip("\(date): \(Format.tokens(s.tokens.total)) · \(Format.dollars(s.cost))",
                           "\(Format.count(s.messages, "step")), \(TodayReport.share(Double(s.tokens.total), of: Double(total.tokens.total))) of the month's tokens.")
            }
        }

        public func tip(for p: TodayReport.Project) -> Tip {
            let t = "\(TodayReport.share(Double(p.summary.tokens.total), of: Double(total.tokens.total))) of the month's tokens"
            return Tip(p.name, total.cost > 0 ? "\(t), \(TodayReport.share(p.summary.cost, of: total.cost)) of its cost." : t + ".")
        }
    }

    /// Oldest to newest; the last one is this month.
    public var months: [Month]
    /// For a comparison with the subscription's list price; nil if unknown.
    public var plan: Plan?
    public var titles: [String: String]

    /// Names on the wheel: This month · November · Nov 2025.
    public var wheelNames: [String] {
        let year = months.last?.name.suffix(4)
        return months.map { m in
            m.isCurrent ? "This month" : m.name.suffix(4) == year ? String(m.name.dropLast(5)) : "\(m.name.prefix(3)) \(m.name.suffix(4))"
        }
    }

    static let names = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    static func index(_ name: String) -> Int { names.firstIndex { name.hasPrefix($0) } ?? 0 }

    /// `messages` at least from `from(now:closed:)`, in order of time.
    public init(closed: [Month], messages: [Message], first: Date, now: Date,
                titles: [String: String] = [:], calendar: Calendar = .current, prices: PriceTable = .builtin) {
        self.titles = titles
        let start = Self.start(of: now, calendar: calendar)
        var m = Self.month(start, messages, first: first, now: now, calendar: calendar, prices: prices)
        m.isCurrent = true
        let previous = closed.last
        var before = 0
        if let previous {
            // The same day and time in the previous month; all of it if that month is shorter.
            let same = calendar.adding(months: 1, to: calendar.adding(months: -1, to: now)) == now
            let end = same ? calendar.adding(months: -1, to: now) : start
            before = messages.lazy.filter { $0.time >= previous.start && $0.time < start && $0.time <= end }.reduce(0) { $0 + $1.tokens.total }
        }
        m.answer = Self.answer(m, previous, before: before, calendar)
        months = closed + [m]
    }

    /// Empty months aren't skipped.
    public static func closedMonths(messages: [Message], first: Date, now: Date, calendar: Calendar = .current,
                                    prices: PriceTable = .builtin) -> [Month] {
        let current = start(of: now, calendar: calendar)
        var out: [Month] = []
        var at = start(of: first, calendar: calendar)
        var rest = messages[...]
        while at < current {
            let end = calendar.adding(months: 1, to: at)
            let own = rest.prefix { $0.time < end }
            rest = rest.dropFirst(own.count)
            var m = month(at, Array(own), first: first, now: now, calendar: calendar, prices: prices)
            m.answer = answer(m, out.last, before: out.last?.total.tokens.total ?? 0, calendar)
            out.append(m)
            at = end
        }
        return out
    }

    public static func start(of date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(from: calendar.dateComponents([.era, .year, .month], from: date))!
    }

    /// The earliest moment to read for this month: the start of the previous month if there is a comparison, otherwise of this one.
    public static func from(now: Date, closed: [Month], calendar: Calendar = .current) -> Date {
        let s = start(of: now, calendar: calendar)
        guard let p = closed.last, !p.isPartial, p.total.tokens.total > 0 else { return s }
        return p.start
    }

    private static func month(_ start: Date, _ messages: [Message], first: Date, now: Date, calendar: Calendar, prices: PriceTable) -> Month {
        let c = calendar.dateComponents([.year, .month], from: start)
        let firstDay = calendar.startOfDay(for: first), today = calendar.startOfDay(for: now)
        let count = calendar.range(of: .day, in: .month, for: start)!.count
        let bounds = calendar.dayBounds(from: start, count: count)
        var m = Month(start: start, name: "\(names[c.month! - 1]) \(c.year!)", isCurrent: false, isPartial: firstDay > start,
                      blanks: (calendar.component(.weekday, from: start) + 5) % 7,
                      days: (0..<count).map { i in
                          Day(id: i + 1, state: bounds[i] > today ? .future : bounds[i] == today ? .today
                              : bounds[i] < firstDay ? .unrecorded : .past)
                      })
        var projects: [String: Summary] = [:], models: [String: Double] = [:]
        var dayProjects = Array(repeating: [String: Summary](), count: count), dayChats = Array(repeating: [String: Chat](), count: count)
        var day = 0
        for x in messages where x.time >= start && x.time < bounds[count] && x.time <= now {
            while x.time >= bounds[day + 1] { day += 1 }
            m.days[day].summary.add(x, prices)
            m.total.add(x, prices)
            let project = ProjectName.display(x.project)
            projects[project, default: Summary()].add(x, prices)
            dayProjects[day][project, default: Summary()].add(x, prices)
            dayChats[day][x.chatID, default: Chat(id: x.chatID, project: project, start: x.time)].summary.add(x, prices)
            models[family(x.model), default: 0] += prices.cost(of: x) ?? 0
        }
        m.projects = sorted(projects)
        for i in 0..<count {
            m.days[i].projects = sorted(dayProjects[i])
            m.days[i].chats = dayChats[i].values.sorted { ($1.summary.cost, $0.id) < ($0.summary.cost, $1.id) }
        }
        m.models = models.filter { $0.value > 0 }.map { Share(name: $0.key, cost: $0.value) }
            .sorted { ($1.cost, $0.name) < ($0.cost, $1.name) }
        return m
    }

    private static func sorted(_ projects: [String: Summary]) -> [TodayReport.Project] {
        projects.map { TodayReport.Project(name: $0.key, summary: $0.value) }
            .sorted { ($1.summary.tokens.total, $0.name) < ($0.summary.tokens.total, $1.name) }
    }

    static func family(_ model: String) -> String {
        for f in ["opus", "fable", "sonnet", "haiku", "astra", "sol", "terra", "luna"] where model.contains(f) { return f.capitalized }
        return model
    }

    /// Compares only if both months were recorded from the start; no percentage and no end-of-month estimate.
    private static func answer(_ m: Month, _ previous: Month?, before: Int, _ calendar: Calendar) -> String {
        if m.isPartial, let d = m.days.first(where: { $0.state != .unrecorded }) {
            return "Records started \(names[index(m.name)].prefix(3)) \(d.id)"
        }
        guard let previous else { return "First recorded month" }
        let name = m.isCurrent ? "last month" : "the month before"
        if m.total.tokens.total == 0, previous.total.tokens.total == 0 { return "No usage in these two months" }
        if previous.isPartial { return m.isCurrent ? "Last month is incomplete" : "The month before is incomplete" }
        if previous.total.tokens.total == 0 { return m.isCurrent ? "No usage last month" : "No usage the month before" }
        let n = m.total.tokens.total - before
        if n == 0 { return m.isCurrent ? "Same as last month by now" : "Same as the month before" }
        let a = Format.tokens(abs(n))
        return m.isCurrent ? "\(a) \(n < 0 ? "behind" : "ahead of") \(name) by now" : "\(a) \(n < 0 ? "less" : "more") than \(name)"
    }
}
