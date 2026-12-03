import Foundation

/// Kullanıcının bir kez girdiği 5 saatlik yüzde ile o anki pencerenin API karşılığı tutarı: %1 kaç dolar.
/// Plan limiti loglarda yok; oran kullanıcı başına (Pro ile Max 5x arasında ~3 kat fark ölçüldü).
public struct LimitCalibration: Codable, Equatable, Sendable {
    public static let key = "limitCalibration"
    public var perPoint: Double
    public var percent: Int
    public var at: Date

    /// Yüzde tam sayı gelir; %10 altında ±0,5 puan oranı ±%5'ten fazla oynatır. Kart yeniden sorar.
    public var provisional: Bool { percent < 10 }

    /// shortcut: düz oran; loglarda görünmeyen ~1,4 puanlık sabit pay (claude.ai?) ayrılmıyor, çok okumalı uyum gerekirse yükselt.
    public init?(percent: Int, windowCost: Double, at: Date) {
        guard (1...99).contains(percent), windowCost > 0 else { return nil }
        perPoint = windowCost / Double(percent)
        self.percent = percent
        self.at = at
    }

    public static func load(from defaults: UserDefaults) -> LimitCalibration? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(LimitCalibration.self, from: $0) }
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}

/// Açık 5 saatlik pencerenin harcaması ve hızı.
public struct LimitForecast: Equatable, Sendable {
    public struct Warning: Equatable, Sendable {
        public var used: Int
        public var full: Date
        public var reset: Date
    }

    public var now: Date
    public var start: Date
    public var reset: Date
    public var cost: Double
    /// $/sn: son saat, pencere daha gençse başından beri.
    public var rate: Double

    static let sample: TimeInterval = 3600

    /// `messages` `Store.sessionAnchor` ile başlamalı (pencereler zincirleme kurulur). Açık pencere yoksa nil.
    /// shortcut: fiyatı bilinmeyen adımlar (tabloda olmayan model) sayılmaz; tahmin o kadar geç kalır.
    public init?(messages: [Message], limits: [LimitEvent], now: Date, prices: PriceTable = .builtin) {
        let seen = messages.filter { $0.time <= now }
        guard let w = UsageWindow.build(seen, limits: limits.filter { $0.at <= now }).last, w.end > now else { return nil }
        let from = max(w.start, now - Self.sample)
        self.now = now
        start = w.start
        reset = w.end
        cost = w.messages.reduce(0) { $0 + (prices.cost(of: $1) ?? 0) }
        let recent = w.messages.filter { $0.time >= from }.reduce(0) { $0 + (prices.cost(of: $1) ?? 0) }
        // Pencerenin ilk dakikalarında tek adım hızı uçurur: en az 15 dakikaya yayılır.
        rate = recent / max(now.timeIntervalSince(from), 15 * 60)
    }

    public func used(_ c: LimitCalibration) -> Double { cost / c.perPoint }

    /// Bu hızla limit sıfırlanmadan dolacaksa; dolmuşsa yok (Claude Code söyler).
    public func warning(_ c: LimitCalibration) -> Warning? {
        let used = used(c)
        guard used < 100, rate > 0 else { return nil }
        let full = now + (100 - used) * c.perPoint / rate
        guard full < reset else { return nil }
        return Warning(used: Int(used.rounded()), full: full, reset: reset)
    }
}

extension LimitForecast.Warning {
    /// Dönen başlıklar; gövde düz bilgi.
    public static let titles = ["Whoa, slow down bruh.", "Easy there, speed racer.", "Claude needs a breather.",
                                "Pace yourself, champ.", "Bruh. The limit."]

    /// 32 min · 1h 50m
    public var gap: String {
        let m = max(1, Int((reset.timeIntervalSince(full) / 60).rounded()))
        return m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
    }

    public func note(calendar: Calendar = .current) -> String {
        "At this pace you'll hit your 5-hour limit at \(Format.clock(full, calendar: calendar)), \(gap) before it resets. \(used)% used."
    }

    public static let info = Tip("How limit warnings work", """
        Claude Code's logs don't include your limit %, so Tokenglass asks once. It pairs the number from Claude → Settings → Usage \
        with what this window has cost so far, to learn what 1% means for you. Then it warns only when your pace would fill the limit \
        before it resets. Plan changed? Enter it again. Nothing leaves your Mac.
        """)
}
