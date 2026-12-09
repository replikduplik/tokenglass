import Foundation
import Testing
@testable import TokenglassCore

@Suite struct RhythmPageTests {
    func cal(_ tz: String = "Europe/Istanbul") -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        return c
    }
    /// Gün 0 = 29 Kasım 2026 pazar; `ago` gün önce.
    func at(_ ago: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal().date(from: DateComponents(year: 2026, month: 11, day: 29 - ago, hour: hour, minute: minute))!
    }
    func fill(_ ago: Int, _ a: Int, _ b: Int) -> [Date] { (a * 4..<b * 4).map { at(ago, $0 / 4, $0 % 4 * 15) } }
    /// Her gün aynı saatler; haftanın günü 0 = pazartesi.
    func daily(_ hours: [Range<Int>], days: Int = 40, on: (Int) -> Bool = { _ in true }) -> [Date] {
        (0..<days).filter { on((6 - $0 % 7) % 7) }.flatMap { d in hours.flatMap { fill(d, $0.lowerBound, $0.upperBound) } }
    }
    func report(_ t: [Date], limits: [Date] = [], first: Date? = nil) -> RhythmPageReport {
        RhythmPageReport(times: t, first: first ?? t.min(), limited: limits, now: at(0, 23, 59), calendar: cal())
    }
    func shown(_ hours: Range<Int>...) -> RhythmProfile? { report(daily(hours)).profile }

    @Test func claudeAtWorkParalelBirKezSayilir() {
        let t = fill(0, 9, 10)
        let r = RhythmPageReport(times: t, first: t.min(), limited: [], turns: [
            at(0, 9, 0)...at(0, 9, 30), at(0, 9, 20)...at(0, 9, 40), // üst üste: 40 dk
            at(3, 10, 0)...at(3, 12, 5),                             // 2 sa 5 dk
            at(7, 10, 0)...at(7, 11, 0),                             // yedi günün dışında
        ], now: at(0, 23, 59), calendar: cal())
        #expect(r.claudeWork == "2h 45m")
        #expect(report(t).claudeWork == nil)
        #expect(RhythmPageReport.minutes(120) == "2h" && RhythmPageReport.minutes(5) == "5m")
    }

    /// Havana'da 8 Mart 2026 pazar 01:00'de başlar; geriye sayılan günler yine gece yarısından başlamalı.
    @Test func gunBasiSaatDegisiminde() {
        let c = cal("America/Havana"), now = LogParser.date("2026-03-08T12:00:00Z")!
        for d in [RhythmPageReport.weekStart(now: now, calendar: c), RhythmPageReport.from(now: now, calendar: c)] {
            #expect(c.dateComponents([.hour, .minute], from: d) == DateComponents(hour: 0, minute: 0))
        }
    }

    @Test func tekDonem() {
        #expect(shown(5..<8) == .dawnPatrol)
        #expect(shown(8..<12) == .coffeeCoder)
        #expect(shown(12..<14) == .lunchBreaker)
        #expect(shown(13..<17) == .afternoonEngine)
        #expect(shown(18..<21) == .secondWind)
        #expect(shown(22..<24, 0..<1) == .nightOwl)
        #expect(shown(2..<4) == .graveyardShift)
        #expect(shown(9..<16) == .officeHours)
        #expect(shown(6..<17) == .marathoner) // sekiz saat kesintisiz, düzenden önce gelir
        #expect(shown(0..<24) == .roundTheClock)
    }

    @Test func ikiDonem() {
        #expect(shown(9..<12, 20..<23) == .doubleShift)
        #expect(shown(5..<7, 22..<24) == .bookends)
        #expect(shown(9..<12, 22..<24) == .splitPersonality)
        #expect(shown(8..<11, 15..<18) == .siestaCoder)
        #expect(shown(5..<8, 18..<21) == .sunriseSunset)
        #expect(shown(13..<16, 22..<24) == .nightCap)
        #expect(shown(18..<20, 0..<3) == .vampireHours)
    }

    @Test func haftaVeYogunluk() {
        func week(_ d: Set<Int>) -> RhythmProfile? { report(daily([9..<12], on: d.contains)).profile }
        #expect(week([5, 6]) == .weekendWarrior)
        #expect(week([6]) == .sundayPanicker)
        #expect(week([0]) == .mondayHero)
        #expect(week([4]) == .fridayDeployer)
        #expect(report([at(0, 9), at(39, 9)]).profile == .justVisiting)
    }

    /// Tek saatlik boşluk birleşir, üç saat ayırır; küçük dönem dörtte birden azsa atılır.
    @Test func donemKurallari() {
        #expect(report(daily([9..<11, 12..<14])).periods == [9..<14])
        #expect(report(daily([9..<11, 14..<16])).periods == [9..<11, 14..<16])
        #expect(report(daily([9..<11, 13..<15])).periods == [9..<15])
        #expect(report(daily([9..<18, 21..<23])).periods == [9..<18])
        #expect(report(daily([22..<24, 0..<2])).periods == [22..<26])
    }

    /// Gece yarısını aşan dönem haritada iki parçadır.
    @Test func parcalar() {
        #expect(report(daily([22..<24, 0..<2])).marks == [0..<2, 22..<24])
        #expect(report(daily([0..<24])).marks == [0..<24])
    }

    @Test func gecmisAz() {
        let r = report(daily([9..<12], days: 13))
        #expect(r.profile == nil && r.headline == "Getting to know you" && r.why == nil && r.marks.isEmpty)
        #expect(r.line == "Your profile takes shape after 14 days. 13 so far.")
        #expect(report(daily([9..<12], days: 14)).profile == .coffeeCoder)
        let e = report([])
        #expect(e.headline == "No usage in the last 4 weeks" && e.why == nil && !e.hasUsage && e.weekHeadline == "Last 7 days: no usage")
        #expect(report([], first: at(90, 9)).headline == "No usage in the last 4 weeks")
        #expect(report([at(60, 9)]).headline == "No usage in the last 4 weeks")
    }

    /// Bir günlük sapma profili değiştirmez; Usual ve kanıt gösterilen profilden gelir.
    @Test func sakin() {
        let t = daily([9..<12, 20..<23]) + fill(1, 0, 24)
        let r = report(t)
        #expect(r.profile == .doubleShift && r.periods == [9..<12, 20..<23])
    }

    @Test func kanit() {
        let end = " Just for fun. It changes when your hours do."
        #expect(report(daily([9..<12, 20..<23])).why == Tip("Why Double Shift?", "Over the last 4 weeks you mostly start around 09:00, then come back around 20:00." + end))
        #expect(report(daily([18..<20, 0..<3])).why?.text == "Over the last 4 weeks you mostly start around 18:00, then come back around 00:00." + end)
        #expect(report(daily([22..<24, 0..<2])).why?.text == "Over the last 4 weeks you mostly used Claude from 22:00 to 02:00." + end)
        #expect(report(daily([9..<12], days: 20)).why?.text == "Over the last 20 days you mostly used Claude from 09:00 to 12:00." + end)
        #expect(report(daily([9..<12], on: [5, 6].contains)).why?.text == "Over the last 4 weeks, 100% of your time was on weekends." + end)
        #expect(report(daily([0..<24])).why?.text == "Over the last 4 weeks your usual hours cover 24 of the 24 hours in a day." + end)
        #expect(report([at(0, 9), at(39, 9)]).why?.text == "Over the last 4 weeks you used Claude for 15m in total." + end)
    }

    @Test func harita() {
        let r = report([at(0, 9), at(0, 9, 14), at(0, 9, 15), at(7, 9), at(28, 9), at(27, 10)], first: at(60, 9))
        #expect(r.map[6][9] == 2 && r.map[0][10] == 1 && r.map.joined().reduce(0, +) == 3)
        #expect(r.averages[6] == 1 && r.averages[0] == 0) // 3 çeyrek / 4 pazar
        #expect(r.occurrences == [4, 4, 4, 4, 4, 4, 4])
        #expect(r.tip(day: 6, hour: 9) == Tip("Sun 09:00–10:00", "You were here on 2 Sundays in the last 4 weeks."))
        #expect(r.tip(day: 0, hour: 10).text == "You were here on 1 Monday in the last 4 weeks.")
        #expect(r.tip(day: 4, hour: 0) == Tip("Fri 00:00–01:00 (Thu night)", "Not once in the last 4 weeks."))
        #expect(r.tip(day: 0, hour: 4).title == "Mon 04:00–05:00 (Sun night)" && r.tip(day: 0, hour: 5).title == "Mon 05:00–06:00")
        #expect(report(daily([9..<12])).tip(day: 4, hour: 9).text == "You were here every Friday in the last 4 weeks.")
        let short = report(daily([9..<12], days: 8))
        #expect(short.tip(day: 6, hour: 9).text == "You were here every Sunday so far." && short.tip(day: 5, hour: 9).text == "You were here on 1 Saturday so far.")
        #expect(short.tip(day: 6, hour: 8).text == "Not once so far.")
        #expect(report(daily([9..<12], days: 3)).occurrences == [0, 0, 0, 0, 1, 1, 1])
        #expect(report(daily([9..<12], days: 3)).tip(day: 0, hour: 9).text == "No Mondays recorded yet.")
    }

    @Test func yediGun() {
        let full = daily([9..<11], days: 7), before = (7..<14).flatMap { fill($0, 9, 10) }
        let r = report(full + before)
        #expect(r.days[9] == 7 && r.days[10] == 7 && r.before?[9] == 7 && r.before?[10] == 0)
        #expect(r.weekHeadline == "Last 7 days: 14h, 7h more than the 7 days before")
        #expect(r.tip(hour: 10) == Tip("10:00–11:00", "You were here every day this past week. The week before: none."))
        // Önceki yedi günün kaydı eksikse kıyas yok.
        let short = report(full + fill(12, 9, 10))
        #expect(short.before == nil && short.weekHeadline == "Last 7 days: 14h" && short.tip(hour: 9).text == "You were here every day this past week.")
        #expect(short.tip(hour: 20).text == "Not once this past week.")
        #expect(report([at(0, 9)] + before).tip(hour: 9).text == "You were here on 1 day this past week. The week before: 7 days.")
        #expect(report(fill(0, 9, 10) + fill(1, 9, 10) + [at(8, 9)], first: at(60, 9)).tip(hour: 9).text == "You were here on 2 days this past week. The week before: 1 day.")
        #expect(report(full, first: at(60, 9)).weekHeadline == "Last 7 days: 14h, none the 7 days before")
        #expect(report(before).weekHeadline == "Last 7 days: no usage, 7h the 7 days before")
        #expect(report(full + (7..<14).flatMap { fill($0, 9, 11) }).weekHeadline == "Last 7 days: 14h, same as the 7 days before")
    }

    /// Önceki yedi gün aynı ana kadar sayılır.
    @Test func ayniAn() {
        let t = daily([9..<11], days: 14)
        let r = RhythmPageReport(times: t, first: t.min(), limited: [], now: at(0, 9, 20), calendar: cal())
        #expect(r.days[9] == 7 && r.days[10] == 6 && r.before?[10] == 6)
        #expect(r.weekHeadline == "Last 7 days: 12h 30m, same as the 7 days before")
    }

    @Test func uzunVeGece() {
        let r = report(fill(3, 22, 24) + fill(2, 0, 1) + fill(1, 12, 13))
        #expect(r.longest == "3h" && r.late == "3h, 75% of your time")
        #expect(r.longestTip?.text == "Thu 26 Nov 22:00 to Fri 27 Nov 01:00. A pause of up to 15 minutes doesn't end a stretch.")
        let day = report(fill(1, 9, 11) + [at(1, 11, 15)])
        #expect(day.longest == "2h 30m" && day.late == "none")
        #expect(day.longestTip?.text == "Sat 28 Nov, 09:00–11:30. A pause of up to 15 minutes doesn't end a stretch.")
        #expect(report(fill(1, 9, 11) + [at(1, 11, 30)]).longest == "2h")
        #expect(report([]).longest == nil)
    }

    @Test func limit() {
        #expect(report(daily([9..<12]), limits: [at(6, 0), at(7, 23), at(1, 9)]).limitText == "Rate limited 2 times")
        #expect(report(daily([9..<12]), limits: [at(8, 9)]).limitText == nil)
    }

    /// Laf ve ad her profilde var ve tek; 24 profil.
    @Test func laflar() {
        #expect(RhythmProfile.allCases.count == 24 && Set(RhythmProfile.allCases.map(\.line)).count == 24)
    }

    /// Berlin: yazdan kışa geçişte tekrarlanan 02:00 tek saat, gün sayısı kaymaz.
    @Test func saatDegisimi() {
        let c = cal("Europe/Berlin"), now = LogParser.date("2026-10-26T12:00:00Z")!
        let t = ["2026-10-25T00:30:00Z", "2026-10-25T01:30:00Z", "2026-10-25T23:00:00Z"].map { LogParser.date($0)! }
        let r = RhythmPageReport(times: t, first: t.min(), limited: [], now: now, calendar: c)
        #expect(r.map[6][2] == 1 && r.map[0][0] == 1 && r.span == 2)
    }
}
