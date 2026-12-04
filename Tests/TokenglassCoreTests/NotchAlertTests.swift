import Foundation
import Testing
@testable import TokenglassCore

@Suite struct NotchAlertTests {
    let now = LogParser.date("2026-12-04T18:00:00Z")!
    func step(_ minutesAgo: Double, _ chat: String, _ t: TokenCounts) -> Message {
        Message(time: now - minutesAgo * 60, chatID: chat, isSubagent: false, project: "/Users/x/p",
                model: "claude-opus-5-5", speed: "standard", tokens: t)
    }

    /// 5 dk önbellek: 3 dk önce yazılan 2 dk içinde soğur; küçük oturum ve henüz sıcak olan uyarı vermez.
    @Test func soguyanVeBuyuk() {
        let live = SessionHeat.sessions([step(3, "soguyan", TokenCounts(write5m: 150_000)),
                                         step(3, "kucuk", TokenCounts(write5m: 20_000)),
                                         step(1, "buyuk", TokenCounts(write5m: 320_000))], now: now)
        let a = NotchAlert.current(live: live, forecast: nil, calibration: nil, lastLimit: nil, now: now)
        #expect(a.map(\.text) == ["150k cools in 2 min", "Context 320k · /compact"])
        #expect(a[0].key.hasPrefix("cool:soguyan:") && a[1].key == "big:buyuk")
    }

    /// Sıfırlanma yalnız taze iken söylenir.
    @Test func limitGeriGeldi() {
        let fresh = LimitEvent(at: now - 3 * 3600, resetsAt: now - 120)
        let stale = LimitEvent(at: now - 3 * 3600, resetsAt: now - 3600)
        let ahead = LimitEvent(at: now - 3600, resetsAt: now + 600)
        #expect(NotchAlert.current(live: [], forecast: nil, calibration: nil, lastLimit: fresh, now: now).map(\.text) == ["Limit reset"])
        #expect(NotchAlert.current(live: [], forecast: nil, calibration: nil, lastLimit: stale, now: now).isEmpty)
        #expect(NotchAlert.current(live: [], forecast: nil, calibration: nil, lastLimit: ahead, now: now).isEmpty)
    }
}
