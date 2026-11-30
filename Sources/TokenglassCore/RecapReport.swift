import Foundation

/// Kapanan haftanın özeti: geçen haftanın tamamı, önceki haftanın tamamıyla.
public struct RecapReport: Equatable, Sendable {
    public var now: Date
    /// Geçen haftanın pazartesi ve pazar 00:00'ı.
    public var start: Date
    public var end: Date
    public var last = Summary()
    public var before = Summary()
    /// Pazartesiden pazara token.
    public var days = [Int](repeating: 0, count: 7)
    /// Tutara göre ilk proje; fiyatlı kullanım yoksa nil.
    public var topProject: String?
    public var topCost = 0.0
    /// Bugün (bugün boşsa dün) biten aralıksız aktif gün sayısı.
    public var streak = 0
    /// Zincir ilk kayda dayanıyor: gerçek sayı daha büyük olabilir.
    public var streakIsMinimum = false
    /// Bugün haftanın ilk günü: kart kendiliğinden açık gelir.
    public var isMonday: Bool
    /// Kayıt geçen hafta (ya da önceki hafta) başlamış: o hafta eksik.
    public var lastIsPartial = false
    public var beforeIsPartial = false

    private let calendar: Calendar

    /// `messages` en az `from(now:)` anından; `activity` her aktif anı temsil eden zamanlar, en eskiden.
    public init(messages: [Message], activity: [Date], now: Date, calendar: Calendar = .current, prices: PriceTable = .builtin) {
        self.now = now
        self.calendar = calendar
        let start = WeekReport.start(for: now, calendar: calendar)
        self.start = start
        end = calendar.date(byAdding: .day, value: 6, to: start)!
        isMonday = calendar.component(.weekday, from: now) == 2
        let beforeStart = calendar.date(byAdding: .day, value: -7, to: start)!
        let bounds = (0...7).map { calendar.date(byAdding: .day, value: $0, to: start)! }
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
        func previous(_ d: Date) -> Date { calendar.date(byAdding: .day, value: -1, to: d)! }
        var d = active.contains(today) ? today : previous(today)
        while active.contains(d) {
            streak += 1
            streakIsMinimum = d == first
            d = previous(d)
        }
    }

    /// Mesajların okunacağı an: önceki haftanın pazartesisi.
    public static func from(now: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: -7, to: WeekReport.start(for: now, calendar: calendar))!
    }

    public var activeDays: Int { days.count { $0 > 0 } }
    public var busiest: Int? { days.max().flatMap { $0 > 0 ? days.firstIndex(of: $0) : nil } }

    public var comparison: String {
        let b = before.tokens.total, n = last.tokens.total
        if lastIsPartial { return "Records started that week" }
        if b == 0 { return "No usage the week before" }
        if beforeIsPartial { return "The week before is incomplete" }
        let ratio = Double(n) / Double(b), p = min(99, Int((abs(1 - ratio) * 100).rounded()))
        let base = "the week before (\(Format.tokens(b)))"
        if ratio >= 1.995 { return (ratio < 10 ? String(format: "%.1f", ratio) : "\(Int(ratio.rounded()))") + "× \(base)" }
        return p == 0 ? "Same as \(base)" : "\(p)% \(ratio < 1 ? "below" : "above") \(base)"
    }

    public var activity: String {
        var s = "Active \(activeDays) of 7 days"
        // Tek günlük zincir bilgi taşımaz.
        if streak > 1 { s += " · \(streak)\(streakIsMinimum ? "+" : "") days in a row" }
        return s
    }

    /// Nov 23–29 · Nov 30–Dec 6
    public var range: String {
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let a = calendar.dateComponents([.month, .day], from: start), b = calendar.dateComponents([.month, .day], from: end)
        return "\(months[a.month! - 1]) \(a.day!)–\(a.month == b.month ? "" : months[b.month! - 1] + " ")\(b.day!)"
    }

    /// Açık/kapalı seçimi yalnız yapıldığı gün geçerli.
    public var dayKey: String {
        let c = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}
