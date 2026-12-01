import Foundation

/// Bir mesaj kümesinin toplamı. Fiyatı bilinmeyen mesaj tutara sıfır olarak karışmaz, ayrı sayılır.
public struct Summary: Equatable, Sendable {
    public var tokens = TokenCounts()
    public var cost = 0.0
    public var messages = 0
    public var unpricedMessages = 0

    public init() {}

    public mutating func add(_ m: Message, _ prices: PriceTable) {
        tokens += m.tokens
        if !m.isExtra { messages += 1 }
        if let c = prices.cost(of: m) { cost += c } else if !m.isExtra { unpricedMessages += 1 }
    }
}

extension Sequence where Element == Message {
    public func summary(_ prices: PriceTable = .builtin) -> Summary {
        reduce(into: Summary()) { $0.add($1, prices) }
    }

    /// Yerel takvim gününe göre (anahtar: gün başı).
    public func byDay(_ prices: PriceTable = .builtin, calendar: Calendar = .current) -> [Date: Summary] {
        grouped(prices) { calendar.startOfDay(for: $0.time) }
    }

    public func byHour(_ prices: PriceTable = .builtin, calendar: Calendar = .current) -> [Date: Summary] {
        grouped(prices) { calendar.dateInterval(of: .hour, for: $0.time)!.start }
    }

    public func byProject(_ prices: PriceTable = .builtin) -> [String: Summary] {
        grouped(prices) { $0.project ?? "" }
    }

    /// Etikete göre (`Message.machine`).
    public func byMachine(_ prices: PriceTable = .builtin) -> [String: Summary] {
        grouped(prices) { $0.machine }
    }

    /// Makine payları, büyükten küçüğe. Tek makine varsa boş: kırılım gösterilmez.
    public func machineParts(_ prices: PriceTable = .builtin) -> [MachinePart] {
        let all = byMachine(prices)
        guard all.count > 1 else { return [] }
        return all.map { MachinePart(tag: $0.key, summary: $0.value) }
            .sorted { ($1.summary.tokens.total, $0.name) < ($0.summary.tokens.total, $1.name) }
    }

    public func byChat(_ prices: PriceTable = .builtin) -> [String: Summary] {
        grouped(prices) { $0.chatID }
    }

    private func grouped<K: Hashable>(_ prices: PriceTable, _ key: (Message) -> K) -> [K: Summary] {
        reduce(into: [:]) { $0[key($1), default: Summary()].add($1, prices) }
    }
}

/// Bir makinenin payı.
public struct MachinePart: Equatable, Sendable, Identifiable {
    public var tag: String
    public var summary: Summary
    public var name: String { tag.isEmpty ? "This Mac" : tag }
    public var id: String { tag }
}
