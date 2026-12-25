import Foundation
import Testing
@testable import TokenglassCore

@Suite struct GlassTests {
    var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return c
    }
    func at(_ s: String, _ p: String, _ n: Int, chat: String = "c") -> Message {
        Message(time: LogParser.date(s)!, chatID: chat, isSubagent: false, project: "/Users/x/Documents/Projects/\(p)",
                model: "claude-opus-5-5", speed: "standard", tokens: TokenCounts(input: n))
    }
    func report(_ m: [Message]) -> GlassReport {
        GlassReport(messages: m, now: LogParser.date("2026-11-10T12:00:00Z")!, calendar: cal)
    }
    let y = "2026-11-09T10:00:00Z", t = "2026-11-10T10:00:00Z"

    @Test func yesterdayCountsAsAWholeDay() {
        let m = [at(y, "a", 10), at("2026-11-09T12:01:00Z", "a", 999), at("2026-11-09T20:59:59Z", "b", 5), at(t, "a", 3)]
        let r = GlassReport(messages: m, now: LogParser.date("2026-11-10T12:00:00Z")!, wholeYesterday: true, calendar: cal)
        #expect(r.yesterday.tokens == 1014 && r.today.tokens == 3 && r.projects.count == 2)
        #expect(r.tip(for: r.projects[0], \.yesterday).text.hasSuffix("of all tokens yesterday."))
    }

    @Test func yesterdayAndTodayAreSplit() {
        let r = report([at(y, "a", 10), at("2026-11-09T12:01:00Z", "a", 999), at(t, "a", 3, chat: "x"),
                        at("2026-11-10T11:00:00Z", "a", 4, chat: "z")])
        #expect(r.yesterday.tokens == 10 && r.today.tokens == 7 && r.today.chats == 2)
        #expect(r.projects[0].difference == -3 && r.projects[0].today.last == LogParser.date("2026-11-10T11:00:00Z"))
    }

    @Test func orderedByYesterdayThenToday() {
        let r = report([at(y, "a", 10), at(y, "b", 20), at(t, "c", 99), at(t, "d", 50)])
        #expect(r.projects.map(\.name) == ["b", "a", "c", "d"] && r.biggestChange?.name == "c")
    }

    /// The layers always add up to the glass's total.
    @Test(arguments: [1, 5, 6, 7, 12]) func extraProjectsAreMerged(n: Int) {
        let r = report((1...n).flatMap { [at(y, "p\($0)", $0), at(t, "p\($0)", 2 * $0)] })
        #expect(r.projects.count == min(n, 6) && r.projects.last!.isRest == (n > 6))
        #expect(r.projects.reduce(0) { $0 + $1.yesterday.tokens } == r.yesterday.tokens)
        #expect(r.projects.reduce(0) { $0 + $1.today.tokens } == r.today.tokens)
        // The projects in the list are all of the "Other projects" layer, from large to small.
        #expect(r.rest.map(\.name) == (n > 6 ? (1...(n - 5)).reversed().map { "p\($0)" } : []))
        if n > 6 {
            #expect(r.rest.reduce(0) { $0 + $1.yesterday.tokens } == r.projects.last!.yesterday.tokens)
            #expect(r.rest.reduce(0) { $0 + $1.today.tokens } == r.projects.last!.today.tokens)
        }
    }

    @Test(arguments: [(0, 0, GlassReport.Mood.empty), (0, 1, .yesterdayEmpty), (100, 0, .nearlyEmpty), (100, 14, .nearlyEmpty),
                      (100, 74, .behind), (100, 100, .same), (100, 126, .ahead)])
    func headline(old: Int, new: Int, mood: GlassReport.Mood) {
        #expect(report((old > 0 ? [at(y, "a", old)] : []) + (new > 0 ? [at(t, "a", new)] : [])).mood == mood)
    }

    @Test(arguments: [[300.0, 200, 100], [310, 309, 308, 307], [20, 19, 18, 17, 16, 15], []])
    func labelsDoNotOverlap(w: [Double]) {
        let s = GlassReport.spread(w, spacing: 28, low: 14, high: 312)
        #expect(s.allSatisfy { $0 >= 14 && $0 <= 312 })
        #expect(zip(s, s.dropFirst()).allSatisfy { $0 - $1 >= 28 - 1e-9 })
        if w == [300, 200, 100] { #expect(s == w) }
    }
}
