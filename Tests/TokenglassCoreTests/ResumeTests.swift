import Foundation
import Testing
@testable import TokenglassCore

@Suite struct ResumeTests {
    let now = LogParser.date("2026-12-02T18:00:00Z")!
    func at(_ minutesAgo: Double, _ chat: String, project: String = "/Users/x/Documents/Projects/p", sub: Bool = false,
            _ t: TokenCounts) -> Message {
        Message(time: now - minutesAgo * 60, chatID: chat, isSubagent: sub, project: project,
                model: "claude-opus-5-5", speed: "standard", tokens: t)
    }

    /// The lifetime comes from the kind of the last write; a read-only last step keeps the previous one. Context = prompt + output.
    @Test func lifetimeAndContext() {
        let h = SessionHeat.sessions([at(30, "a", TokenCounts(write1h: 10_000)),
                                      at(10, "a", TokenCounts(input: 1_000, output: 2_000, cacheRead: 150_000)),
                                      at(10, "b", TokenCounts(write5m: 50_000)),
                                      at(1, "a", sub: true, TokenCounts(write5m: 900_000))], now: now)
        let a = h.first { $0.id == "a" }!, b = h.first { $0.id == "b" }!
        #expect(a.context == 153_000 && a.isWarm(at: now) && a.minutesLeft(at: now) == 50)
        #expect(!b.isWarm(at: now))
        // Opus 5.5: 1 h write 8, read 0.2 $/million.
        #expect(abs(a.resumeCost! - 153_000 * 7.8 / 1e6) < 1e-9 && abs(a.stepCost! - 153_000 * 0.2 / 1e6) < 1e-9)
        #expect(abs(b.resumeCost! - 50_000 * 4.8 / 1e6) < 1e-9)
    }

    /// A CLI session the app left behind shows up nowhere.
    @Test func noPartsLeftBehind() {
        let m = [at(5, "current", TokenCounts(write1h: 20_000)), at(120, "old", TokenCounts(write1h: 300_000))]
        #expect(SessionHeat.sessions(m, now: now, excluding: ["old"]).map(\.id) == ["current"])
    }

    /// Small cold ones and those older than 24 hours are hidden; the order is big and warm, warm, cold.
    @Test func projectRow() {
        let all = SessionHeat.sessions([at(5, "smallWarm", TokenCounts(write1h: 20_000)),
                                        at(8, "bigWarm", TokenCounts(write1h: 350_000)),
                                        at(120, "bigCold", TokenCounts(write1h: 200_000)),
                                        at(120, "smallCold", TokenCounts(write1h: 90_000)),
                                        at(25 * 60, "old", TokenCounts(write1h: 400_000))], now: now)
        #expect(SessionHeat.byProject(all, now: now)["p"]?.map(\.id) == ["bigWarm", "smallWarm", "bigCold"])
    }

    /// Earlier: the latest one of projects not touched in the last 24 hours; temporary sessions are left out.
    @Test func resumeGroups() {
        let all = SessionHeat.sessions([at(5, "live", TokenCounts(write1h: 20_000)),
                                        at(300, "cold", TokenCounts(write1h: 150_000)),
                                        at(3 * 1440, "pOld", TokenCounts(write1h: 99_000)),
                                        at(2 * 1440, "qNew", project: "/Users/x/Documents/Projects/q", TokenCounts(write1h: 10)),
                                        at(4 * 1440, "qOld", project: "/Users/x/Documents/Projects/q", TokenCounts(write1h: 10)),
                                        at(2 * 1440, "temp", project: "/private/tmp/x", TokenCounts(write1h: 10))], now: now)
        let r = ResumeReport(all, now: now, newStart: 65_000)
        #expect(r.live.map(\.id) == ["live"] && r.cold.map(\.id) == ["cold"] && r.earlier.map(\.id) == ["qNew"])
        #expect(abs(r.coldCost - 150_000 * 7.8 / 1e6) < 1e-9)
    }

    /// A return before expiry or one read from the cache doesn't count; the cost is limited to the previous context.
    @Test func coldReturns() {
        let m = [at(200, "a", TokenCounts(write1h: 100_000)),
                 at(130, "a", TokenCounts(output: 1_000, write1h: 5_000, cacheRead: 100_000)),
                 at(10, "a", TokenCounts(write1h: 120_000)),
                 at(9, "a", TokenCounts(write1h: 2_000, cacheRead: 120_000)),
                 at(300, "b", TokenCounts(write1h: 80_000)),
                 at(250, "b", TokenCounts(write1h: 1_000, cacheRead: 80_000))]
        let r = SessionHeat.coldRestarts(m, from: now - 24 * 3600, to: now)
        #expect(r.count == 1 && abs(r.cost - 106_000 * 7.8 / 1e6) < 1e-9)
        #expect(SessionHeat.coldRestarts(m, from: now - 60, to: now).count == 0)
    }
}
