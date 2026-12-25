import Foundation
import Testing
@testable import TokenglassCore

@Suite struct RhythmTests {
    func cal(_ tz: String = "Europe/Istanbul") -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        return c
    }
    /// The week of November 23; `day` 0 = Monday, hours are local.
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0, tokens: Int = 1, week: Int = 0) -> Message {
        let c = cal()
        let t = c.date(from: DateComponents(year: 2026, month: 11, day: 23 + day + week * 7, hour: hour, minute: minute))!
        return Message(time: t, chatID: "c", isSubagent: false, project: nil, model: "claude-opus-5-5", speed: "standard",
                       tokens: TokenCounts(input: tokens))
    }
    func report(_ m: [Message], day: Int = 6, hour: Int = 23, limits: [LimitEvent] = []) -> RhythmReport {
        let c = cal(), m = m.sorted { $0.time < $1.time }, now = at(day, hour).time
        return RhythmReport(sessions: SessionReport(messages: m, limits: limits, now: now, calendar: c), messages: m, now: now, calendar: c)
    }

    /// One busy day isn't a habit: many tokens, but the number of days is 1.
    @Test func dayCount() {
        let r = report([at(5, 18, tokens: 9_000_000)] + (0..<5).map { at($0, 9) })
        #expect(r.this.days[18] == 1 && r.this.days[9] == 5 && r.this.slots == 6)
    }

    @Test func quarters() {
        let r = report([at(0, 9, 0), at(0, 9, 14), at(0, 9, 15), at(0, 9, 59), at(0, 10, 0)])
        #expect(r.this.quarters[0][9] == 3 && r.this.quarters[0][10] == 1)
    }

    /// Weeks, the future and the bounds don't mix.
    @Test func bounds() {
        let r = report([at(0, 0), at(6, 23, 59, week: -1), at(0, 0, week: -1), at(6, 23, 59, week: -2), at(3, 12, 1)], day: 3, hour: 12)
        #expect(r.this.slots == 1 && r.this.quarters[0][0] == 1 && r.last.slots == 2)
        #expect(r.elapsedSlots == 85 && r.subtitle == "Used in 1 of 85 hour slots so far, 2 of 168 last week.")
    }

    func days(_ hours: [Int], _ n: Int = 3, week: Int = 0) -> [Message] { hours.flatMap { h in (0..<n).map { at($0, h, week: week) } } }

    @Test func headlines() {
        #expect(report(days([9, 10, 11, 12, 20, 21])).headline == "Mostly 9–13 and 20–22")
        #expect(report(days([9, 13, 18])).headline == "Mostly 9–10, 13–14 and 18–19")
        #expect(report(days([23])).headline == "Mostly 23–24")
        #expect(report(days([1, 4, 7, 10])).headline == "No set hours") // four blocks
        #expect(report(days([9], 2)).headline == "No set hours")
        #expect(report([]).headline == "No usage yet this week")
    }

    /// Exactly half is enough, less is not.
    @Test func coverageThreshold() {
        #expect(report(days([9]) + [at(0, 1), at(0, 3), at(0, 5)]).headline == "Mostly 9–10")
        #expect(report(days([9]) + [at(0, 1), at(0, 3), at(0, 5), at(0, 7)]).headline == "No set hours")
    }

    @Test func startOfTheWeek() {
        let last = days([9, 10], week: -1)
        #expect(report(last + [at(0, 9)], day: 2).headline == "Last week: mostly 9–11")
        #expect(report(last + [at(0, 9)], day: 2).headlineIsLastWeek && !report([], day: 0).headlineIsLastWeek)
        #expect(!report(last, day: 6).headlineIsLastWeek)
        #expect(report(last + [at(0, 9)], day: 3).headline == "No set hours")
        #expect(report(last + days([14]), day: 2).headline == "Mostly 14–15")
        #expect(report([at(0, 9, week: -1)], day: 0).headline == "Last week: no set hours")
        #expect(report([at(0, 9)], day: 0).headline == "Too early to tell")
    }

    @Test func windowLine() {
        #expect(report([at(0, 9)]).windowText == "1 five-hour window (estimated), 0 last week. No rate limits hit.")
        let limit = LimitEvent(at: at(0, 10).time, resetsAt: at(0, 13).time)
        let r = report([at(0, 9), at(0, 9, week: -1)], limits: [limit])
        #expect(r.limited == 1 && r.windowText == "1 five-hour window (estimated), 1 last week. Rate limited 1 time this week.")
    }

    /// Berlin, October 25: the repeated 02:00 is one slot and the week's bounds don't shift.
    @Test func clockChange() {
        let c = cal("Europe/Berlin"), now = LogParser.date("2026-10-26T00:00:00Z")!
        let m = ["2026-10-25T00:30:00Z", "2026-10-25T01:30:00Z", "2026-10-25T23:00:00Z"].map {
            Message(time: LogParser.date($0)!, chatID: "c", isSubagent: false, project: nil, model: "claude-opus-5-5", speed: "standard",
                    tokens: TokenCounts(input: 1))
        }
        let r = RhythmReport(sessions: SessionReport(messages: m, limits: [], now: now, calendar: c), messages: m, now: now, calendar: c)
        #expect(r.last.quarters[6][2] == 1 && r.this.quarters[0][0] == 1)
    }
}
