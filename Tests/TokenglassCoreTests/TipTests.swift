import Foundation
import Testing
@testable import TokenglassCore

@Suite struct TipTests {
    private let today = TodayTests()

    @Test func menuIkiSayiyiDaGosterir() {
        let busy = today.report(138, [100, 100, 100, 100, 100, 100, 100])
        #expect(busy.menuTip == "138 tokens ≈ $0.00 today\n↑ Busy day: 38% above your usual by now (tokens)")
        let calm = today.report(50, [100, 100, 100, 100, 100, 100, 100])
        #expect(calm.menuTip == "50 tokens ≈ $0.00 today\n↓ Quiet day: 50% below your usual by now (tokens)")
    }

    @Test func menuFiyatsiziSoyler() {
        var r = today.report(100, [100, 100, 100, 100, 100, 100, 100])
        r.today.unpricedMessages = 2
        #expect(r.menuTip == "100 tokens ≈ $0.00 today\n2 steps with unknown price, not included in $")
    }

    @Test func okYoksaYalnizSayilar() {
        for r in [today.report(100, [100, 100, 100, 100, 100, 100, 100]),
                  today.report(300, [100, 100, 100, 100, 100, 100, 100], hour: 14),
                  today.report(300, [100], history: 1)] {
            #expect(r.pace == nil || r.pace == .usual)
            #expect(!r.menuTip.contains("\n"))
        }
    }

    @Test func olaganYoksaAciklamaYok() {
        #expect(today.report(300, [100], history: 1).usualTip == nil)
        #expect(today.report(300, [100, 100, 100, 100, 100, 100, 100]).usualTip?.text
            == "Usual = median of your last 7 days up to this time: 100 tokens. From 15:00, within 25% of it counts as on pace.")
    }

    @Test(arguments: [(0.0, 10.0, "0%"), (0, 0, "0%"), (1, 1000, "<1%"), (1, 3, "33%"), (999, 1000, ">99%"), (10, 10, "100%")])
    func pay(part: Double, whole: Double, s: String) { #expect(TodayReport.share(part, of: whole) == s) }

    @Test func fiyatYoksaTutarPayiYok() {
        var r = today.report(100, [])
        r.today.cost = 0
        #expect(r.tip(for: r.projects[0]).text == "100% of today's tokens.")
    }

    private func at(_ day: Int, _ hour: Int, _ tokens: Int, project: String = "a") -> Message {
        // 9 Kasım 2026 pazartesi.
        let d = today.cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
        return Message(time: d, chatID: "s", isSubagent: false, project: "/Users/x/Documents/Projects/" + project,
                       model: "claude-opus-5-5", speed: "standard", tokens: TokenCounts(input: tokens))
    }
    private func moment(_ day: Int, _ hour: Int) -> Date { today.cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))! }

    @Test func haftaGunu() {
        let r = WeekReport(messages: [at(2, 9, 5), at(4, 9, 7), at(9, 9, 11)], now: moment(10, 12), calendar: today.cal)
        #expect(r.tip(for: r.days[0]).text == "This week: 11 ≈ $0.00.\nLast week: 5 ≈ $0.00.")
        #expect(r.tip(for: r.days[2]).text == "This week: not here yet.\nLast week: 7 ≈ $0.00.")
    }

    @Test func ritimKutusu() {
        let m = [at(9, 9, 5)], now = moment(10, 12)
        let r = RhythmReport(sessions: SessionReport(messages: m, limits: [], now: now), messages: m, now: now, calendar: today.cal)
        #expect(r.tip(day: 0, hour: 9) == Tip("Mon 09:00–10:00", "Usage in 1 of 4 quarter-hours."))
        #expect(r.tip(day: 1, hour: 12).text == "No usage.")
        #expect(r.tip(day: 1, hour: 13).text == "Not here yet.")
        #expect(r.tip(day: 1, hour: 23).title == "Tue 23:00–00:00")
    }

    @Test func bardakPayiKendiGununeGore() {
        let r = GlassReport(messages: [at(10, 9, 25), at(10, 9, 75, project: "b"), at(9, 9, 10)], now: moment(10, 12), calendar: today.cal)
        let a = r.projects.first { $0.name == "a" }!
        #expect(r.tip(for: a, \.today).text.contains("25% of all tokens today"))
        #expect(r.tip(for: a, \.yesterday).text.contains("100% of all tokens yesterday by this time"))
    }

    @Test func yarisBirikimli() {
        let m = [at(2, 9, 1), at(3, 9, 2), at(9, 9, 10), at(10, 9, 20)], now = moment(10, 12)
        let closed = HistoryReport.closedWeeks(messages: Array(m.prefix(2)), first: m[0].time, now: now, calendar: today.cal)
        let r = HistoryReport(closed: closed, messages: m, first: m[0].time, now: now, calendar: today.cal)
        let last = r.weeks.count - 1
        #expect(r.tip(week: last, day: 1).text == "\(r.weeks[last].name): 20, 30 since Monday.\n\(r.weeks[last - 1].name): 2, 3 since Monday.")
        #expect(r.tip(week: last, day: 2).text.hasPrefix("\(r.weeks[last].name): not here yet."))
        #expect(!r.tip(week: 0, day: 1).text.contains("\n"))
    }

    @Test(arguments: [(0, [Int]()), (1, [0]), (3, [0, 1, 2]), (9, [0, 4, 8])])
    func egriAdimlari(n: Int, marks: [Int]) {
        var s = WhyPageReport.Session(id: "s", project: "a", start: moment(10, 9))
        s.context = Array(0..<n)
        #expect(s.marks(limit: 3) == marks)
    }
}
