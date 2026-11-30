import Foundation

/// Yarış sayfası: iki haftanın birikimli çizgisi ve gün ayrıntıları.
public struct RaceReport: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        /// Pazartesi 00:00'dan beri gün (0–7).
        public var day: Double
        public var tokens: Int
    }

    public struct Day: Equatable, Sendable, Identifiable {
        public enum State: Equatable, Sendable { case past, today, future }
        /// 0 = pazartesi
        public var id: Int
        public var state: State
        public var this = Summary()
        public var last = Summary()
        public var chats = 0
        /// Bu haftanın o günü, tutara göre büyükten küçüğe.
        public var projects: [(name: String, cost: Double)] = []

        public static func == (a: Day, b: Day) -> Bool {
            a.id == b.id && a.state == b.state && a.this == b.this && a.last == b.last && a.chats == b.chats
                && a.projects.elementsEqual(b.projects) { $0 == $1 }
        }
    }

    /// Günde 4 nokta (6 saatte bir).
    public static let perDay = 4

    public var now: Date
    /// Geçen haftanın tamamı.
    public var lastLine: [Point] = []
    /// Bu hafta, şu ana kadar; son nokta tam şu an.
    public var thisLine: [Point] = []
    public var this = Summary()
    public var last = Summary()
    /// Geçen haftanın tam bu anına kadarki toplamı. Yarış bununla yapılır.
    public var lastSoFar = 0
    public var days: [Day]

    /// Artı: geçen haftanın önünde.
    public var lead: Int { this.tokens.total - lastSoFar }

    /// `week`: yarışan haftanın pazartesisi; nil = `now` anındaki hafta. Bitmiş hafta bütünüyle, öncekinin tamamıyla yarışır.
    public init(messages: [Message], now: Date, week: Date? = nil, calendar: Calendar = .current, prices: PriceTable = .builtin) {
        self.now = now
        let start = week.map { calendar.date(byAdding: .day, value: -7, to: $0)! } ?? WeekReport.start(for: now, calendar: calendar)
        let bounds = (0...14).map { calendar.date(byAdding: .day, value: $0, to: start)! }
        /// Takvim gününe göre konum: saat değişen günde bile her gün 1 birim.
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

    /// Eksen çizgileri: 0'dan başlayan, en çok 5 yuvarlak değer.
    public static func ticks(upTo top: Int) -> [Int] {
        guard top > 0 else { return [0] }
        var step = 1
        while true {
            for m in [1, 2, 5] where top / (step * m) < 5 { return Array(stride(from: 0, through: top, by: step * m)) }
            step *= 10
        }
    }
}
