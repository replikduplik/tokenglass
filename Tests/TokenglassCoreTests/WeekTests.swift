import Foundation
import Testing
@testable import TokenglassCore

@Suite struct WeekTests {
    func cal(_ tz: String = "Europe/Istanbul", first: Int = 1) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        c.firstWeekday = first
        return c
    }
    func at(_ s: String, _ n: Int) -> Message {
        Message(time: LogParser.date(s)!, chatID: "s", isSubagent: false, project: nil,
                model: "claude-opus-5-5", speed: "standard", tokens: TokenCounts(input: n))
    }

    @Test func sinirlar() {
        // 2026-11-25 çarşamba 15:00 yerel
        let r = WeekReport(messages: [
            at("2026-11-15T20:59:59Z", 1),      // iki hafta önce pazar 23:59
            at("2026-11-15T21:00:00Z", 10),     // geçen pazartesi 00:00
            at("2026-11-22T20:59:59Z", 100),    // geçen pazar 23:59
            at("2026-11-22T21:00:00Z", 1000),   // bu pazartesi 00:00
            at("2026-11-25T11:59:00Z", 10_000), // bugün
            at("2026-11-25T12:01:00Z", 5),      // gelecek
        ], now: LogParser.date("2026-11-25T12:00:00Z")!, calendar: cal())
        #expect(r.days.map(\.last.tokens.input) == [10, 0, 0, 0, 0, 0, 100])
        #expect(r.days.map(\.this.tokens.input) == [1000, 0, 10_000, 0, 0, 0, 0])
        #expect(r.days.map(\.isFuture) == [false, false, false, true, true, true, true])
        #expect(r.this.tokens.input == 11_000 && r.last.tokens.input == 110 && r.peak == 10_000)
    }

    /// Sistemde hafta hangi gün başlarsa başlasın pazartesi; pazar haftanın son günü.
    @Test(arguments: [1, 2, 7], ["2026-11-22T21:00:00Z", "2026-11-29T20:59:00Z"])
    func haftaPazartesiBaslar(first: Int, now: String) {
        #expect(WeekReport.start(for: LogParser.date(now)!, calendar: cal(first: first)) == LogParser.date("2026-11-15T21:00:00Z"))
    }

    /// Saat değişen hafta (Berlin, 25 Ekim 2026, 25 saatlik gün).
    @Test func saatDegisimi() {
        let r = WeekReport(messages: [at("2026-10-25T22:59:00Z", 1), at("2026-10-25T23:00:00Z", 2)],
                           now: LogParser.date("2026-10-27T12:00:00Z")!, calendar: cal("Europe/Berlin"))
        #expect(r.days[6].last.tokens.input == 1 && r.days[0].this.tokens.input == 2)
    }

    /// 2026'nın her gününde: start bir pazartesinin gün başı ve `now` bu haftaya düşer.
    /// Only the first and last second of a day are tried: an hour lost or gained shows there first.
    /// Lord_Howe yarım saat kayar; Santiago, Havana ve Beirut'ta saat gece yarısı değişir.
    @Test(arguments: ["Europe/Istanbul", "Europe/Berlin", "Australia/Lord_Howe",
                      "America/Santiago", "America/Havana", "Asia/Beirut"])
    func haftaBasiHerGunTutar(tz: String) {
        let c = cal(tz, first: 7)
        let yearStart = LogParser.date("2026-01-01T00:00:00Z")!
        var bad: [Date] = [], days: [DateInterval] = []
        while days.count < 365 { days.append(c.dateInterval(of: .day, for: days.last?.end ?? yearStart)!) }
        for now in days.flatMap({ [$0.start, $0.end - 1] }) {
            let start = WeekReport.start(for: now, calendar: c)
            let ok = c.component(.weekday, from: start) == 2
                && c.startOfDay(for: start) == start
                && c.adding(days: 7, to: start) <= now
                && c.adding(days: 14, to: start) > now
            if !ok { bad.append(now) }
        }
        #expect(bad.isEmpty, "\(bad.count) bad moments, first: \(bad.prefix(3))")
    }
}
