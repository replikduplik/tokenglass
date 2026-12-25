import Foundation
import Testing
@testable import TokenglassCore

@Suite struct RecapTests {
    func cal(_ tz: String = "Europe/Istanbul") -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        return c
    }
    let monday = "2026-11-30T09:00:00Z"
    func d(_ s: String) -> Date { LogParser.date(s)! }
    func m(_ s: String, _ n: Int, _ p: String = "a", model: String = "claude-opus-5-5") -> Message {
        Message(time: d(s), chatID: "c", isSubagent: false, project: "/Users/x/Projects/\(p)", model: model, speed: "standard", tokens: TokenCounts(input: n))
    }
    func report(_ list: [Message], now: String? = nil, activity: [String]? = nil, _ c: Calendar? = nil) -> RecapReport {
        RecapReport(messages: list, activity: activity?.map(d) ?? list.map(\.time), now: d(now ?? monday), calendar: c ?? cal())
    }
    let old = "2026-10-01T10:00:00Z"

    /// All of last week, without this week or anything older. Sunday 23:59 is last week's, Monday 00:00 this week's.
    @Test func bounds() {
        let r = report([m("2026-11-15T20:59:59Z", 1), m("2026-11-15T21:00:00Z", 2), m("2026-11-22T21:00:00Z", 4),
                        m("2026-11-29T20:59:59Z", 8), m("2026-11-29T21:00:00Z", 16)])
        #expect(r.before.tokens.total == 2 && r.last.tokens.total == 12 && r.days == [4, 0, 0, 0, 0, 0, 8])
        #expect(r.busiest == 6 && r.activeDays == 2 && r.range == "Nov 23–29" && r.isMonday)
    }

    @Test func theTopProjectIsByCost() {
        let r = report([m("2026-11-24T10:00:00Z", 9_000_000, "busy", model: "claude-new-9"), m("2026-11-24T10:00:00Z", 1_000_000, "costly")])
        #expect(r.topProject == "costly" && r.topCost == 4 && r.last.unpricedMessages == 1)
    }

    @Test(arguments: [(40, 100, "60% below the week before (100)"), (150, 100, "50% above the week before (100)"),
                      (100, 100, "Same as the week before (100)"), (1, 1000, "99% below the week before (1k)"),
                      (200, 100, "2.0× the week before (100)"), (1234, 100, "12× the week before (100)"), (5, 0, "No usage the week before")])
    func comparison(last: Int, before: Int, text: String) {
        #expect(report([m("2026-11-24T10:00:00Z", last), m("2026-11-17T10:00:00Z", before)],
                       activity: [old, "2026-11-24T10:00:00Z"]).comparison == text)
    }

    /// If recording began in the middle of the week, no unfair percentage is written.
    @Test func aPartialWeek() {
        #expect(report([m("2026-11-18T10:00:00Z", 10), m("2026-11-24T10:00:00Z", 20)]).comparison == "The week before is incomplete")
        #expect(report([m("2026-11-25T10:00:00Z", 20)]).comparison == "Records started that week")
        #expect(report([m("2026-11-16T10:00:00Z", 10), m("2026-11-24T10:00:00Z", 20)]).comparison == "2.0× the week before (10)")
    }

    @Test func streak() {
        let days = ["2026-11-27", "2026-11-28", "2026-11-29"].map { $0 + "T10:00:00Z" }
        // Today is still empty: the streak counts from yesterday, with a "+" because it reaches back to the first record.
        let r = report([], activity: days)
        #expect(r.streak == 3 && r.streakIsMinimum && r.activity == "Active 0 of 7 days · 3+ days in a row")
        let full = report([], activity: [old] + days + ["2026-11-30T08:00:00Z"])
        #expect(full.streak == 4 && !full.streakIsMinimum && full.activity.hasSuffix("· 4 days in a row"))
        #expect(report([], activity: [old, "2026-11-28T10:00:00Z"]).streak == 0)
        #expect(report([], activity: [old, "2026-11-29T10:00:00Z"]).activity == "Active 0 of 7 days")
        // The future doesn't count.
        #expect(report([], activity: [old, "2026-11-30T10:00:00Z"]).streak == 0)
    }

    @Test func tuesdayAndANewMonth() {
        let r = report([], now: "2026-12-08T09:00:00Z")
        #expect(!r.isMonday && r.range == "Nov 30–Dec 6" && r.dayKey == "2026-12-08")
    }

    /// Berlin's 25-hour Sunday, October 25: day and streak don't shift.
    @Test func clockChange() {
        let r = report([m("2026-10-24T22:00:00Z", 1), m("2026-10-25T22:59:59Z", 2), m("2026-10-25T23:00:00Z", 4)],
                       now: "2026-10-26T10:00:00Z", activity: [old, "2026-10-24T10:00:00Z", "2026-10-25T22:59:59Z", "2026-10-26T09:00:00Z"], cal("Europe/Berlin"))
        #expect(r.days == [0, 0, 0, 0, 0, 0, 3] && r.streak == 3)
    }

    @Test func quarterHoursFromTheStore() throws {
        let s = Sandbox()
        try s.write("p/a.jsonl", msg("a", t: "2026-11-10T10:00:01Z") + msg("b", t: "2026-11-10T10:14:59Z") + msg("c", t: "2026-11-10T10:15:00Z"))
        try s.scan()
        #expect(try s.store.activity() == [d("2026-11-10T10:00:00Z"), d("2026-11-10T10:15:00Z")])
    }
}
