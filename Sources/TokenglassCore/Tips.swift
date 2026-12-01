import Foundation

/// Üzerine gelince ya da "i"de gösterilen açıklama.
public struct Tip: Equatable, Sendable {
    public var title: String
    public var text: String

    public init(_ title: String, _ text: String) { self.title = title; self.text = text }

    public static let cost = Tip("Estimated API cost", "What these tokens would cost at API prices. Not what you paid.")
}

extension TodayReport {
    /// Hükmün dayanağı; kıyas yapılamıyorsa yok.
    public var usualTip: Tip? {
        basis.map { Tip("Your usual", "\($0). From \(Self.verdictHour):00, within 25% of it counts as on pace.") }
    }

    public var inputTip: Tip {
        kind("Input", today.tokens.read, costs.read, yesterday.tokens.read, "Context not read from cache, including cache writes.")
    }
    public var outputTip: Tip {
        kind("Output", today.tokens.wrote, costs.wrote, yesterday.tokens.wrote, "Code, replies and thinking that Claude produced.")
    }
    public var cacheTip: Tip {
        kind("Cache read", today.tokens.remembered, costs.remembered, yesterday.tokens.remembered,
             "Context Claude reused. Each token costs less than uncached input.")
    }

    private func kind(_ name: String, _ tokens: Int, _ cost: Double, _ before: Int, _ text: String) -> Tip {
        Tip("\(name): \(Format.tokens(tokens)) · \(Format.dollars(cost))", "\(text) Yesterday by now: \(Format.tokens(before)).")
    }

    /// Fiyatı bilinen kullanım yoksa tutar payı yazılmaz.
    public func tip(for p: Project) -> Tip {
        let t = "\(Self.share(Double(p.summary.tokens.total), of: Double(today.tokens.total))) of today's tokens"
        return Tip(p.name, today.cost > 0 ? "\(t), \(Self.share(p.summary.cost, of: today.cost)) of today's cost." : t + ".")
    }

    static func share(_ part: Double, of whole: Double) -> String {
        guard whole > 0, part > 0 else { return "0%" }
        let p = part / whole * 100
        // Var olan pay "0%", eksik pay "100%" görünmesin.
        return p < 0.5 ? "<1%" : part < whole && p >= 99.5 ? ">99%" : "\(Int(p.rounded()))%"
    }

    /// Menü çubuğunda hangi sayı seçili olursa olsun ikisi birden; ok varsa anlamı. Ok token'a göredir.
    public var menuTip: String {
        var s = "\(Format.tokens(today.tokens.total)) tokens ≈ \(Format.dollars(today.cost)) today"
        if today.unpricedMessages > 0 { s += "\n" + Format.unpriced(today.unpricedMessages) }
        return switch pace {
        case .busy: "\(s)\n↑ \(answer) (tokens)"
        case .calm: "\(s)\n↓ \(answer) (tokens)"
        case .usual, nil: s
        }
    }
}

/// Gün adları, pazartesiden.
public let dayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

private func amount(_ s: Summary) -> String { "\(Format.tokens(s.tokens.total)) ≈ \(Format.dollars(s.cost))" }

extension WeekReport {
    public static let freshTip = Tip("Without cache reads", "Input, cache writes and output. Cache reads are context Claude reused, usually most of the total.")

    public func tip(for d: Day) -> Tip {
        Tip(dayNames[d.id], "This week: \(d.isFuture ? "not here yet" : amount(d.this)).\nLast week: \(amount(d.last)).")
    }
}

extension RecapReport {
    public func tip(forDay i: Int) -> Tip {
        Tip("\(dayNames[i]), last week", "\(Format.tokens(days[i])) tokens, \(TodayReport.share(Double(days[i]), of: Double(last.tokens.total))) of the week.")
    }
}

extension RhythmReport {
    public static let boxTip = Tip("Reading the map", "Each hour has four quarters. The more quarters with usage, the brighter the box. How many tokens you used doesn't matter.")

    public func tip(day d: Int, hour h: Int) -> Tip {
        let q = this.quarters[d][h], now = d * 24 + h >= elapsedSlots
        return Tip(String(format: "%@ %02d:00–%02d:00", dayNames[d], h, (h + 1) % 24),
                   now ? "Not here yet." : q > 0 ? "Usage in \(q) of 4 quarter-hours." : "No usage.")
    }
}

