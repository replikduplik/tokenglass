import Foundation

/// Haftalar tekerleği: ilk kayıttan bu haftaya bütün haftalar, her biri bir öncekiyle yarışır.
public struct HistoryReport: Equatable, Sendable {
    public struct Week: Equatable, Sendable {
        /// Pazartesi 00:00.
        public var start: Date
        /// Nov 16–22 · Nov 30–Dec 6 · This week
        public var name: String
        public var isCurrent: Bool
        /// Kayıt bu hafta başlamış ve pazartesiyi kapsamıyor.
        public var isPartial: Bool
        public var race: RaceReport

        /// Kapanmış haftada en yoğun gün, bu haftada bugün.
        public var defaultDay: Int {
            if isCurrent { return race.days.firstIndex { $0.state == .today } ?? 0 }
            let top = race.days.map(\.this.tokens.total).max() ?? 0
            return race.days.firstIndex { $0.this.tokens.total == top } ?? 0
        }
    }

    /// Eskiden yeniye; sonuncusu bu hafta.
    public var weeks: [Week]

    public init(closed: [Week], messages: [Message], first: Date, now: Date, calendar: Calendar = .current, prices: PriceTable = .builtin) {
        let monday = Self.monday(of: now, calendar: calendar)
        weeks = closed + [Week(start: monday, name: "This week", isCurrent: true,
                               isPartial: calendar.startOfDay(for: first) > monday,
                               race: RaceReport(messages: messages, now: now, calendar: calendar, prices: prices))]
    }

    /// Boş haftalar atlanmaz. `messages` zaman sırasıyla olmalı.
    public static func closedWeeks(messages: [Message], first: Date, now: Date, calendar: Calendar = .current,
                                   prices: PriceTable = .builtin) -> [Week] {
        let current = monday(of: now, calendar: calendar)
        var out: [Week] = []
        var start = monday(of: first, calendar: calendar)
        var before: ArraySlice<Message> = [], rest = messages[...]
        while start < current {
            let end = calendar.date(byAdding: .day, value: 7, to: start)!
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
        calendar.date(byAdding: .day, value: 7, to: WeekReport.start(for: date, calendar: calendar))!
    }

    /// Manşetteki fark bir sayı mı, yoksa kıyas anlamsız mı?
    public func isComparable(_ i: Int) -> Bool {
        i > 0 && !weeks[i - 1].isPartial && weeks[i - 1].race.this.tokens.total > 0
    }

    /// `lead`: tekerlek dönerken iki haftanın arasındaki değer; nil = haftanın kendisi.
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

    /// Week panelinin kıyası: yarışın manşeti. Yüzde yazılmaz; hafta başında küçük dayanakla patlıyor.
    public var weekAnswer: String {
        let i = weeks.count - 1, w = weeks[i].race
        // Geçen hafta bu ana kadar boşsa "by now" farkı bu haftanın kendisidir; yine doğru.
        return headline(i) + (isComparable(i) && w.lead != 0 ? " by now" : "")
    }

    static func range(_ start: Date, _ calendar: Calendar) -> String {
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let a = calendar.dateComponents([.month, .day], from: start)
        let b = calendar.dateComponents([.month, .day], from: calendar.date(byAdding: .day, value: 6, to: start)!)
        return "\(months[a.month! - 1]) \(a.day!)–\(a.month == b.month ? "" : months[b.month! - 1] + " ")\(b.day!)"
    }
}
