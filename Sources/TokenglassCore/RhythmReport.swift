import Foundation

/// Rhythm: bu hafta Claude **ne zaman** kullanıldı. Token büyüklüğü sonuca karışmaz.
public struct RhythmReport: Equatable, Sendable {
    public struct Week: Equatable, Sendable {
        /// [gün][saat]: o saatin kaç çeyreğinde kullanım var (0–4). Gün 0 = pazartesi, saat mesajın yerel saati.
        public var quarters = [[Int]](repeating: [Int](repeating: 0, count: 24), count: 7)
        /// Saate göre token; yalnızca ayrıntı yazısında.
        public var tokens = [Int](repeating: 0, count: 24)

        /// Saat başına kullanım olan gün.
        public var days: [Int] { (0..<24).map { h in quarters.count { $0[h] > 0 } } }
        /// Kullanım olan saat kutuları.
        public var slots: Int { quarters.reduce(0) { $0 + $1.count { $0 > 0 } } }

        /// En az `minDays` günde kullanılan bitişik saatler; üst sınır hariç.
        public var blocks: [Range<Int>] {
            var out: [Range<Int>] = []
            for (h, n) in days.enumerated() where n >= RhythmReport.minDays {
                if let l = out.last, l.upperBound == h { out[out.count - 1] = l.lowerBound..<(h + 1) } else { out.append(h..<(h + 1)) }
            }
            return out
        }

        /// 9–13 and 20–22. Bloklar kullanımın yarısını kapsamıyorsa ya da üçten çoksa belli bir saat yoktur: nil.
        public var usual: String? {
            let b = blocks, d = days
            let covered = b.reduce(0) { $0 + d[$1].reduce(0, +) }
            guard !b.isEmpty, b.count <= 3, covered * 2 >= slots else { return nil }
            let names = b.map { "\($0.lowerBound)–\($0.upperBound)" }
            return names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last!
        }
    }

    public static let minDays = 3

    public var this = Week()
    /// Geçen haftanın tamamı.
    public var last = Week()
    /// Bugün; 0 = pazartesi.
    public var today: Int
    /// Şu ana kadar başlayan saat kutuları.
    public var elapsedSlots: Int
    public var windows: Int
    public var lastWindows: Int
    public var limited: Int
    public var lastLimited: Int

    public init(sessions: SessionReport, messages: [Message], now: Date, calendar: Calendar = .current) {
        let start = WeekReport.start(for: now, calendar: calendar)
        let bounds = (0...14).map { calendar.date(byAdding: .day, value: $0, to: start)! }
        today = (calendar.component(.weekday, from: now) + 5) % 7
        elapsedSlots = today * 24 + calendar.component(.hour, from: now) + 1
        (windows, lastWindows) = (sessions.thisCount, sessions.lastCount)
        (limited, lastLimited) = (sessions.thisLimited, sessions.lastLimited)
        var seen = Set<Int>()
        for m in messages where m.time >= start && m.time <= now {
            guard let d = bounds.lastIndex(where: { $0 <= m.time }), d < 14 else { continue }
            let c = calendar.dateComponents([.hour, .minute], from: m.time), h = c.hour!
            let new = seen.insert(d * 96 + h * 4 + c.minute! / 15).inserted
            if d < 7 {
                last.tokens[h] += m.tokens.total
                if new { last.quarters[d][h] += 1 }
            } else {
                this.tokens[h] += m.tokens.total
                if new { this.quarters[d - 7][h] += 1 }
            }
        }
    }

    /// Üç gün dolmadan bu haftadan alışkanlık çıkmaz; o zamana kadar geçen hafta söylenir.
    public var headline: String {
        if let u = this.usual { return "Mostly \(u)" }
        if today < Self.minDays {
            guard last.slots > 0 else { return this.slots == 0 ? "No usage yet this week" : "Too early to tell" }
            return last.usual.map { "Last week: mostly \($0)" } ?? "Last week: no set hours"
        }
        return this.slots == 0 ? "No usage yet this week" : "No set hours"
    }

    public var subtitle: String {
        "Used in \(this.slots) of \(elapsedSlots) hour slots so far, " + (last.slots == 0 ? "none last week." : "\(last.slots) of 168 last week.")
    }

    public var windowText: String {
        var s = "\(Format.count(windows, "five-hour window")) (estimated), \(lastWindows) last week."
        switch (limited, lastLimited) {
        case (0, 0): s += " No rate limits hit."
        case (let a, 0): s += " Rate limited \(Format.count(a, "time")) this week."
        case (0, let b): s += " Rate limited \(Format.count(b, "time")) last week."
        case (let a, let b): s += " Rate limited \(Format.count(a, "time")) this week, \(b) last week."
        }
        return s
    }

    public func hourText(_ h: Int) -> String {
        let n = this.days[h], l = last.days[h], so = today < 6 ? " so far" : ""
        let this = n == 0 ? "no usage this week" : "\(n) of \(Format.count(today + 1, "day"))\(so), \(Format.tokens(self.this.tokens[h])) token\(self.this.tokens[h] == 1 ? "" : "s")"
        let before = l == 0 ? "None last week." : "Last week \(Format.count(l, "day")), \(Format.tokens(last.tokens[h]))."
        return String(format: "%02d:00–%02d:00: ", h, (h + 1) % 24) + this + ". " + before
    }

    /// En çok günde kullanılan ilk saat; bu hafta boşsa nil.
    public var topHour: Int? {
        let d = this.days
        guard let top = d.max(), top > 0 else { return nil }
        return d.firstIndex(of: top)
    }
}
