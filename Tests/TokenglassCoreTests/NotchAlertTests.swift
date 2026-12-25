import Foundation
import Testing
@testable import TokenglassCore

@Suite struct NotchAlertTests {
    let now = LogParser.date("2026-12-04T18:00:00Z")!
    func step(_ minutesAgo: Double, _ chat: String, _ t: TokenCounts) -> Message {
        Message(time: now - minutesAgo * 60, chatID: chat, isSubagent: false, project: "/Users/x/p",
                model: "claude-opus-5-5", speed: "standard", tokens: t)
    }

    /// 5-minute cache: one written 3 minutes ago goes cold within 2; a small session and one that is still warm give no alert.
    @Test func coolingAndBig() {
        let live = SessionHeat.sessions([step(3, "cooling", TokenCounts(write5m: 150_000)),
                                         step(3, "small", TokenCounts(write5m: 20_000)),
                                         step(1, "big", TokenCounts(write5m: 320_000))], now: now)
        let a = NotchAlert.current(live: live, forecast: nil, calibration: nil, lastLimit: nil, now: now)
        #expect(a.map(\.text) == ["150k cools in 2 min", "Context 320k · /compact"])
        #expect(a[0].key.hasPrefix("cool:cooling:") && a[1].key == "big:big")
    }

    /// A reset is only told while it is fresh.
    @Test func theLimitIsBack() {
        let fresh = LimitEvent(at: now - 3 * 3600, resetsAt: now - 120)
        let stale = LimitEvent(at: now - 3 * 3600, resetsAt: now - 3600)
        let ahead = LimitEvent(at: now - 3600, resetsAt: now + 600)
        #expect(NotchAlert.current(live: [], forecast: nil, calibration: nil, lastLimit: fresh, now: now).map(\.text) == ["Limit reset"])
        #expect(NotchAlert.current(live: [], forecast: nil, calibration: nil, lastLimit: stale, now: now).isEmpty)
        #expect(NotchAlert.current(live: [], forecast: nil, calibration: nil, lastLimit: ahead, now: now).isEmpty)
    }
}
