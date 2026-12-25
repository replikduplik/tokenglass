import Foundation
import Testing
@testable import TokenglassCore

@Suite struct LimitTests {
    var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return c
    }
    func d(_ s: String) -> Date { LogParser.date(s)! }
    /// Opus 5.5 input is $4/M: 250k tokens = $1.
    func at(_ s: String, dollars: Double = 1) -> Message {
        Message(time: d(s), chatID: "s", isSubagent: false, project: nil, model: "claude-opus-5-5",
                speed: "standard", tokens: TokenCounts(input: Int(dollars * 250_000)))
    }

    @Test func theRatioIsPerPercent() throws {
        let c = try #require(LimitCalibration(percent: 40, windowCost: 20, at: d("2026-12-02T20:00:00Z")))
        #expect(c.perPoint == 0.5 && !c.provisional)
        #expect(LimitCalibration(percent: 3, windowCost: 1, at: .now)?.provisional == true)
        #expect(LimitCalibration(percent: 0, windowCost: 1, at: .now) == nil)
        #expect(LimitCalibration(percent: 100, windowCost: 1, at: .now) == nil)
        #expect(LimitCalibration(percent: 20, windowCost: 0, at: .now) == nil)
    }

    @Test func savedValuesAreReadBack() throws {
        let c = try #require(LimitCalibration(percent: 48, windowCost: 33.19, at: d("2026-12-02T19:45:00Z")))
        try withDefaults {
            c.save(to: $0)
            #expect(LimitCalibration.load(from: $0) == c)
        }
    }

    /// The window opened at 17:30; $12 in the last hour, $20 in total; 1% = $0.50 → 40% used.
    /// A pace of $12/h = 24 points/h; the remaining 60 points fill up in 2.5 hours, at 21:00; the reset is at 22:30.
    @Test func fillsUpBeforeTheReset() throws {
        let m = [at("2026-12-02T17:30:00Z", dollars: 8), at("2026-12-02T19:10:00Z", dollars: 6), at("2026-12-02T19:20:00Z", dollars: 6)]
        let now = d("2026-12-02T19:30:00Z")
        let f = try #require(LimitForecast(messages: m, limits: [], now: now))
        #expect(f.start == d("2026-12-02T17:30:00Z") && f.reset == d("2026-12-02T22:30:00Z") && f.cost == 20)
        let c = try #require(LimitCalibration(percent: 10, windowCost: 5, at: now))
        let w = try #require(f.warning(c))
        #expect(w.used == 40 && w.full == d("2026-12-02T22:00:00Z") && w.gap == "30 min")
        #expect(w.note(calendar: cal) == "At this pace you'll hit your 5-hour limit at 01:00, 30 min before it resets. 40% used.")
    }

    @Test func noWarningWhenItLasts() throws {
        let m = [at("2026-12-02T17:30:00Z", dollars: 8), at("2026-12-02T19:20:00Z", dollars: 1)]
        let now = d("2026-12-02T19:30:00Z")
        let f = try #require(LimitForecast(messages: m, limits: [], now: now))
        #expect(f.warning(try #require(LimitCalibration(percent: 10, windowCost: 5, at: now))) == nil)
    }

    @Test func noWarningWhenItIsFull() throws {
        let m = [at("2026-12-02T17:30:00Z", dollars: 60)]
        let now = d("2026-12-02T18:00:00Z")
        let f = try #require(LimitForecast(messages: m, limits: [], now: now))
        #expect(f.warning(try #require(LimitCalibration(percent: 10, windowCost: 5, at: now))) == nil)
    }

    /// The first step alone doesn't send the pace through the roof: it is spread over at least 15 minutes.
    @Test func aYoungWindowSpreadsThePace() throws {
        let f = try #require(LimitForecast(messages: [at("2026-12-02T17:30:00Z", dollars: 3)], limits: [], now: d("2026-12-02T17:31:00Z")))
        #expect(abs(f.rate - 3.0 / 900) < 1e-9)
    }

    @Test func nothingOnceTheWindowCloses() {
        #expect(LimitForecast(messages: [at("2026-12-02T10:00:00Z")], limits: [], now: d("2026-12-02T15:00:00Z")) == nil)
        #expect(LimitForecast(messages: [], limits: [], now: d("2026-12-02T15:00:00Z")) == nil)
    }

    /// A real case (Istanbul time): Claude Code started at 15:20, but the server's window was 18:10–23:10
    /// (usage that isn't in the logs had opened the previous one). "11:10 PM" was entered at 19:50.
    @Test func theEnteredResetAlignsTheWindow() throws {
        let now = d("2026-12-02T16:50:00Z")
        let e = try #require(LimitEvent(reset: "11:10 PM", now: now, calendar: cal))
        #expect(e.resetsAt == d("2026-12-02T20:10:00Z"))
        let m = [at("2026-12-02T12:20:00Z", dollars: 10), at("2026-12-02T15:12:00Z", dollars: 2), at("2026-12-02T16:40:00Z", dollars: 2)]
        let w = UsageWindow.build(m, limits: [e])
        #expect(w.map(\.start) == [d("2026-12-02T12:20:00Z"), d("2026-12-02T15:10:00Z")])
        #expect(w.map(\.end) == [d("2026-12-02T15:10:00Z"), d("2026-12-02T20:10:00Z")])
        #expect(w.map(\.messages.count) == [1, 2])
        let f = try #require(LimitForecast(messages: m, limits: [e], now: now))
        #expect(f.reset == e.resetsAt && f.cost == 4)
        // The estimate before it was entered: 15:20–20:20, including the earlier $10.
        let old = try #require(LimitForecast(messages: m, limits: [], now: now))
        #expect(old.reset == d("2026-12-02T17:20:00Z") && old.cost == 14)
    }

    @Test(arguments: [("11:10 PM", "2026-12-02T20:10:00Z"), ("11:10pm", "2026-12-02T20:10:00Z"), ("11:10 P", "2026-12-02T20:10:00Z"), ("23:10", "2026-12-02T20:10:00Z"),
                      ("11:10", "2026-12-02T20:10:00Z"), ("12 AM", "2026-12-02T21:00:00Z"), ("0:30", "2026-12-02T21:30:00Z")])
    func resetTimesAreParsed(text: String, reset: String) throws {
        #expect(LimitEvent(reset: text, now: d("2026-12-02T16:50:00Z"), calendar: cal)?.resetsAt == d(reset))
    }

    /// The user types digits and the colon comes by itself; AM/PM is typed by the user and can be deleted.
    @Test(arguments: [("1", "1"), ("12", "12"), ("122", "1:22"), ("1220", "12:20"), ("12205", "12:20"), ("12:20", "12:20"),
                      ("12:20 p", "12:20 P"), ("12:20 PM", "12:20 PM"), ("12:20pm", "12:20 PM"), ("12:20 P", "12:20 P"),
                      ("2310", "23:10"), ("p", ""), ("12:20 PMM", "12:20 PM"), ("12:20 x", "12:20")])
    func resetTimesAreFormatted(typed: String, shown: String) { #expect(LimitEvent.formatReset(typed) == shown) }

    @Test func farOrBrokenResetTimesAreRejected() {
        for t in ["8:00 AM", "13 PM", "24:00", "11:75", "soon", "", "19:40"] {
            #expect(LimitEvent(reset: t, now: d("2026-12-02T16:50:00Z"), calendar: cal) == nil, "\(t)")
        }
    }

    /// Limit record of November 11: first message at 09:19:27, the server's reset at 14:10:00.
    @Test func windowsRoundToTenMinutes() {
        let w = UsageWindow.build([at("2026-11-11T06:19:27Z"), at("2026-11-11T11:12:00Z")])
        #expect(w.map(\.start) == [d("2026-11-11T06:10:00Z"), d("2026-11-11T11:10:00Z")])
        #expect(w[0].end == d("2026-11-11T11:10:00Z"))
    }

    @Test func gapFormat() {
        func gap(_ minutes: Double) -> String {
            LimitForecast.Warning(used: 50, full: d("2026-12-02T20:00:00Z"), reset: d("2026-12-02T20:00:00Z") + minutes * 60).gap
        }
        #expect(gap(0.2) == "1 min" && gap(59) == "59 min" && gap(60) == "1h" && gap(110) == "1h 50m")
    }
}
