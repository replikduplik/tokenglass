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

    @Test func bounds() {
        // 2026-11-25, Wednesday 15:00 local
        let r = WeekReport(messages: [
            at("2026-11-15T20:59:59Z", 1),      // Sunday two weeks ago, 23:59
            at("2026-11-15T21:00:00Z", 10),     // last Monday 00:00
            at("2026-11-22T20:59:59Z", 100),    // last Sunday 23:59
            at("2026-11-22T21:00:00Z", 1000),   // this Monday 00:00
            at("2026-11-25T11:59:00Z", 10_000), // today
            at("2026-11-25T12:01:00Z", 5),      // the future
        ], now: LogParser.date("2026-11-25T12:00:00Z")!, calendar: cal())
        #expect(r.days.map(\.last.tokens.input) == [10, 0, 0, 0, 0, 0, 100])
        #expect(r.days.map(\.this.tokens.input) == [1000, 0, 10_000, 0, 0, 0, 0])
        #expect(r.days.map(\.isFuture) == [false, false, false, true, true, true, true])
        #expect(r.this.tokens.input == 11_000 && r.last.tokens.input == 110 && r.peak == 10_000)
    }

    /// Monday, whatever day the system starts its weeks on; Sunday is the last day of the week.
    @Test(arguments: [1, 2, 7], ["2026-11-22T21:00:00Z", "2026-11-29T20:59:00Z"])
    func weeksStartOnMonday(first: Int, now: String) {
        #expect(WeekReport.start(for: LogParser.date(now)!, calendar: cal(first: first)) == LogParser.date("2026-11-15T21:00:00Z"))
    }

    /// A week in which the clocks change (Berlin, October 25, 2026, a 25-hour day).
    @Test func clockChange() {
        let r = WeekReport(messages: [at("2026-10-25T22:59:00Z", 1), at("2026-10-25T23:00:00Z", 2)],
                           now: LogParser.date("2026-10-27T12:00:00Z")!, calendar: cal("Europe/Berlin"))
        #expect(r.days[6].last.tokens.input == 1 && r.days[0].this.tokens.input == 2)
    }

    /// On every day of 2026: `start` is the start of a Monday, and `now` falls in that week.
    /// Only the first and last second of a day are tried: an hour lost or gained shows there first.
    /// Lord_Howe shifts by half an hour; in Santiago, Havana and Beirut the clocks change at midnight.
    @Test(arguments: ["Europe/Istanbul", "Europe/Berlin", "Australia/Lord_Howe",
                      "America/Santiago", "America/Havana", "Asia/Beirut"])
    func theStartOfTheWeekIsRightOnEveryDay(tz: String) {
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
