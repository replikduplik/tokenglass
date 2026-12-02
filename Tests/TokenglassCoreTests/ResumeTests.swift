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

    /// Süre son yazmanın türünden; okuma-yalnız son adım öncekini sürdürür. Context = istem + çıktı.
    @Test func sureVeContext() {
        let h = SessionHeat.sessions([at(30, "a", TokenCounts(write1h: 10_000)),
                                      at(10, "a", TokenCounts(input: 1_000, output: 2_000, cacheRead: 150_000)),
                                      at(10, "b", TokenCounts(write5m: 50_000)),
                                      at(1, "a", sub: true, TokenCounts(write5m: 900_000))], now: now)
        let a = h.first { $0.id == "a" }!, b = h.first { $0.id == "b" }!
        #expect(a.context == 153_000 && a.isWarm(at: now) && a.minutesLeft(at: now) == 50)
        #expect(!b.isWarm(at: now))
        // Opus 5.5: 1 sa yazma 8, okuma 0,2 $/milyon.
        #expect(abs(a.resumeCost! - 153_000 * 7.8 / 1e6) < 1e-9 && abs(a.stepCost! - 153_000 * 0.2 / 1e6) < 1e-9)
        #expect(abs(b.resumeCost! - 50_000 * 4.8 / 1e6) < 1e-9)
    }

    /// Uygulamanın geride bıraktığı CLI oturumu hiçbir yerde görünmez.
    @Test func eskiParcaYok() {
        let m = [at(5, "simdiki", TokenCounts(write1h: 20_000)), at(120, "eski", TokenCounts(write1h: 300_000))]
        #expect(SessionHeat.sessions(m, now: now, excluding: ["eski"]).map(\.id) == ["simdiki"])
    }

    /// Küçük soğuk ve 24 saatten eski gizlenir; sıra büyük sıcak, sıcak, soğuk.
    @Test func projeSatiri() {
        let all = SessionHeat.sessions([at(5, "kucukSicak", TokenCounts(write1h: 20_000)),
                                        at(8, "buyukSicak", TokenCounts(write1h: 350_000)),
                                        at(120, "buyukSoguk", TokenCounts(write1h: 200_000)),
                                        at(120, "kucukSoguk", TokenCounts(write1h: 90_000)),
                                        at(25 * 60, "eski", TokenCounts(write1h: 400_000))], now: now)
        #expect(SessionHeat.byProject(all, now: now)["p"]?.map(\.id) == ["buyukSicak", "kucukSicak", "buyukSoguk"])
    }

    /// Earlier: son 24 saatte dokunulmamış projelerin en yenisi; geçici oturumlar girmez.
    @Test func resumeGruplari() {
        let all = SessionHeat.sessions([at(5, "canli", TokenCounts(write1h: 20_000)),
                                        at(300, "soguk", TokenCounts(write1h: 150_000)),
                                        at(3 * 1440, "pEski", TokenCounts(write1h: 99_000)),
                                        at(2 * 1440, "qYeni", project: "/Users/x/Documents/Projects/q", TokenCounts(write1h: 10)),
                                        at(4 * 1440, "qEski", project: "/Users/x/Documents/Projects/q", TokenCounts(write1h: 10)),
                                        at(2 * 1440, "gecici", project: "/private/tmp/x", TokenCounts(write1h: 10))], now: now)
        let r = ResumeReport(all, now: now, newStart: 65_000)
        #expect(r.live.map(\.id) == ["canli"] && r.cold.map(\.id) == ["soguk"] && r.earlier.map(\.id) == ["qYeni"])
        #expect(abs(r.coldCost - 150_000 * 7.8 / 1e6) < 1e-9)
    }

    /// Süre dolmadan dönüş ya da cache'ten okunan dönüş sayılmaz; bedel önceki context ile sınırlı.
    @Test func sogukDonus() {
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
