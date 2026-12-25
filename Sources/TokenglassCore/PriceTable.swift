/// $ per million tokens.
public struct Price: Equatable, Sendable {
    public var input, output, write5m, write1h, cacheRead: Double

    /// Cache-write multipliers are the same for all models: 1.25x for 5 min, 2x for 1 h. Reads differ per model.
    public init(_ input: Double, _ output: Double, read: Double) {
        self.input = input
        self.output = output
        write5m = input * 1.25
        write1h = input * 2
        cacheRead = read
    }

    public func cost(_ t: TokenCounts) -> Double {
        (Double(t.input) * input + Double(t.output) * output + Double(t.write5m) * write5m
            + Double(t.write1h) * write1h + Double(t.cacheRead) * cacheRead) / 1e6
    }
}

/// Costs are an estimated API equivalent, not a bill. The store keeps tokens and
/// the cost is computed on reading; when the table is updated, past usage is priced again.
public struct PriceTable: Sendable {
    public struct Entry: Sendable {
        public var price: Price
        /// A separate rate for messages whose prompt is over `limit` tokens.
        public var long: (limit: Int, price: Price)?
        public init(_ price: Price, long: (limit: Int, price: Price)? = nil) {
            self.price = price
            self.long = long
        }
    }

    public var entries: [String: Entry]
    public init(_ entries: [String: Entry]) { self.entries = entries }

    /// nil = unknown price. That includes fast mode (speed: fast), whose rate hasn't been verified.
    public func cost(of m: Message) -> Double? { price(for: m)?.cost(m.tokens) }

    /// The rate that applies to the message; the prompt's length is judged on the whole message.
    public func price(for m: Message) -> Price? {
        guard m.speed == "standard", let e = entries[Self.normalize(m.model)] else { return nil }
        // The prompt size of an unlogged share isn't that of a single call; it gets the short rate.
        if let l = e.long, !m.isExtra, m.tokens.prompt > l.limit { return l.price }
        return e.price
    }

    /// `claude-x-20260101` and `claude-x[1m]` → `claude-x`
    static func normalize(_ model: String) -> String {
        // Called for every message at every refresh; a regular expression took more than half of the refresh.
        var s = model[...]
        if s.hasSuffix("]"), let i = s.firstIndex(of: "[") { s = s[..<i] }
        let date = s.utf8.suffix(9)
        if date.count == 9, date.first == UInt8(ascii: "-"),
           date.dropFirst().allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) { s = s.dropLast(9) }
        return String(s)
    }

    /// Source: Anthropic's documentation, copy of December 23, 2026.
    public static let builtin = PriceTable([
        "claude-fable-5-2": Entry(Price(8, 40, read: 0.2)),
        "claude-fable-5-1": Entry(Price(10, 50, read: 0.25)),
        "claude-fable-5": Entry(Price(10, 50, read: 1)),
        "claude-opus-5-6": Entry(Price(4, 20, read: 0.2)),
        "claude-opus-5-5": Entry(Price(4, 20, read: 0.2)),
        "claude-opus-5": Entry(Price(5, 25, read: 0.5)),
        "claude-opus-4-8": Entry(Price(5, 25, read: 0.5)),
        "claude-opus-4-7": Entry(Price(5, 25, read: 0.5)),
        "claude-opus-4-6": Entry(Price(5, 25, read: 0.5)),
        "claude-sonnet-5-6": Entry(Price(2, 10, read: 0.1)),
        "claude-sonnet-5-5": Entry(Price(2, 10, read: 0.1)),
        "claude-sonnet-5": Entry(Price(2, 10, read: 0.2)),
        "claude-sonnet-4-6": Entry(Price(3, 15, read: 0.3)),
        "claude-haiku-5-5": Entry(Price(0.1, 0.5, read: 0.01), long: (100_000, Price(0.5, 2.5, read: 0.05))),
        "claude-haiku-4-5": Entry(Price(1, 5, read: 0.1)),
        // Source: OpenAI's API pricing page, December 23, 2026 (standard tier).
        "gpt-6.3-astra": Entry(Price(8, 40, read: 0.4), long: (272_000, Price(16, 60, read: 0.8))),
        "gpt-6.2-astra": Entry(Price(8, 40, read: 0.4), long: (272_000, Price(16, 60, read: 0.8))),
        "gpt-6.2-sol": Entry(Price(2, 10, read: 0.1), long: (272_000, Price(4, 15, read: 0.2))),
        "gpt-6.1-sol": Entry(Price(2, 10, read: 0.1), long: (272_000, Price(4, 15, read: 0.2))),
        "gpt-6.1-terra": Entry(Price(1, 5, read: 0.05), long: (272_000, Price(2, 7.5, read: 0.1))),
        "gpt-6-astra": Entry(Price(10, 50, read: 1), long: (272_000, Price(20, 75, read: 2))),
        "gpt-6-sol": Entry(Price(2, 10, read: 0.2), long: (272_000, Price(4, 15, read: 0.4))),
        "gpt-6-luna": Entry(Price(0.1, 0.5, read: 0.01), long: (272_000, Price(0.2, 0.75, read: 0.02))),
        "gpt-5.6-sol": Entry(Price(5, 30, read: 0.5), long: (272_000, Price(10, 45, read: 1))),
        "gpt-5.6-terra": Entry(Price(2, 12, read: 0.2), long: (272_000, Price(4, 18, read: 0.4))),
        "gpt-5.6-luna": Entry(Price(0.2, 1.2, read: 0.02), long: (272_000, Price(0.4, 1.8, read: 0.04))),
        "gpt-5.5": Entry(Price(5, 30, read: 0.5), long: (272_000, Price(10, 45, read: 1))),
        // Codex's own approval reviewer; it has no published price. Counted at zero cost, or the "unpriced steps" warning would never go away.
        "codex-auto-review": Entry(Price(0, 0, read: 0)),
    ])
}
