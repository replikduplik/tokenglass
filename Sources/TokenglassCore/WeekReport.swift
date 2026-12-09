import Foundation

/// Hafta sekmesinin verisi: pazartesiden bugüne bu hafta, yanında geçen haftanın tamamı.
public struct WeekReport: Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        /// 0 = pazartesi
        public var id: Int
        public var this = Summary()
        public var last = Summary()
        /// Bu haftanın henüz gelmemiş günü: sıfır kullanım değil, veri yok.
        public var isFuture: Bool
    }

    public var this = Summary()
    public var last = Summary()
    public var days: [Day]
    /// Bu haftanın makine payları; tek makineyse boş.
    public var machines: [MachinePart] = []

    /// `messages` en az `start(for:)` anından itibaren olmalı; fazlası ayıklanır.
    public init(messages: [Message], now: Date, calendar: Calendar = .current, prices: PriceTable = .builtin) {
        // Hafta, sistem ayarından bağımsız pazartesi başlar. Sınırlar takvimle: gün hep 24 saat değil.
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

    /// Geçen haftanın pazartesi 00:00'ı.
    public static func start(for now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let sinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        return calendar.startOfDay(adding: -sinceMonday - 7, to: today)
    }

    public var peak: Int { days.map { max($0.this.tokens.total, $0.last.tokens.total) }.max() ?? 0 }
}

extension TokenCounts {
    /// Yeni iş: okudu + yazdı (hatırlama hariç).
    public var fresh: Int { read + wrote }
}

extension Calendar {
    /// Gün ya da ay eklemek pratikte boş dönmez; force unwrap yalnız burada.
    func adding(days: Int, to date: Date) -> Date { self.date(byAdding: .day, value: days, to: date)! }

    /// Gün başından gün sayar. Gün 01:00'de başlıyorsa (saat gece yarısı ileri alınmış) saat taşınmaz.
    func startOfDay(adding days: Int, to date: Date) -> Date { startOfDay(for: adding(days: days, to: date)) }

    func adding(months: Int, to date: Date) -> Date { self.date(byAdding: .month, value: months, to: date)! }

    /// `start`'tan itibaren `count + 1` gün başı; son eleman aralığın kapanışıdır.
    func dayBounds(from start: Date, count: Int) -> [Date] { (0...count).map { adding(days: $0, to: start) } }
}
