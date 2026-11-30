import Foundation
import Testing
@testable import TokenglassCore

@Suite struct HistoryTests {
    func cal(_ tz: String = "Europe/Istanbul") -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        return c
    }
    func at(_ s: String, _ n: Int) -> Message {
        Message(time: LogParser.date(s)!, chatID: "c", isSubagent: false, project: "/Users/x/Projects/a",
                model: "claude-opus-5-5", speed: "standard", tokens: TokenCounts(input: n))
    }
    func report(_ m: [Message], _ now: String, _ c: Calendar? = nil) -> HistoryReport {
        let c = c ?? cal(), now = LogParser.date(now)!, first = m.first?.time ?? now
        let monday = HistoryReport.monday(of: now, calendar: c)
        return HistoryReport(closed: HistoryReport.closedWeeks(messages: m.filter { $0.time < monday }, first: first, now: now, calendar: c),
                             messages: m, first: first, now: now, calendar: c)
    }
    let now = "2026-11-25T12:00:00Z"

    /// Sınırdaki mesajlar doğru haftaya; kapanmış hafta öncekinin tamamıyla kıyaslanır.
    @Test func haftalaraBolme() {
        let r = report([at("2026-11-01T21:00:00Z", 1), at("2026-11-08T20:59:59Z", 2), at("2026-11-08T21:00:00Z", 4),
                        at("2026-11-15T21:00:00Z", 8), at("2026-11-22T20:59:59.999Z", 16), at("2026-11-24T10:00:00Z", 32)], now)
        #expect(r.weeks.map(\.name) == ["Nov 2–8", "Nov 9–15", "Nov 16–22", "This week"])
        #expect(r.weeks.map(\.race.this.tokens.total) == [3, 4, 24, 32])
        #expect(r.weeks.map(\.race.lead) == [3, 1, 20, 24])
        #expect(r.weeks[2].race.thisLine.count == 29 && r.weeks[2].race.thisLine.last == .init(day: 7, tokens: 24))
        #expect(r.weeks[2].race.days.allSatisfy { $0.state == .past })
        #expect(!r.weeks[0].isPartial)
    }

    /// Bu hafta, tek başına hesaplanan yarışla aynı.
    @Test func buHaftaYarisla() {
        let m = [at("2026-11-18T12:00:00Z", 10), at("2026-11-24T10:00:00Z", 7)]
        #expect(report(m, now).weeks.last!.race == RaceReport(messages: m, now: LogParser.date(now)!, calendar: cal()))
    }

    @Test func eksikVeBosHafta() {
        let r = report([at("2026-11-04T10:00:00Z", 5), at("2026-11-12T10:00:00Z", 9), at("2026-11-25T10:00:00Z", 1)], now)
        #expect(r.weeks.map(\.isPartial) == [true, false, false, false])
        #expect((0..<4).map { r.headline($0) } == ["Records started that week", "The week before is incomplete",
                                                    "9 less than the week before", "No one was running last week"])
        #expect((0..<4).map { r.isComparable($0) } == [false, false, true, false])
    }

    @Test func tekHafta() {
        #expect(report([at("2026-11-24T10:00:00Z", 1)], now).headline(0) == "Records started this week")
        #expect(report([], now).headline(0) == "No usage this week")
        #expect(report([], now).weeks.count == 1)
        #expect(report([at("2026-11-18T10:00:00Z", 1)], now).headline(1) == "Last week is incomplete")
    }

    @Test func mansetler() {
        let r = report([at("2026-11-01T21:00:00Z", 5), at("2026-11-09T10:00:00Z", 5), at("2026-11-16T10:00:00Z", 8),
                        at("2026-11-23T10:00:00Z", 2)], now)
        #expect((0..<4).map { r.headline($0) } == ["First recorded week", "Same as the week before",
                                                    "3 more than the week before", "6 behind last week"])
        #expect(r.headline(2, lead: -7) == "7 less than the week before")
    }

    /// Panel cümlesi yarışla aynı sayı; kıyas yoksa "by now" eklenmez.
    @Test func panelCumlesi() {
        let old = at("2026-11-01T21:00:00Z", 5)
        #expect(report([old, at("2026-11-16T10:00:00Z", 8), at("2026-11-23T10:00:00Z", 2)], now).weekAnswer == "6 behind last week by now")
        #expect(report([old, at("2026-11-21T10:00:00Z", 8), at("2026-11-23T10:00:00Z", 2)], now).weekAnswer == "2 ahead of last week by now")
        #expect(report([old, at("2026-11-16T10:00:00Z", 8)], now).weekAnswer == "8 behind last week by now")
        #expect(report([old, at("2026-11-16T10:00:00Z", 8), at("2026-11-23T10:00:00Z", 8)], now).weekAnswer == "Neck and neck with last week")
        #expect(report([at("2026-11-18T10:00:00Z", 8), at("2026-11-23T10:00:00Z", 2)], now).weekAnswer == "Last week is incomplete")
        #expect(report([old, at("2026-11-23T10:00:00Z", 2)], now).weekAnswer == "No one was running last week")
        #expect(report([], now).weekAnswer == "No usage this week")
    }

    @Test func varsayilanGun() {
        let r = report([at("2026-11-16T10:00:00Z", 1), at("2026-11-20T10:00:00Z", 9), at("2026-11-21T10:00:00Z", 9)], now)
        #expect(r.weeks[0].defaultDay == 4 && r.weeks[1].defaultDay == 2)
    }

    /// 25 saatlik gün (Berlin, 25 Ekim) haftaları kaydırmaz; ay ve yıl sınırı adda.
    @Test func saatVeAySinirlari() {
        let r = report([at("2026-10-19T00:00:00Z", 1), at("2026-10-25T22:59:59Z", 3), at("2026-10-25T23:00:00Z", 5)],
                       "2027-01-05T00:00:00Z", cal("Europe/Berlin"))
        #expect(r.weeks[0].race.this.tokens.total == 4 && r.weeks[1].race.this.tokens.total == 5)
        #expect(r.weeks[1].name == "Oct 26–Nov 1" && r.weeks[10].name == "Dec 28–Jan 3" && r.weeks.count == 12)
    }
}
