import Foundation

/// Data of the sessions tab: the five-hour sessions of two weeks, by the day they began.
public struct SessionReport: Equatable, Sendable {
    public struct Session: Equatable, Sendable {
        public var start: Date
        public var end: Date
        /// true: the end comes from a limit record; false: estimated from the first message.
        public var confirmed: Bool
        public var summary: Summary
    }

    public struct Day: Equatable, Sendable, Identifiable {
        /// 0 = Monday
        public var id: Int
        public var this: [Session] = []
        public var last: [Session] = []
        public var isFuture: Bool
    }

    public var days: [Day]

    public var thisCount: Int { days.reduce(0) { $0 + $1.this.count } }
    public var lastCount: Int { days.reduce(0) { $0 + $1.last.count } }
    /// Sessions that hit the limit.
    public var thisLimited: Int { days.reduce(0) { $0 + $1.this.count(where: \.confirmed) } }
    public var lastLimited: Int { days.reduce(0) { $0 + $1.last.count(where: \.confirmed) } }

    /// `messages` must start at `Store.sessionAnchor`: sessions are built in a chain,
    /// and starting in the middle would shift their bounds.
    public init(messages: [Message], limits: [LimitEvent], now: Date,
                calendar: Calendar = .current, prices: PriceTable = .builtin) {
        let start = WeekReport.start(for: now, calendar: calendar)
        let bounds = calendar.dayBounds(from: start, count: 14)
        days = (0..<7).map { Day(id: $0, isFuture: bounds[7 + $0] > now) }
        let seen = messages.filter { $0.time <= now }
        for w in UsageWindow.build(seen, limits: limits.filter { $0.at <= now }) {
            guard w.start >= start, let i = bounds.lastIndex(where: { $0 <= w.start }), i < 14 else { continue }
            let s = Session(start: w.start, end: w.end, confirmed: w.confirmed, summary: w.messages.summary(prices))
            if i < 7 { days[i].last.append(s) } else { days[i - 7].this.append(s) }
        }
    }
}
