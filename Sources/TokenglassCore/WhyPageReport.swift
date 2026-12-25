import Foundation

/// The Why page in the big window: this week's most expensive chats and what used up the tokens.
public struct WhyPageReport: Equatable, Sendable {
    public struct Tool: Equatable, Sendable {
        public var name: String
        /// An estimate: characters of the result text / `charsPerToken`.
        public var tokens: Int
    }

    public struct Session: Equatable, Sendable, Identifiable {
        public var id: String
        /// nil: no title in the log.
        public var title: String?
        public var project: String
        /// First message this week.
        public var start: Date
        /// Includes subagents: the same scope as the cost, and the same counting rule as Month.
        public var steps = 0
        /// Includes subagents.
        public var costs = CostParts()
        /// Prompt size of the main steps, in order of time.
        public var context: [Int] = []
        /// The three tools that take the most room, then "Other". Subagent results don't enter this chat's context and aren't counted.
        public var tools: [Tool] = []
        /// Image results whose size can't be measured.
        public var images = 0

        public var peak: Int { context.max() ?? 0 }
        public var toolTokens: Int { tools.reduce(0) { $0 + $1.tokens } }

        /// Only main steps grow the context; if their number differs from the one on the card, so does the name.
        private var growthSteps: String { Format.count(context.count, context.count == steps ? "step" : "main step") }

        /// The rule: if half the cost is of one kind, that kind; for remembering, growth if the context grew. Otherwise the split.
        public var why: String {
            let p = costs.percents
            if costs.remembered * 2 >= costs.total {
                let first = context.first ?? 0
                return peak >= 2 * max(1, first) && context.count > 1
                    ? "Context grew from \(Format.tokens(first)) to \(Format.tokens(peak)) over \(growthSteps). \(p[0])% of the cost was cache reads."
                    : "\(p[0])% of the cost was cache reads over \(Format.count(steps, "step"))."
            }
            if costs.read * 2 >= costs.total { return "Mostly uncached input: \(p[1])% of the cost was input and cache writes." }
            if costs.wrote * 2 >= costs.total { return "Mostly writing: \(p[2])% of the cost was output." }
            return "No single cause: cache reads \(p[0])%, input \(p[1])%, output \(p[2])%."
        }
    }

    /// A prompt and all of Claude's steps until it answered, including subagents.
    public struct Turn: Equatable, Sendable {
        public var chatID: String
        public var title: String?
        public var cost: Double
        /// "Wed 14:40 · 56 steps in 14 min at 280k context"
        public var detail: String
        public var tip: Tip
    }

    /// Measured: how much the next prompt grew at steps with a single tool (1,796 steps, 2.0–2.3 depending on tool and size).
    public static let charsPerToken = 2.2
    static func tokens(_ chars: Int) -> Int { Int(Double(chars) / charsPerToken) }

    /// This week's total cost.
    public var total = 0.0
    /// The five most expensive chats; unpriced ones are left out.
    public var sessions: [Session] = []
    /// All chats with a cost.
    public var sessionCount = 0
    /// This week's most expensive turn; nil if no prompt was recorded.
    public var topTurn: Turn?
    public var unpricedMessages = 0

    public var topCost: Double { sessions.reduce(0) { $0 + $1.costs.total } }

    public init(messages: [Message], titles: [String: String], tools: [ToolCall], prompts: [TurnStart] = [], now: Date,
                calendar: Calendar = .current, prices: PriceTable = .builtin) {
        let start = calendar.adding(days: 7, to: WeekReport.start(for: now, calendar: calendar))
        var chats: [String: Session] = [:]
        var steps: [String: [Message]] = [:]
        for m in messages where m.time >= start && m.time <= now {
            if !m.isExtra { steps[m.chatID, default: []].append(m) }
            var s = chats[m.chatID] ?? Session(id: m.chatID, title: titles[m.chatID],
                                               project: ProjectName.display(m.project), start: m.time)
            if prices.cost(of: m) == nil, !m.isExtra { unpricedMessages += 1 }
            s.costs.add(m, prices)
            if !m.isExtra {
                s.steps += 1
                if !m.isSubagent { s.context.append(m.tokens.prompt) }
            }
            chats[m.chatID] = s
        }
        let week = tools.filter { $0.time >= start && $0.time <= now }
        let priced = chats.values.filter { $0.costs.total > 0 }.sorted { ($1.costs.total, $0.id) < ($0.costs.total, $1.id) }
        total = priced.reduce(0) { $0 + $1.costs.total }
        sessionCount = priced.count
        sessions = priced.prefix(5).map { s in
            var s = s
            var chars: [String: Int] = [:]
            for t in week where t.chatID == s.id && !t.isSubagent {
                chars[ToolName.display(t.name), default: 0] += t.chars
                s.images += t.images
            }
            let sorted = chars.filter { Self.tokens($0.value) > 0 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            s.tools = sorted.prefix(3).map { Tool(name: $0.key, tokens: Self.tokens($0.value)) }
            let rest = Self.tokens(sorted.dropFirst(3).reduce(0) { $0 + $1.value })
            if rest > 0 { s.tools.append(Tool(name: "Other", tokens: rest)) }
            return s
        }
        var top: (p: TurnStart, steps: [Message], cost: Double)?
        for p in prompts where p.time >= start && p.time <= now {
            let ms = steps[p.chatID, default: []].filter { $0.time >= p.time && $0.time < p.next ?? .distantFuture }
            let cost = ms.reduce(0) { $0 + (prices.cost(of: $1) ?? 0) }
            if cost > top?.cost ?? 0 { top = (p, ms, cost) }
        }
        if let (p, ms, cost) = top {
            let end = ms.map(\.time).max()!, minutes = Int((end.timeIntervalSince(p.time) / 60).rounded())
            let length = minutes == 0 ? "under a minute" : minutes < 60 ? "\(minutes) min" : RhythmPageReport.minutes(minutes)
            let peak = ms.filter { !$0.isSubagent }.map(\.tokens.prompt).max() ?? 0
            let c = calendar.dateComponents([.weekday, .day, .month], from: p.time)
            let day = dayNames[(c.weekday! + 5) % 7], clock = Format.clock(p.time, calendar: calendar)
            topTurn = Turn(chatID: p.chatID, title: titles[p.chatID], cost: cost,
                           detail: "\(day) \(clock) · \(Format.count(ms.count, "step")) in \(length) at \(Format.tokens(peak)) context",
                           tip: Tip("Most expensive turn", "One message you sent and everything Claude did until its last reply, subagents included. "
                                    + "This one was in \(ProjectName.display(ms[0].project)), \(day) \(c.day!) \(monthNames[c.month! - 1]), "
                                    + "\(clock)–\(Format.clock(end, calendar: calendar))."))
        }
    }

    public var headline: String {
        guard total > 0 else { return "No priced usage yet this week" }
        if sessionCount <= sessions.count { return "All of this week, session by session" }
        return "\(Int((topCost / total * 100).rounded()))% of this week went to \(sessions.count) sessions"
    }
}
