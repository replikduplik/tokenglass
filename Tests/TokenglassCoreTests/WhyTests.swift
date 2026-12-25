import Foundation
import Testing
@testable import TokenglassCore

@Suite struct WhyTests {
    var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return c
    }
    let now = LogParser.date("2026-11-25T12:00:00Z")!
    func at(_ s: String, _ chat: String, sub: Bool = false, model: String = "claude-opus-5-5", _ t: TokenCounts) -> Message {
        Message(time: LogParser.date(s)!, chatID: chat, isSubagent: sub, project: "/Users/x/Documents/Projects/p",
                model: model, speed: "standard", tokens: t)
    }
    func report(_ m: [Message], titles: [String: String] = [:]) -> WhyReport {
        var starts: [String: Date] = [:]
        for x in m where !x.isSubagent { starts[x.chatID] = min(starts[x.chatID] ?? x.time, x.time) }
        return WhyReport(messages: m, titles: titles, chatStarts: starts, now: now, calendar: cal)
    }

    /// The threshold looks at the whole prompt, and exactly 200k isn't long.
    @Test func longShare() {
        let r = report([at("2026-11-24T10:00:00Z", "a", TokenCounts(input: 200_000)),
                        at("2026-11-24T10:01:00Z", "a", TokenCounts(input: 100_000, write5m: 50_000, cacheRead: 50_001)),
                        at("2026-11-18T10:00:00Z", "b", TokenCounts(input: 300_000))])
        let long = (100_000 * 4 + 50_000 * 5 + 50_001 * 0.2) / 1e6
        #expect(abs(r.longShare! - long / (long + 0.8)) < 1e-12 && r.lastLongShare == 1)
    }

    @Test func expensiveChatsHaveTitles() {
        let t = "2026-11-24T10:00:00Z"
        let r = report([at(t, "a", TokenCounts(input: 1000)), at(t, "b", TokenCounts(input: 4000)),
                        at(t, "c", TokenCounts(input: 2000)), at(t, "d", TokenCounts(input: 3000)),
                        at("2026-11-18T10:00:00Z", "old", TokenCounts(input: 9_000_000))], titles: ["b": "Title"])
        #expect(r.top3.map(\.id) == ["b", "d", "c"] && r.top3.map(\.title) == ["Title", nil, nil])
        #expect(r.chats.count == 4 && abs(r.top3Share! - 0.9) < 1e-12)
    }

    /// A chat that began last week and subagents don't affect the opening; with an even count the median is halfway between the middle two.
    @Test func openingLoad() {
        let r = report([at("2026-11-18T10:00:00Z", "old", TokenCounts(input: 1)),
                        at("2026-11-24T09:00:00Z", "old", TokenCounts(input: 900_000)),
                        at("2026-11-24T09:30:00Z", "a", sub: true, TokenCounts(input: 7)),
                        at("2026-11-24T10:00:00Z", "a", TokenCounts(input: 40_000)),
                        at("2026-11-24T10:05:00Z", "a", TokenCounts(input: 500_000)),
                        at("2026-11-24T11:00:00Z", "b", TokenCounts(input: 20_000, cacheRead: 40_000))])
        #expect(r.openingLoad == 50_000)
    }

    @Test func unpricedUsageStaysOutOfTheShares() {
        let t = "2026-11-24T10:00:00Z"
        let r = report([at(t, "a", model: "claude-new-9", TokenCounts(input: 900_000)), at(t, "b", TokenCounts(output: 10))])
        #expect(r.unpricedMessages == 1 && r.longShare == 0 && r.costs.percents == [0, 0, 100])
    }

    @Test func anEmptyWeek() {
        let r = report([])
        #expect(r.longShare == nil && r.top3Share == nil && r.openingLoad == nil)
    }

    @Test func percentagesAddUpToAHundred() {
        #expect(CostParts(read: 1, wrote: 1, remembered: 1).percents.reduce(0, +) == 100)
    }
}