extension RhythmPageReport {
    public static let usualTip = Tip("Usual hours", "Hours you used Claude on at least 30% of the days you used it. Short gaps are bridged.")
    public static let lateTip = Tip("Late at night", "Usage from 22:00 to 05:00 in the last 7 days.")

    private static func span(_ h: Int) -> String { String(format: "%02d:00–%02d:00", h, (h + 1) % 24) }

    public func tip(day d: Int, hour h: Int) -> Tip {
        let n = map[d][h], of = occurrences[d], day = Self.fullNames[d]
        let when = span == 28 ? "in the last 4 weeks" : "so far"
        // Gece yarısından sonrası insana göre önceki günün gecesidir.
        let night = h < 5 ? " (\(dayNames[(d + 6) % 7]) night)" : ""
        let text = if of == 0 { "No \(day)s recorded yet." }
            else if n == 0 { "Not once \(when)." }
            else if n == of, of > 1 { "You were here every \(day) \(when)." }
            else { "You were here on \(Format.count(n, day)) \(when)." }
        return Tip("\(dayNames[d]) \(Self.span(h))\(night)", text)
    }

    public func tip(hour h: Int) -> Tip {
        let n = days[h]
        let now = n == 0 ? "Not once" : n == 7 ? "You were here every day" : "You were here on \(Format.count(n, "day"))"
        let last = before.map { " The week before: \($0[h] == 0 ? "none" : Format.count($0[h], "day"))." } ?? ""
        return Tip(Self.span(h), "\(now) this past week.\(last)")
    }

    static let fullNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
}

extension WhyReport {
    /// 0 = cache read, 1 = input (cache write dahil), 2 = output.
    public func tip(forKind i: Int) -> Tip {
        let name = ["Cache read", "Input", "Output"][i]
        let cost = [costs.remembered, costs.read, costs.wrote][i]
        return Tip(name, "\(Format.dollars(cost)), \(TodayReport.share(cost, of: costs.total)) of this week's cost.")
    }
}

extension GlassReport {
    public func tip(for p: Project, _ key: KeyPath<Project, Side>) -> Tip {
        let s = p[keyPath: key], whole = key == \Project.today ? today : yesterday
        let day = key == \Project.today ? "today" : "yesterday by this time"
        return Tip(p.name, "\(amount(s.summary)), \(TodayReport.share(Double(s.tokens), of: Double(whole.tokens))) of all tokens \(day).")
    }
}

extension HistoryReport {
    /// Çizgi birikimli: günün kendisi ve o güne kadarki toplam.
    public func tip(week i: Int, day: Int) -> Tip {
        let w = weeks[i], days = w.race.days
        func part(_ name: String, _ side: KeyPath<RaceReport.Day, Summary>) -> String {
            let sum = days[...day].reduce(0) { $0 + $1[keyPath: side].tokens.total }
            return "\(name): \(Format.tokens(days[day][keyPath: side].tokens.total)), \(Format.tokens(sum)) since Monday."
        }
        let this = days[day].state == .future ? "\(w.name): not here yet." : part(w.name, \.this)
        return Tip(dayNames[day], i > 0 ? "\(this)\n\(part(weeks[i - 1].name, \.last))" : this)
    }
}

extension WhyPageReport {
    /// Kartların sırası `WhyReport.tip(forKind:)` ile aynı.
    public static func tip(forKind i: Int) -> Tip {
        [Tip("Cache read", "Context Claude reused."),
         Tip("Input", "Context not read from cache, including cache writes."),
         Tip("Output", "What Claude wrote.")][i]
    }

    public static let toolsTip = Tip("Tool output", "Text that tools returned into this session's context this week, estimated from its length. Subagents and images aren't counted.")
}

extension WhyPageReport.Session {
    /// Eğrinin üzerine gelince gösterilecek adımlar: ilk ve son dahil, en çok `limit` tane.
    public func marks(limit: Int = 40) -> [Int] {
        let n = context.count, c = min(n, limit)
        return c < 2 ? Array(0..<c) : (0..<c).map { Int((Double($0) * Double(n - 1) / Double(c - 1)).rounded()) }
    }

    public func tip(step i: Int) -> Tip {
        Tip("Step \(i + 1) of \(context.count)", "\(Format.tokens(context[i])) tokens of context. Peak \(Format.tokens(peak)).")
    }

    public func tip(for t: WhyPageReport.Tool) -> Tip {
        Tip("\(t.name) ~\(Format.tokens(t.tokens))", "\(TodayReport.share(Double(t.tokens), of: Double(toolTokens))) of the tool output in this session (estimated).")
    }
}
