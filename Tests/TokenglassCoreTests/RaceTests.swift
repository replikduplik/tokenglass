import Foundation
import Testing
@testable import TokenglassCore

@Suite struct RaceTests {
    func cal(_ tz: String = "Europe/Istanbul") -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        return c
    }
    func at(_ s: String, _ n: Int, chat: String = "c", p: String = "a") -> Message {
        Message(time: LogParser.date(s)!, chatID: chat, isSubagent: false, project: "/Users/x/Projects/\(p)",
                model: "claude-opus-5-5", speed: "standard", tokens: TokenCounts(input: n))
    }
    let now = LogParser.date("2026-11-25T12:00:00Z")! // Wednesday 15:00 local

    /// The race is with this very moment of last week; the total is all of last week.
    @Test func comparesWithTheSameMoment() {
        let r = RaceReport(messages: [at("2026-11-18T12:00:00Z", 10), at("2026-11-18T12:00:01Z", 100), at("2026-11-24T10:00:00Z", 7)],
                           now: now, calendar: cal())
        #expect(r.lastSoFar == 10 && r.last.tokens.total == 110 && r.lead == -3)
    }

    @Test func lines() {
        let r = RaceReport(messages: [at("2026-11-15T21:00:00Z", 1), at("2026-11-16T04:00:00Z", 2), at("2026-11-22T20:59:59Z", 4),
                                      at("2026-11-25T11:59:00Z", 8)], now: now, calendar: cal())
        #expect(r.lastLine.count == 29 && r.lastLine[0].tokens == 1 && r.lastLine[1].tokens == 1 && r.lastLine[2].tokens == 3)
        #expect(r.lastLine.last == .init(day: 7, tokens: 7))
        #expect(r.thisLine.last == .init(day: 2.625, tokens: 8) && r.thisLine.count == 12)
        #expect(zip(r.lastLine, r.lastLine.dropFirst()).allSatisfy { $0.tokens <= $1.tokens })
        #expect(r.days.map(\.state) == [.past, .past, .today, .future, .future, .future, .future])
    }

    @Test func dayDetails() {
        let t = "2026-11-24T10:00:00Z"
        let d = RaceReport(messages: [at(t, 1, chat: "1", p: "few"), at(t, 5, chat: "2", p: "many"), at(t, 5, chat: "2", p: "many")],
                           now: now, calendar: cal()).days[1]
        #expect(d.chats == 2 && d.projects.map(\.name) == ["many", "few"] && d.this.tokens.total == 11)
    }

    /// On a 25-hour day (Berlin, October 25) the position doesn't go past 7 and the week doesn't shift.
    @Test func clockChange() {
        let r = RaceReport(messages: [at("2026-10-25T22:59:59Z", 3), at("2026-10-25T23:00:00Z", 5)],
                           now: LogParser.date("2026-10-26T00:00:00Z")!, calendar: cal("Europe/Berlin"))
        #expect(r.last.tokens.total == 3 && r.this.tokens.total == 5 && r.lastLine.last!.tokens == 3)
    }

    @Test func exactlyAtTheStartOfMonday() {
        let r = RaceReport(messages: [], now: LogParser.date("2026-11-22T21:00:00Z")!, calendar: cal())
        #expect(r.thisLine == [.init(day: 0, tokens: 0)] && r.days[0].state == .today && r.days[1].state == .future)
    }

    @Test(arguments: [(0, [0]), (1, [0, 1]), (611, [0, 200, 400, 600]), (499, [0, 100, 200, 300, 400]), (500, [0, 200, 400]),
                      (7_800_000, [0, 2_000_000, 4_000_000, 6_000_000])])
    func axis(top: Int, want: [Int]) { #expect(RaceReport.ticks(upTo: top) == want) }
}
