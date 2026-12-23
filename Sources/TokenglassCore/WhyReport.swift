import Foundation

/// Neden sekmesinin verisi: bu haftanın tutarı neye gitti. Paylar yalnızca fiyatı bilinen mesajlardan.
public struct WhyReport: Equatable, Sendable {
    public struct Chat: Equatable, Sendable, Identifiable {
        public var id: String
        /// nil: logda başlık yok.
        public var title: String?
        public var project: String
        public var cost: Double
    }

    /// İstemi bunu aşan adım "uzun sohbet" adımıdır.
    public static let longContext = 200_000

    public var costs = CostParts()
    /// Tutarın uzun adımlardan gelen payı (0–1); tutar yoksa nil.
    public var longShare: Double?
    public var lastLongShare: Double?
    /// Tutara göre büyükten küçüğe, hepsi.
    public var chats: [Chat] = []
    /// Bu hafta başlayan sohbetlerin ilk adımındaki istemin ortancası.
    public var openingLoad: Int?
    /// Bu hafta, cache süresi dolmuş Claude oturumuna dönüşler ve yeniden yazmanın ek bedeli.
    public var coldRestarts = 0
    public var coldRestartCost = 0.0
    public var unpricedMessages = 0

    /// `chatStarts`: sohbetin depodaki ilk ana mesajının anı. Eski sohbetin bu haftaki ilk adımı açılış sayılmaz.
    public init(messages: [Message], titles: [String: String], chatStarts: [String: Date], now: Date,
                calendar: Calendar = .current, prices: PriceTable = .builtin) {
        let lastStart = WeekReport.start(for: now, calendar: calendar)
        let start = calendar.adding(days: 7, to: lastStart)
        var total = 0.0, long = 0.0, lastTotal = 0.0, lastLong = 0.0
        var byChat: [String: Chat] = [:]
        var openings: [String: (time: Date, load: Int)] = [:]
        for m in messages where m.time >= lastStart && m.time <= now {
            let cost = prices.cost(of: m)
            let isLong = m.tokens.prompt > Self.longContext
            if m.time < start {
                lastTotal += cost ?? 0
                if isLong { lastLong += cost ?? 0 }
                continue
            }
            if cost == nil, !m.isExtra { unpricedMessages += 1 }
            total += cost ?? 0
            if isLong { long += cost ?? 0 }
            costs.add(m, prices)
            byChat[m.chatID, default: Chat(id: m.chatID, title: titles[m.chatID],
                                           project: ProjectName.display(m.project), cost: 0)].cost += cost ?? 0
            if !m.isSubagent, !m.isExtra, chatStarts[m.chatID] == m.time, openings[m.chatID] == nil {
                openings[m.chatID] = (m.time, m.tokens.prompt)
            }
        }
        if total > 0 { longShare = long / total }
        if lastTotal > 0 { lastLongShare = lastLong / lastTotal }
        chats = byChat.values.sorted { ($1.cost, $0.id) < ($0.cost, $1.id) }
        let loads = openings.values.map(\.load).sorted()
        if !loads.isEmpty { openingLoad = (loads[(loads.count - 1) / 2] + loads[loads.count / 2]) / 2 }
        (coldRestarts, coldRestartCost) = SessionHeat.coldRestarts(messages.filter { $0.source == .claude }, from: start, to: now, prices: prices)
    }

    public var top3: [Chat] { Array(chats.prefix(3)) }
    public var top3Share: Double? {
        costs.total > 0 ? top3.reduce(0) { $0 + $1.cost } / costs.total : nil
    }
}

/// Okudu / yazdı / hatırladı tutarları. Yalnızca fiyatı bilinen mesajlar.
public struct CostParts: Equatable, Sendable {
    public var read = 0.0, wrote = 0.0, remembered = 0.0
    public var total: Double { read + wrote + remembered }

    /// Toplamı tam 100 olan yüzdeler (en büyük kalan yöntemi), sıra: hatırladı, okudu, yazdı.
    public var percents: [Int] {
        guard total > 0 else { return [0, 0, 0] }
        let exact = [remembered, read, wrote].map { $0 / total * 100 }
        var out = exact.map { Int($0) }
        let order = exact.indices.sorted { exact[$0] - Double(out[$0]) > exact[$1] - Double(out[$1]) }
        for i in order.prefix(max(0, 100 - out.reduce(0, +))) { out[i] += 1 }
        return out
    }

    mutating func add(_ m: Message, _ prices: PriceTable) {
        guard let price = prices.price(for: m) else { return }
        let t = m.tokens
        read += price.cost(TokenCounts(input: t.input, write5m: t.write5m, write1h: t.write1h))
        wrote += price.cost(TokenCounts(output: t.output))
        remembered += price.cost(TokenCounts(cacheRead: t.cacheRead))
    }
}
