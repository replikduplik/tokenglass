import Foundation
import Testing
@testable import TokenglassCore

@Suite struct SessionTests {
    var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return c
    }
    let now = LogParser.date("2026-11-25T12:00:00Z")!
    func d(_ s: String) -> Date { LogParser.date(s)! }
    func at(_ s: String) -> Message {
        Message(time: d(s), chatID: "s", isSubagent: false, project: nil, model: "claude-opus-5-5",
                speed: "standard", tokens: TokenCounts(input: 1_000_000))
    }

    /// A session that crosses midnight counts on the day it began; one from Sunday into Monday stays in last week.
    @Test func countedOnTheDayItBegan() {
        let r = SessionReport(messages: [at("2026-11-22T20:00:00Z"), at("2026-11-22T22:00:00Z"),
                                         at("2026-11-23T01:00:00Z")], limits: [], now: now, calendar: cal)
        #expect(r.days.map(\.last.count) == [0, 0, 0, 0, 0, 0, 1])
        #expect(r.days.map(\.this.count) == [1, 0, 0, 0, 0, 0, 0])
        #expect(r.days[6].last[0].summary.cost == 8)
    }

    @Test func theFutureIsNotCounted() {
        let r = SessionReport(messages: [at("2026-11-25T11:00:00Z"), at("2026-11-25T18:00:00Z")], limits: [], now: now, calendar: cal)
        #expect(r.thisCount == 1 && r.lastCount == 0 && r.days[3].isFuture && !r.days[2].isFuture)
    }

    @Test func limitedSessionsAreCounted() {
        let l = LimitEvent(at: d("2026-11-24T09:00:00Z"), resetsAt: d("2026-11-24T10:00:00Z"))
        let r = SessionReport(messages: [at("2026-11-24T06:00:00Z"), at("2026-11-24T10:30:00Z")], limits: [l], now: now, calendar: cal)
        #expect(r.thisLimited == 1 && r.thisCount == 2 && r.days[1].this[0].end == l.resetsAt)
    }

    /// Sessions built from the anchor must equal those built from the whole history.
    @Test func theAnchorKeepsTheChain() throws {
        let s = Sandbox()
        let base = d("2026-11-10T00:00:00Z").timeIntervalSince1970
        let hours = [0.0, 4, 8, 20, 24, 28, 32, 35, 39, 52, 56, 59]
        let f = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        try s.write("p/s.jsonl", hours.enumerated().map {
            msg("m\($0.offset)", t: Date(timeIntervalSince1970: base + $0.element * 3600).formatted(f))
        }.joined())
        try s.scan()
        let all = UsageWindow.build(try s.store.messages())
        for h in stride(from: -1.0, through: 70, by: 1) {
            let cut = Date(timeIntervalSince1970: base + h * 3600)
            let part = UsageWindow.build(try s.store.messages(from: s.store.sessionAnchor(before: cut)))
            #expect(part.filter { $0.start >= cut } == all.filter { $0.start >= cut })
        }
        #expect(try s.store.sessionAnchor(before: Date(timeIntervalSince1970: base + 40 * 3600)).timeIntervalSince1970 == base + 20 * 3600)
    }

}
