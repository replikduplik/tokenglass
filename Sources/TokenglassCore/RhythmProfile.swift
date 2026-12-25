import Foundation

/// The witty title of the big Rhythm page.
public enum RhythmProfile: String, CaseIterable, Sendable {
    case dawnPatrol = "Dawn Patrol", coffeeCoder = "Coffee Coder", lunchBreaker = "Lunch Breaker", afternoonEngine = "Afternoon Engine"
    case secondWind = "Second Wind", nightOwl = "Night Owl", graveyardShift = "Graveyard Shift", officeHours = "Office Hours", longHauler = "Long Hauler"
    case doubleShift = "Double Shift", bookends = "Bookends", splitPersonality = "Split Personality", siestaCoder = "Siesta Coder"
    case sunriseSunset = "Sunrise, Sunset", nightCap = "Night Cap", vampireHours = "Vampire Hours"
    case weekendWarrior = "Weekend Warrior", sundayPanicker = "Sunday Panicker", mondayHero = "Monday Hero", fridayDeployer = "Friday Deployer"
    case justVisiting = "Just Visiting", marathoner = "Marathoner", roundTheClock = "Round the Clock", wildCard = "Wild Card"

    public var line: String {
        switch self {
        case .dawnPatrol: "Up before the bugs."
        case .coffeeCoder: "Powered by caffeine and denial."
        case .lunchBreaker: "The sandwich is getting cold."
        case .afternoonEngine: "Warms up slowly. Like the build."
        case .secondWind: "Off the clock. Allegedly."
        case .nightOwl: "“Just one more prompt,” six prompts ago."
        case .graveyardShift: "Even the cron jobs are asleep."
        case .officeHours: "Closes the laptop at six. Suspicious."
        case .longHauler: "Takes breaks. In theory."
        case .doubleShift: "Quit for the day. Twice."
        case .bookends: "Sleep is in the backlog."
        case .splitPersonality: "One of you writes the bugs."
        case .siestaCoder: "Lunch is sacred. Deadlines aren't."
        case .sunriseSunset: "Daylight is for meetings."
        case .nightCap: "Dinner was a context switch."
        case .vampireHours: "Avoids sunlight and standups."
        case .weekendWarrior: "What are weekdays for, anyway?"
        case .sundayPanicker: "Monday is coming. So are you."
        case .mondayHero: "Peaks early. Coasts till Friday."
        case .fridayDeployer: "Lives dangerously."
        case .justVisiting: "Came for one question. Left."
        case .marathoner: "Hydrate. That's an order."
        case .roundTheClock: "Your AI would like a word with HR."
        case .wildCard: "Has a schedule. Nobody's seen it."
        }
    }
}

/// The profile at the end of a day and what it rests on: the 28 days up to then.
struct ProfileBasis: Equatable {
    var profile: RhythmProfile
    /// The usual hours; a period that crosses midnight continues past 24 (22..<26).
    var periods: [Range<Int>]
    /// How many recorded days were looked at (14–28).
    var span: Int
    /// The evidence that follows "Over the last 4 weeks".
    var evidence: String

    /// `slots`: day number (Monday = a multiple of 7) → the quarter hours used. nil with fewer than 14 recorded days.
    init?(_ slots: [Int: Set<Int>], first: Int, day: Int) {
        let from = max(first, day - 27)
        span = day - from + 1
        guard span >= 14 else { return nil }
        (profile, evidence, periods) = Self.judge(slots, from: from, to: day)
    }

    private static func judge(_ slots: [Int: Set<Int>], from: Int, to day: Int) -> (RhythmProfile, String, [Range<Int>]) {
        let span = day - from + 1
        let days = (from...day).filter { !(slots[$0] ?? []).isEmpty }
        let quarters = days.reduce(0) { $0 + slots[$1]!.count }, time = Double(quarters)
        let found = Self.periods(days.map { Set(slots[$0]!.map { $0 / 4 }) })
        let b = found.periods, counts = found.counts
        func weight(_ r: Range<Int>) -> Int { r.reduce(0) { $0 + counts[$1 % 24] } }

        var week = [Double](repeating: 0, count: 7)
        for d in days { week[d % 7] += Double(slots[d]!.count) }
        func share(_ q: Double) -> String { TodayReport.share(q, of: time) }
        func hour(_ h: Int) -> String { String(format: "%02d:00", h % 24) }

        let marathons = Set(Stretch.all(slots, from: from, to: day).filter { $0.count >= 32 }.map { $0.start / 96 }).count
        if time / 4 < 4 * Double(span) / 28 { return (.justVisiting, " you worked for \(RhythmPageReport.duration(quarters)) in total.", b) }
        if b.count == 1, b[0].count >= 20 { return (.roundTheClock, " your usual hours cover \(b[0].count) of the 24 hours in a day.", b) }
        if week[6] * 3 >= time, week[6] >= 2 * week[5] { return (.sundayPanicker, ", \(share(week[6])) of your time was on Sundays.", b) }
        if (week[5] + week[6]) * 2 >= time { return (.weekendWarrior, ", \(share(week[5] + week[6])) of your time was on weekends.", b) }
        if week[0] * 3 >= time { return (.mondayHero, ", \(share(week[0])) of your time was on Mondays.", b) }
        if week[4] * 3 >= time { return (.fridayDeployer, ", \(share(week[4])) of your time was on Fridays.", b) }
        if marathons >= 3 { return (.marathoner, ", on \(marathons) days you started a stretch of 8 hours or more.", b) }
        guard var r = b.first else { return (.wildCard, " no hours repeat often enough to call them usual.", b) }
        if b.count == 2 {
            let parts = b.map { Part($0.lowerBound % 24) }.sorted { $0.rawValue < $1.rawValue }
            if let p = Self.pairs[parts] {
                // The day starts at 04:00: the evening is named before the hours after midnight.
                let s = b.map { ($0.lowerBound + 20) % 24 }.sorted().map { hour($0 + 4) }
                return (p, " you mostly start around \(s[0]), then come back around \(s[1]).", b)
            }
            if weight(b[1]) > weight(b[0]) { r = b[1] }
        }
        let evidence = " you mostly worked from \(hour(r.lowerBound)) to \(hour(r.upperBound))."
        let profile: RhythmProfile
        let start = r.lowerBound % 24
        if r.count >= 11 {
            profile = .longHauler
        } else if r.count >= 7, (6...10).contains(start) {
            profile = .officeHours
        } else if r.count <= 4, (11...13).contains(start), r.upperBound % 24 <= 15 {
            profile = .lunchBreaker
        } else {
            let order: [RhythmProfile] = r.map { Self.slice($0 % 24) }
            let sums = Dictionary(zip(order, r.map { counts[$0 % 24] }), uniquingKeysWith: +)
            let top = sums.values.max()!
            profile = order.first { sums[$0] == top }!
        }
        return (profile, evidence, b)
    }

