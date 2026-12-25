import Foundation

/// Claude Code's chat total (`cost-state`) also includes calls that aren't logged as steps.
/// The difference is spread over the ends of turns: the chat's total is exact, the split per day is an estimate.
enum Unlogged {
    /// The chat's total up to that point, per model (simplified names).
    struct State { var at: Double; var totals: [String: TokenCounts] }

    struct Step {
        var key: String
        var time: Double
        var model: String
        var tokens: TokenCounts
        var isSubagent: Bool
        var endsTurn: Bool
        /// Copied from another (older) chat: its share is counted there.
        var isCopy: Bool
    }

    struct Extra: Equatable { var key: String; var model: String; var tokens: TokenCounts }

    static func extras(states: [State], steps: [Step]) -> [Extra] {
        var out: [String: [String: TokenCounts]] = [:]
        var given: [String: TokenCounts] = [:]
        var from = -Double.infinity
        for s in states.sorted(by: { $0.at < $1.at }) {
            let until = steps.filter { $0.time <= s.at }
            let span = until.filter { !$0.isSubagent && $0.time > from }
            from = s.at
            for (model, total) in s.totals {
                var logged = TokenCounts()
                for m in until where PriceTable.normalize(m.model) == model { logged += m.tokens }
                let before = given[model] ?? TokenCounts()
                let gap = total.map(logged) { $0 - $1 }.map(before) { max(0, $0 - $1) }
                guard gap.total > 0 else { continue }
                // First the turn ends of the same model, then all turn ends, then any step.
                let all = span.isEmpty ? Array(until.filter { !$0.isSubagent }.suffix(1)) : span
                let ends = all.filter(\.endsTurn), same = ends.filter { PriceTable.normalize($0.model) == model }
                let places = same.isEmpty ? (ends.isEmpty ? all : ends) : same
                guard !places.isEmpty else { continue }
                given[model] = before.map(gap) { $0 + $1 }
                // Cumulative rounding: the shares add up to the difference itself.
                let whole = places.reduce(0.0) { $0 + Double(max(1, $1.tokens.prompt)) }
                var sum = 0.0, done = TokenCounts()
                for (i, p) in places.enumerated() {
                    sum += Double(max(1, p.tokens.prompt))
                    let share = i == places.count - 1 ? 1 : sum / whole
                    let upTo = gap.map(gap) { a, _ in Int((Double(a) * share).rounded(.down)) }
                    let part = upTo.map(done) { $0 - $1 }
                    done = upTo
                    if !p.isCopy, part.total > 0 { out[p.key, default: [:]][model, default: TokenCounts()] += part }
                }
            }
        }
        return out.flatMap { k, v in v.map { Extra(key: k, model: $0.key, tokens: $0.value) } }
            .sorted { ($0.key, $0.model) < ($1.key, $1.model) }
    }
}

extension TokenCounts {
    func map(_ o: TokenCounts, _ f: (Int, Int) -> Int) -> TokenCounts {
        TokenCounts(input: f(input, o.input), output: f(output, o.output), write5m: f(write5m, o.write5m),
                    write1h: f(write1h, o.write1h), cacheRead: f(cacheRead, o.cacheRead))
    }
}
