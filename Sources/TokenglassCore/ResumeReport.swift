import Foundation

/// Bir oturumun cache durumu: son ana adımın context'i ve zamanından.
public struct SessionHeat: Equatable, Sendable, Identifiable {
    public var id: String
    public var project: String
    public var title: String?
    /// Computer it runs on; empty = this Mac.
    public var machine = ""
    public var context: Int
    public var last: Date
    public var warmUntil: Date
    /// Soğukken dönmenin ek bedeli (yeniden yazma − okuma); fiyat bilinmiyorsa nil.
    public var resumeCost: Double?
    /// Sıcakken her adımda context'i yeniden okumanın bedeli.
    public var stepCost: Double?

    /// Adım başı bedelin belirgin arttığı yer (2 Aralık ölçümü: 100–200k $0,075, 300–500k $0,119).
    public static let big = 300_000
    /// Bundan küçük soğuk oturum gösterilmez: dönmenin bedeli önemsiz.
    public static let coldFloor = 100_000
    /// Bir saatten uzun aradan sonraki dönüşlerin 32'de 31'i 24 saat içinde (2 Aralık ölçümü).
    public static let lookback: TimeInterval = 24 * 3600

    public func isWarm(at now: Date) -> Bool { now < warmUntil }
    public func minutesLeft(at now: Date) -> Int { max(1, Int((warmUntil.timeIntervalSince(now) / 60).rounded(.up))) }
    public var isBig: Bool { context >= Self.big }
    /// Önce yapılacak bir şey olan: büyük ve sıcak; sonra sıcak.
    func rank(_ now: Date) -> Int { isWarm(at: now) ? (isBig ? 2 : 1) : 0 }

    /// Okuma da süreyi yeniler; süreyi son yazmanın türü belirler. Yazma görülmediyse 5 dk.
    static func ttl(_ t: TokenCounts, else old: TimeInterval?) -> TimeInterval? {
        t.write1h > 0 ? 3600 : t.write5m > 0 ? 300 : old
    }

    /// Her oturumun son ana adımından; alt ajanlar ve logsuz pay hariç. Sıra: `rank`, sonra en yeni.
    /// `excluding`: masaüstü uygulamasının sohbet içinde geride bıraktığı CLI oturumları; onlara dönülemez.
    public static func sessions(_ messages: [Message], now: Date, titles: [String: String] = [:], excluding: Set<String> = [],
                                prices: PriceTable = .builtin) -> [SessionHeat] {
        var last: [String: Message] = [:], ttl: [String: TimeInterval] = [:]
        for m in messages where !m.isSubagent && !m.isExtra && m.time <= now && !excluding.contains(m.chatID) {
            if let old = last[m.chatID], old.time > m.time { continue }
            ttl[m.chatID] = Self.ttl(m.tokens, else: ttl[m.chatID])
            last[m.chatID] = m
        }
        return last.map { chat, m in
            let t = ttl[chat] ?? 300, context = m.tokens.prompt + m.tokens.wrote, p = prices.price(for: m)
            return SessionHeat(id: chat, project: ProjectName.display(m.project), title: titles[chat], machine: m.machine, context: context,
                               last: m.time, warmUntil: m.time + t,
                               resumeCost: p.map { Double(context) * ((t == 3600 ? $0.write1h : $0.write5m) - $0.cacheRead) / 1e6 },
                               stepCost: p.map { Double(context) * $0.cacheRead / 1e6 })
        }
        .sorted { ($0.rank(now), $0.last, $0.id) > ($1.rank(now), $1.last, $1.id) }
    }

    /// Son 24 saat: sıcak her zaman, soğuk büyükse.
    static func recent(_ h: SessionHeat, _ now: Date) -> Bool {
        now.timeIntervalSince(h.last) < lookback && (h.isWarm(at: now) || h.context >= coldFloor)
    }

    /// Today'in proje satırları için; her projede `sessions` sırası korunur.
    public static func byProject(_ all: [SessionHeat], now: Date) -> [String: [SessionHeat]] {
        Dictionary(grouping: all.filter { recent($0, now) }, by: \.project)
    }

    /// Cache süresi dolduktan sonra oturuma dönüşler: sayı ve yeniden yazmanın ek bedeli (yalnız fiyatlılar).
    /// Ölçüldü: dönüşte yazılan, önceki context'e eşit (31 dönüşte ortanca oran 1,00).
    public static func coldRestarts(_ messages: [Message], from: Date, to: Date,
                                    prices: PriceTable = .builtin) -> (count: Int, cost: Double) {
        var byChat: [String: [Message]] = [:]
        for m in messages where !m.isSubagent && !m.isExtra && m.time <= to { byChat[m.chatID, default: []].append(m) }
        var count = 0, cost = 0.0
        for list in byChat.values {
            var ttl: TimeInterval?
            let sorted = list.sorted { $0.time < $1.time }
            for (a, b) in zip(sorted, sorted.dropFirst()) {
                ttl = Self.ttl(a.tokens, else: ttl)
                let before = a.tokens.prompt + a.tokens.wrote, written = b.tokens.write5m + b.tokens.write1h
                guard b.time >= from, b.time.timeIntervalSince(a.time) >= (ttl ?? 300),
                      b.tokens.cacheRead * 2 < before, written > 0, let p = prices.price(for: b) else { continue }
                count += 1
                cost += Double(min(written, before)) * ((b.tokens.write1h >= b.tokens.write5m ? p.write1h : p.write5m) - p.cacheRead) / 1e6
            }
        }
        return (count, cost)
    }
}

/// "Nereden devam ederim": canlı, soğuk ve daha önceki oturumlar.
public struct ResumeReport: Equatable, Sendable {
    public var live: [SessionHeat] = []
    /// Son 24 saat, büyük.
    public var cold: [SessionHeat] = []
    /// Son 24 saatte dokunulmamış projelerin en son oturumu. Geçici oturumlar tek seferlik işlerdir, girmez.
    public var earlier: [SessionHeat] = []
    /// Bu haftanın tipik başlangıç context'i: yeni oturumun bedeli.
    public var newStart: Int?
    public var now: Date

    public init(_ all: [SessionHeat], now: Date, newStart: Int? = nil) {
        self.now = now
        self.newStart = newStart
        live = all.filter { $0.isWarm(at: now) }
        cold = all.filter { !$0.isWarm(at: now) && SessionHeat.recent($0, now) }
        let touched = Set(all.filter { now.timeIntervalSince($0.last) < SessionHeat.lookback }.map(\.project))
        var seen = Set<String>()
        earlier = all.filter { !touched.contains($0.project) && $0.project != ProjectName.temp }
            .sorted { ($0.last, $0.id) > ($1.last, $1.id) }
            .filter { seen.insert($0.project).inserted }
    }

    public var isEmpty: Bool { live.isEmpty && cold.isEmpty && earlier.isEmpty }
    public var coldCost: Double { cold.compactMap(\.resumeCost).reduce(0, +) }
}