    private enum Part: Int {
        case dawn, morning, afternoon, evening, night
        init(_ h: Int) {
            self = switch h {
            case 4..<8: .dawn
            case 8..<12: .morning
            case 12..<17: .afternoon
            case 17..<22: .evening
            default: .night
            }
        }
    }

    private static let pairs: [[Part]: RhythmProfile] = [
        [.morning, .evening]: .doubleShift, [.dawn, .night]: .bookends, [.morning, .night]: .splitPersonality,
        [.morning, .afternoon]: .siestaCoder, [.dawn, .afternoon]: .siestaCoder, [.dawn, .evening]: .sunriseSunset,
        [.afternoon, .night]: .nightCap, [.evening, .night]: .vampireHours,
    ]

    private static func slice(_ h: Int) -> RhythmProfile {
        switch Part(h) {
        case .dawn: .dawnPatrol
        case .morning: .coffeeCoder
        case .afternoon: .afternoonEngine
        case .evening: .secondWind
        case .night: (2..<4).contains(h) ? .graveyardShift : .nightOwl
        }
    }

    /// At most two periods from the hours used on at least 30% of active days; the day is a circle.
    static func periods(_ days: [Set<Int>]) -> (periods: [Range<Int>], counts: [Int]) {
        let counts = (0..<24).map { h in days.count { $0.contains(h) } }
        let on = counts.map { Double($0) >= max(2, 0.3 * Double(days.count)) }
        func weight(_ r: Range<Int>) -> Int { r.reduce(0) { $0 + counts[$1 % 24] } }
        if !on.contains(true) { return ([], counts) }
        if !on.contains(false) { return ([0..<24], counts) }
        // Start after the longest gap: midnight doesn't split a period.
        var start = 0, longest = 0
        for h in 0..<24 where !on[h] && on[(h + 1) % 24] {
            let gap = (1...24).first { on[(h - $0 + 24) % 24] }!
            if gap > longest { (start, longest) = (h, gap) }
        }
        var all: [Range<Int>] = []
        for h in (start + 1)...(start + 24) where on[h % 24] {
            if let l = all.last, h - l.upperBound <= 1 { all[all.count - 1] = l.lowerBound..<(h + 1) } else { all.append(h..<(h + 1)) }
        }
        // A single-hour piece stays only if there is no other period.
        if all.contains(where: { $0.count >= 2 }) { all.removeAll { $0.count < 2 } }
        var b = all.sorted { (weight($0), $1.lowerBound) > (weight($1), $0.lowerBound) }.prefix(2).sorted { $0.lowerBound < $1.lowerBound }
        if b.reduce(0, { $0 + weight($1) }) * 2 < counts.reduce(0, +) { return ([], counts) }
        if b.count == 2 {
            let inner = b[1].lowerBound - b[0].upperBound, outer = b[0].lowerBound + 24 - b[1].upperBound
            let w = b.map(weight)
            if min(inner, outer) < 3 {
                b = inner <= outer ? [b[0].lowerBound..<b[1].upperBound] : [b[1].lowerBound..<(b[0].upperBound + 24)]
            } else if w.min()! * 4 < w.max()! {
                b = [w[1] > w[0] ? b[1] : b[0]]
            }
        }
        // A period that starts after 24 is brought back into the day.
        return (b.map { $0.lowerBound >= 24 ? ($0.lowerBound - 24)..<($0.upperBound - 24) : $0 }.sorted { $0.lowerBound < $1.lowerBound }, counts)
    }
}

/// Uninterrupted use: one empty quarter doesn't break it. `start` = day × 96 + quarter.
struct Stretch: Equatable {
    var start: Int
    var end: Int
    var count: Int { end - start }

    static func all(_ slots: [Int: Set<Int>], from: Int, to: Int) -> [Stretch] {
        var out: [Stretch] = []
        for d in from...max(from, to) {
            for q in (slots[d] ?? []).sorted() {
                let i = d * 96 + q
                if let l = out.last, i - l.end <= 1 { out[out.count - 1].end = i + 1 } else { out.append(Stretch(start: i, end: i + 1)) }
            }
        }
        return out
    }
}
