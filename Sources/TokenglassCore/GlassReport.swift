import Foundation

/// The glass page: yesterday (until this hour or the whole day) and today, in layers per project.
public struct GlassReport: Equatable, Sendable {
    public struct Side: Equatable, Sendable {
        public var summary = Summary()
        public var chats = 0
        public var first: Date?
        public var last: Date?
        public var tokens: Int { summary.tokens.total }
    }

    public struct Project: Equatable, Sendable, Identifiable {
        public var name: String
        public var yesterday = Side()
        public var today = Side()
        public var id: String { name }
        public var difference: Int { today.tokens - yesterday.tokens }
        /// The sum of several small projects.
        public var isRest = false
    }

    public enum Mood: Equatable, Sendable { case empty, yesterdayEmpty, nearlyEmpty, behind, same, ahead }

    public static let maxProjects = 5
    public static let restName = "Other projects"

    public var yesterday = Side()
    public var today = Side()
    /// Yesterday's from large to small, then those only in today. At most 5 projects, the rest in one "Other projects" layer.
    public var projects: [Project] = []
    /// The projects in the "Other projects" layer, from large to small by the larger of the two days.
    public var rest: [Project] = []
    public var now: Date
    /// Yesterday isn't cut at this hour but counted to the end of the day.
    public var wholeYesterday: Bool

    public init(messages: [Message], now: Date, wholeYesterday: Bool = false, calendar: Calendar = .current, prices: PriceTable = .builtin) {
        self.now = now
        self.wholeYesterday = wholeYesterday
        let start = calendar.startOfDay(for: now)
        let yesterdayNow = wholeYesterday ? start.addingTimeInterval(-0.001) : calendar.adding(days: -1, to: now)
        let yesterdayStart = calendar.startOfDay(for: yesterdayNow)
        var old: [String: [Message]] = [:], new: [String: [Message]] = [:]
        for m in messages {
            if m.time >= start, m.time <= now { new[ProjectName.display(m.project), default: []].append(m) }
            else if m.time >= yesterdayStart, m.time <= yesterdayNow { old[ProjectName.display(m.project), default: []].append(m) }
        }
        func side(_ list: [Message]) -> Side {
            Side(summary: list.summary(prices), chats: Set(list.map(\.chatID)).count,
                 first: list.map(\.time).min(), last: list.map(\.time).max())
        }
        yesterday = side(old.values.flatMap { $0 })
        today = side(new.values.flatMap { $0 })
        let all = Set(old.keys).union(new.keys).map {
            Project(name: $0, yesterday: side(old[$0] ?? []), today: side(new[$0] ?? []))
        }
        // Order of importance: the larger of the two days. The drawing order is separate.
        let ranked = all.sorted {
            (max($1.yesterday.tokens, $1.today.tokens), $0.name) < (max($0.yesterday.tokens, $0.today.tokens), $1.name)
        }
        // If only one project would be left over, it is shown under its own name instead of "Other projects".
        let keep = ranked.count <= Self.maxProjects + 1 ? ranked.count : Self.maxProjects
        projects = ranked.prefix(keep).sorted {
            ($1.yesterday.tokens, $1.today.tokens, $0.name) < ($0.yesterday.tokens, $0.today.tokens, $1.name)
        }
        rest = Array(ranked.dropFirst(keep))
        let names = Set(rest.map(\.name))
        if !names.isEmpty {
            func gather(_ d: [String: [Message]]) -> [Message] { d.filter { names.contains($0.key) }.values.flatMap { $0 } }
            projects.append(Project(name: Self.restName, yesterday: side(gather(old)), today: side(gather(new)), isRest: true))
        }
    }

    public var mood: Mood {
        let y = yesterday.tokens, t = today.tokens
        if t == 0 && y == 0 { return .empty }
        if y == 0 { return .yesterdayEmpty }
        let r = Double(t) / Double(y)
        return r < 0.15 ? .nearlyEmpty : r < 0.75 ? .behind : r <= 1.25 ? .same : .ahead
    }

    /// The project with the largest difference; selected on first open.
    public var biggestChange: Project? { projects.max { abs($0.difference) < abs($1.difference) } }

    /// Keeps labels in order, `spacing` apart and within [low, high].
    /// `wanted` is sorted from large to small (bottom to top).
    public static func spread(_ wanted: [Double], spacing: Double, low: Double, high: Double) -> [Double] {
        var out: [Double] = []
        for w in wanted { out.append(min(w, (out.last.map { $0 - spacing }) ?? high)) }
        // Those over the top are pushed back down.
        var floor = low
        for i in out.indices.reversed() {
            out[i] = max(out[i], floor)
            floor = out[i] + spacing
        }
        return out
    }
}
