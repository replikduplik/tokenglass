import Foundation

/// The five-hour percentage the user entered once and the API-equivalent cost of the window at that moment: how many dollars 1% is.
/// The plan's limit isn't in the logs; the ratio is per user (a ~3× difference was measured between Pro and Max 5x).
public struct LimitCalibration: Codable, Equatable, Sendable {
    public static let key = "limitCalibration"
    public var perPoint: Double
    public var percent: Int
    public var at: Date

    /// The percentage is a whole number; below 10%, ±0.5 points move the ratio by more than ±5%. The card asks again.
    public var provisional: Bool { percent < 10 }

    /// shortcut: a plain ratio; a constant share of ~1.4 points that isn't in the logs (claude.ai?) isn't separated, upgrade to a fit over several readings if needed.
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

/// The reset time the user entered from Claude → Settings → Usage. Usage that isn't in the logs (claude.ai, another device)
/// shifts the server's window; like a limit event, this record lines up the current window with the server's, and later ones chain from it.
extension LimitEvent {
    public static let userKey = "limitReset"

    /// "11:10 PM", "11:10p", "23:10", "11:10" (AM or PM, whichever is within the next five hours). nil if the time is more than five hours away.
    public init?(reset text: String, now: Date, calendar: Calendar = .current) {
        let t = text.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ".", with: "")
        guard let m = t.wholeMatch(of: /(\d{1,2})(?::(\d{2}))?(?:(a|p)m?)?/), let h = Int(m.1) else { return nil }
        let minute = m.2.flatMap { Int($0) } ?? 0
        let hours: [Int]
        switch m.3 {
        case "a"?: hours = (1...12).contains(h) ? [h % 12] : []
        case "p"?: hours = (1...12).contains(h) ? [h % 12 + 12] : []
        default: hours = h > 23 ? [] : h > 12 || h == 0 ? [h] : [h % 12, h % 12 + 12]
        }
        guard minute < 60, let reset = hours.compactMap({
            calendar.nextDate(after: now, matching: DateComponents(hour: $0, minute: minute), matchingPolicy: .nextTime)
        }).filter({ $0 <= now + UsageWindow.length }).min() else { return nil }
        self.init(at: now, resetsAt: reset)
    }

    /// Formats while typing: digits become a time (1220 → 12:20), and an a or p after them becomes AM or PM; the user types the rest.
    /// The colon isn't typed by hand; after a deletion the digits are lined up again (122 → 1:22).
    public static func formatReset(_ text: String) -> String {
        let digits = String(text.filter(\.isNumber).prefix(4))
        let time = digits.count > 2 ? "\(digits.dropLast(2)):\(digits.suffix(2))" : digits
        let letters = text.uppercased().filter { "APM".contains($0) }
        guard !digits.isEmpty, let half = letters.first(where: { $0 != "M" }) else { return time }
        return "\(time) \(half)" + (letters.drop { $0 != half }.dropFirst().contains("M") ? "M" : "")
    }

    public static func load(from defaults: UserDefaults) -> LimitEvent? {
        defaults.data(forKey: userKey).flatMap { try? JSONDecoder().decode(LimitEvent.self, from: $0) }
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.userKey)
    }
}

/// Spending and pace of the open five-hour window.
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
    /// $/s: over the last hour, or since the start if the window is younger.
    public var rate: Double

    static let sample: TimeInterval = 3600

    /// `messages` must start at `Store.sessionAnchor` (windows are built in a chain). nil if no window is open.
    /// shortcut: steps with an unknown price (a model not in the table) aren't counted; the estimate is late by that much.
    public init?(messages: [Message], limits: [LimitEvent], now: Date, prices: PriceTable = .builtin) {
        let seen = messages.filter { $0.time <= now }
        guard let w = UsageWindow.build(seen, limits: limits.filter { $0.at <= now }).last, w.end > now else { return nil }
        let from = max(w.start, now - Self.sample)
        self.now = now
        start = w.start
        reset = w.end
        cost = w.messages.reduce(0) { $0 + (prices.cost(of: $1) ?? 0) }
        let recent = w.messages.filter { $0.time >= from }.reduce(0) { $0 + (prices.cost(of: $1) ?? 0) }
        // In a window's first minutes a single step sends the pace through the roof: spread it over at least 15 minutes.
        rate = recent / max(now.timeIntervalSince(from), 15 * 60)
    }

    public func used(_ c: LimitCalibration) -> Double { cost / c.perPoint }

    /// If the limit fills up before the reset at this pace; none once it is full (Claude Code says so).
    public func warning(_ c: LimitCalibration) -> Warning? {
        let used = used(c)
        guard used < 100, rate > 0 else { return nil }
        let full = now + (100 - used) * c.perPoint / rate
        guard full < reset else { return nil }
        return Warning(used: Int(used.rounded()), full: full, reset: reset)
    }
}

extension LimitForecast.Warning {
    /// Titles that take turns; the body is plain information.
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
        Claude Code's logs don't include your limit %, so Tokenglass asks once. It pairs the % and reset time from Claude → Settings → Usage \
        with what this window has cost so far, to learn what 1% means for you. Then it warns only when your pace would fill the limit \
        before it resets. Plan changed, or the reset time differs from Claude's? Enter both again. Nothing leaves your Mac.
        """)
}
