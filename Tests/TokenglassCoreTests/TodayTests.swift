import Foundation
import Testing
@testable import TokenglassCore

@Suite struct TodayTests {
    var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return c
    }
    let now = LogParser.date("2026-11-10T12:00:00Z")! // 15:00 yerel
    func at(_ s: String, chat: String = "s", project: String = "/Users/x/Documents/Projects/a", _ t: TokenCounts) -> Message {
        Message(time: LogParser.date(s)!, chatID: chat, isSubagent: false, project: project,
                model: "claude-opus-5-5", speed: "standard", tokens: t)
    }

    @Test func dunYalnizcaBuSaateKadar() {
        let r = TodayReport(messages: [
            at("2026-11-08T20:59:00Z", TokenCounts(input: 1)),    // evvelsi gün 23:59
            at("2026-11-08T21:00:00Z", TokenCounts(input: 10)),   // dün 00:00
            at("2026-11-09T12:01:00Z", TokenCounts(input: 100)),  // dün 15:01, sayılmaz
            at("2026-11-09T21:00:00Z", TokenCounts(input: 1000)), // bugün 00:00
            at("2026-11-10T12:01:00Z", TokenCounts(input: 9)),    // gelecek
        ], first: nil, now: now, calendar: cal)
        #expect(r.today.tokens.input == 1000 && r.yesterday.tokens.input == 10 && r.pace == nil)
    }

    @Test func parcaTutarlariToplamiVerir() {
        let r = TodayReport(messages: [at("2026-11-10T10:00:00Z",
            TokenCounts(input: 1000, output: 2000, write5m: 3000, write1h: 4000, cacheRead: 5000))], first: nil, now: now, calendar: cal)
        #expect(abs(r.costs.read + r.costs.wrote + r.costs.remembered - r.today.cost) < 1e-12)
        #expect(abs(r.costs.wrote - 0.04) < 1e-12 && abs(r.costs.remembered - 0.001) < 1e-12)
    }

    @Test func projelerBirlesirVeSiralanir() {
        let t = "2026-11-10T10:00:00Z"
        let r = TodayReport(messages: [
            at(t, project: "/Users/x/Documents/Projects/kucuk", TokenCounts(input: 5)),
            at(t, chat: "s2", project: "/Users/x/Documents/Projects/buyuk/alt", TokenCounts(input: 6)),
            at(t, chat: "s3", project: "/Users/x/Documents/Projects/buyuk", TokenCounts(input: 6)),
        ], first: nil, now: now, calendar: cal)
        #expect(r.projects.map(\.name) == ["buyuk", "kucuk"] && r.chatCount == 3)
        #expect(r.pace == nil)
    }

    @Test(arguments: [("/Users/x/Documents/Projects/a/.claude/worktrees/w", "a"), ("/Users/x/Desktop/evrak", "evrak"),
                      ("/Users/x/code/b/.claude/worktrees/w", "b"), ("/Users/x/kap/workspaces/w/alt", "kap"), ("/Users/x/Documents/dosyalar/alt/d", "dosyalar"),
                      ("/Users/x/Documents", "Documents"), ("/Users/x/projects/a", "a"), ("/Users/x/work/a/alt", "a"), ("/Users/x/Sites/a", "a"),
                      ("/Users/x/workspace/GitHub/a", "a"), ("/Users/x/work", "work"), ("/Volumes/Disk", "Disk"),
                      ("/Volumes/Disk/Projects/a/packages/api", "a"), ("/Users/x/Library/Mobile Documents/com~apple~CloudDocs/Projects/a", "a"),
                      ("/Volumes/Disk/p", "p"), ("/Users/x", "Home folder"),
                      ("/Users/x/y/scratch-2026-11-25-75be19", "Temp sessions"), ("/private/tmp/z", "Temp sessions"), ("", "Unknown folder")])
    func projeAdi(path: String, name: String) { #expect(ProjectName.display(path) == name) }

    @Test(arguments: [(0, "0"), (999, "999"), (59_400, "59k"), (999_600, "1.0M"), (6_900_000, "6.9M"),
                      (99_960_000, "100M"), (221_000_000, "221M"), (1_250_000_000, "1.2B")])
    func tokenBicimi(n: Int, s: String) { #expect(Format.tokens(n) == s) }

    @Test func adetBicimi() { #expect(Format.count(1, "session") == "1 session" && Format.count(0, "session") == "0 sessions") }

    @Test func dolarBicimi() { #expect(Format.dollars(1234.5) == "$1234.50") }

    /// Önceki günler eskiden yeniye değil: `before[0]` dün. Her mesaj yerel 09:00'da.
    func report(_ today: Int, _ before: [Int], hour: Int = 15, history: Int = 30) -> TodayReport {
        func day(_ back: Int, _ h: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: 20 - back, hour: h))! }
        let m = ([today] + before).enumerated().filter { $1 > 0 }.map {
            Message(time: day($0, 9), chatID: "s", isSubagent: false, project: nil, model: "claude-opus-5-5", speed: "standard",
                    tokens: TokenCounts(input: $1))
        }
        return TodayReport(messages: m, first: day(history, 9), now: day(0, hour), calendar: cal)
    }

    @Test(arguments: [(0, "No usage yet today"), (1, "Quiet day: 99% below your usual by now"), (74, "Quiet day: 26% below your usual by now"),
                      (75, "On pace: 25% below your usual by now"), (100, "On pace: same as your usual by now"),
                      (125, "On pace: 25% above your usual by now"), (150, "Busy day: 50% above your usual by now"),
                      (199, "Busy day: 99% above your usual by now"), (200, "Busy day: 2.0× your usual by now"),
                      (1234, "Busy day: 12× your usual by now")])
    func cevapCumlesi(today: Int, text: String) {
        // Ortanca 100; dünün aşırılığı hükmü değiştirmez.
        #expect(report(today, [9000, 100, 100, 100, 5, 5, 200]).answer == text)
    }

    @Test func ortancaBosGunlerDahil() {
        #expect(report(1, [10, 20, 30, 0, 0, 40, 50]).usual == 20)
        let r = report(1, [0, 0, 0, 0, 10, 10, 10])
        #expect(r.usual == 0 && r.pace == nil && r.answer == "You usually have no usage by now")
        #expect(report(1, [0, 0, 0, 0, 10, 10, 10, 90, 90]).usual == 0) // sekizinci gün sayılmaz
    }

    /// Önceki günlerde de yalnız bu saate kadarki kullanım.
    @Test func ortancaBuSaateKadar() {
        #expect(report(1, [10, 10, 10, 10, 10, 10, 10], hour: 8).usual == 0)
        #expect(report(1, [10, 10, 10, 10, 10, 10, 10], hour: 9).usual == 10)
    }

    @Test func changeAgainstEarlierValue() {
        #expect(Format.change(81_400_000, from: 58_600_000) == "↑ 39%")
        #expect(Format.change(1_300_000, from: 2_300_000) == "↓ 43%")
        #expect(Format.change(459_000, from: 461_000) == "same")
        #expect(Format.change(230, from: 100) == "2.3×")
        #expect(Format.change(1, from: 1000) == "↓ 99%")
        #expect(Format.change(0, from: 1000) == "↓ 100%")
        #expect(Format.change(5, from: 0) == nil)
    }

    @Test func headlineIsTheSameAtEveryHour() {
        let w = [Int](repeating: 100, count: 7)
        for hour in [10, 14, 15, 22] {
            let h = report(143, w, hour: hour).headline
            #expect(h.pill == "↑ 43% above usual" && h.note == "for this time of day")
        }
        #expect(report(57, w).headline.pill == "↓ 43% below usual")
        #expect(report(100, w).headline.pill == "Same as usual")
        #expect(report(230, w).headline.pill == "2.3× usual")
        #expect(report(0, w).headline.pill == "No usage yet today" && report(0, w).headline.note == nil)
        #expect(report(5, [0, 0, 0, 0, 0, 0, 0]).headline.pill == "Usually none")
        let y = report(10, [100], history: 1).headline
        #expect(y.pill == "↓ 90% below yesterday" && y.note == "by this time")
        #expect(report(5, [0], history: 1).headline.pill == "No usage")
    }

    @Test func sessionsPerProject() {
        let r = TodayReport(messages: [
            at("2026-11-10T10:00:00Z", chat: "a", TokenCounts(input: 1)),
            at("2026-11-10T10:01:00Z", chat: "b", TokenCounts(input: 1)),
            at("2026-11-10T10:02:00Z", chat: "b", TokenCounts(input: 1)),
        ], first: nil, now: now, calendar: cal)
        #expect(r.projects.map(\.chats) == [2] && r.chatCount == 2)
    }

    @Test func erkenSaatteHukumYok() {
        let w = [Int](repeating: 7_600_000, count: 7)
        #expect(report(9_000_000, w, hour: 14).answer == "9.0M so far, usually 7.6M by now" && report(9_000_000, w, hour: 14).pace == nil)
        #expect(report(99, [0, 0, 0, 0, 0, 0, 0], hour: 14).answer == "99 so far, usually none by now")
        #expect(report(90_000_000, w, hour: 15).pace == .busy && report(0, w, hour: 15).pace == nil)
    }

    /// Kayıt 7 tam günü kapsamıyorsa dünle kıyas, hükümsüz.
    @Test func azGecmis() {
        let r = report(10, [100, 100, 100, 100, 100, 100, 100], history: 7)
        #expect(r.usual == nil && r.pace == nil && r.answer == "90% below yesterday by now")
        #expect(report(10, [100], history: 8).usual == 0)
        #expect(report(100, [100], history: 1).answer == "Same as yesterday by now")
        #expect(report(200, [100], history: 1).answer == "2.0× yesterday by now")
        #expect(report(5, [0], history: 1).answer == "No usage by this time yesterday")
    }
}
