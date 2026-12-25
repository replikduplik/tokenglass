import Foundation
import Testing
@testable import TokenglassCore

@Suite struct PlanTests {
    @Test func comparisonWithThePlan() {
        let pro = Plan(account: ["organizationType": "claude_pro", "organizationRateLimitTier": "default_claude_ai"])
        #expect(pro == Plan(account: ["organizationType": "claude_pro"]) && pro?.price == 20)
        #expect(Plan(account: ["organizationType": "claude_max", "organizationRateLimitTier": "default_claude_max_20x"])?.name == "Max 20x")
        #expect(Plan(account: ["organizationType": "claude_max"])?.price == 100)
        #expect(Plan(account: ["organizationType": "claude_team"]) == nil && Plan(account: nil) == nil)
        #expect(pro?.share(of: 647.52) == "about 32× your $20 Pro plan")
        #expect(pro?.share(of: 30) == "about 1.5× your $20 Pro plan")
        #expect(pro?.share(of: 8) == "about 40% of your $20 Pro plan")
        #expect(pro?.share(of: 0) == nil)
    }

    @Test func readFromTheFile() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "tokenglass-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        #expect(Plan.read(home: home) == nil)
        try Data(#"{"oauthAccount":{"organizationType":"claude_pro"}}"#.utf8).write(to: home.appending(path: ".claude.json"))
        #expect(Plan.read(home: home)?.name == "Pro")
    }
}

@Suite struct MonthTests {
    func cal(_ tz: String = "Europe/Istanbul", first: Int = 1) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        c.firstWeekday = first
        return c
    }
    func d(_ s: String) -> Date { LogParser.date(s)! }
    func at(_ s: String, _ n: Int, model: String = "claude-opus-5-5", project: String? = nil, extra: Bool = false) -> Message {
        Message(time: d(s), chatID: "s", isSubagent: false, project: project, model: model, speed: "standard",
                tokens: TokenCounts(input: n), isExtra: extra)
    }
    func report(_ ms: [Message], first: String, now: String, _ c: Calendar? = nil) -> MonthReport {
        let c = c ?? cal(), closed = MonthReport.closedMonths(messages: ms.filter { $0.time < MonthReport.start(of: d(now), calendar: c) },
                                                              first: d(first), now: d(now), calendar: c)
        let from = MonthReport.from(now: d(now), closed: closed, calendar: c)
        return MonthReport(closed: closed, messages: ms.filter { $0.time >= from }, first: d(first), now: d(now), calendar: c)
    }

    @Test func boundsAreLocalMidnights() {
        let r = report([at("2026-11-04T08:00:00Z", 1), at("2026-11-30T20:59:59Z", 10), at("2026-11-30T21:00:00Z", 100),
                        at("2026-12-01T13:00:00Z", 5)], first: "2026-11-04T08:00:00Z", now: "2026-12-01T12:00:00Z")
        #expect(r.months.map(\.name) == ["November 2026", "December 2026"])
        #expect(r.months.map(\.total.tokens.total) == [11, 100]) // a future one is left out
        #expect(r.months[0].days[3].summary.tokens.total == 1 && r.months[0].days[29].summary.tokens.total == 10)
        #expect(r.months.map(\.isCurrent) == [false, true])
    }

    @Test func dayStates() {
        let r = report([at("2026-11-04T08:00:00Z", 1)], first: "2026-11-04T08:00:00Z", now: "2026-12-02T12:00:00Z")
        let n = r.months[0], k = r.months[1]
        #expect(n.days.prefix(4).map(\.state) == [.unrecorded, .unrecorded, .unrecorded, .past])
        #expect(n.days[10].state == .past && n.days[10].summary.tokens.total == 0)
        #expect(k.days.prefix(3).map(\.state) == [.past, .today, .future] && k.days.count == 31)
    }

    /// Whatever day the system starts its weeks on, the calendar starts on Monday: November 1, 2026 is a Sunday, December 1 a Tuesday.
    @Test(arguments: [1, 2, 7]) func blankCells(first: Int) {
        let r = report([at("2026-11-04T08:00:00Z", 1)], first: "2026-11-04T08:00:00Z", now: "2026-12-01T12:00:00Z", cal(first: first))
        #expect(r.months.map(\.blanks) == [6, 1])
    }

    @Test func aPartialMonthIsNotCompared() {
        let r = report([at("2026-11-04T08:00:00Z", 1), at("2026-12-01T08:00:00Z", 9)], first: "2026-11-04T08:00:00Z", now: "2026-12-01T12:00:00Z")
        #expect(r.months.map(\.answer) == ["Records started Nov 4", "Last month is incomplete"])
        let s = report([at("2026-11-04T08:00:00Z", 1), at("2026-12-05T08:00:00Z", 9)], first: "2026-11-04T08:00:00Z", now: "2027-01-02T12:00:00Z")
        #expect(s.months[1].answer == "The month before is incomplete")
        // December is fully recorded; December 1–2 is empty, so both sides are zero.
        #expect(s.months[2].answer == "Same as last month by now")
    }

    @Test func thisMonthComparesUpToTheSameMoment() {
        let ms = [at("2026-12-01T08:00:00Z", 5000), at("2027-01-10T11:00:00Z", 1000), at("2027-01-10T13:00:00Z", 700), at("2027-02-03T08:00:00Z", 3000)]
        let r = report(ms, first: "2026-12-01T08:00:00Z", now: "2027-02-10T12:00:00Z")
        #expect(r.months[1].answer == "3k less than the month before")
        #expect(r.months[2].answer == "2k ahead of last month by now")
    }

    /// February has no match for March 31: all of February.
    @Test func aShortMonth() {
        let ms = [at("2027-02-01T08:00:00Z", 1000), at("2027-02-28T20:00:00Z", 4000), at("2027-03-02T08:00:00Z", 2000)]
        let r = report(ms, first: "2027-01-01T08:00:00Z", now: "2027-03-31T08:00:00Z")
        #expect(r.months.last!.answer == "3k behind last month by now")
        #expect(report(ms, first: "2027-01-01T08:00:00Z", now: "2027-03-28T08:00:00Z").months.last!.answer == "1k ahead of last month by now")
    }

    @Test func emptyMonthsAreNotSkipped() {
        let r = report([at("2026-10-01T08:00:00Z", 5), at("2026-12-01T08:00:00Z", 5)], first: "2026-10-01T08:00:00Z", now: "2026-12-01T12:00:00Z")
        #expect(r.months.map(\.answer) == ["First recorded month", "5 less than the month before", "No usage last month"])
    }

    /// A month in which the clocks change (Berlin, October 2026): each of the 31 days goes to itself.
    @Test func clockChange() {
        let r = report([at("2026-10-25T22:59:00Z", 1), at("2026-10-25T23:00:00Z", 2)], first: "2026-09-30T22:00:00Z",
                       now: "2026-10-27T12:00:00Z", cal("Europe/Berlin"))
        #expect(r.months[0].days[24].summary.tokens.total == 1 && r.months[0].days[25].summary.tokens.total == 2)
        #expect(!r.months[0].isPartial)
    }

    @Test func projectsAndModels() {
        let r = report([at("2026-12-01T08:00:00Z", 1_000_000, project: "/Users/a/b"),
                        at("2026-12-01T08:01:00Z", 100_000, model: "claude-sonnet-5-5", project: "/Users/a/c"),
                        at("2026-12-01T08:02:00Z", 1000, model: "claude-haiku-5-5", project: "/Users/a/c"),
                        at("2026-12-01T08:03:00Z", 500, model: "claude-mystery-9", project: "/Users/a/c")],
                       first: "2026-12-01T08:00:00Z", now: "2026-12-01T12:00:00Z").months[0]
        #expect(r.projects.map(\.name) == ["b", "c"])
        // 4.00 + 0.20 + 0.0001
        #expect(r.modelLine == "Opus 95% · Sonnet 5% of cost")
        #expect(r.total.unpricedMessages == 1)
    }

    /// The unlogged share counts toward tokens but not as a step.
    @Test func unloggedShare() {
        let m = report([at("2026-12-01T08:00:00Z", 300), at("2026-12-01T08:00:00Z", 700, extra: true)],
                       first: "2026-12-01T08:00:00Z", now: "2026-12-01T12:00:00Z").months[0]
        #expect(m.total.tokens.total == 1000 && m.days[0].summary.messages == 1)
        #expect(m.tip(for: m.days[0]).title == "Dec 1: 1k · $0.00" && m.tip(for: m.days[0]).text == "1 step, 100% of the month's tokens.")
        #expect(m.tip(for: m.days[4]).text == "Not yet.")
    }

    /// A chat that crosses midnight is split over two days; together they are the month's total.
    @Test func dayDetails() {
        func x(_ t: String, _ n: Int, _ chat: String, _ p: String) -> Message {
            var m = at(t, n, project: p); m.chatID = chat; return m
        }
        let m = report([x("2026-12-01T10:00:00Z", 1000, "a", "/Users/u/p"), x("2026-12-01T20:00:00Z", 5000, "b", "/Users/u/q"),
                        x("2026-12-01T21:00:00Z", 2000, "b", "/Users/u/q")], first: "2026-12-01T10:00:00Z", now: "2026-12-02T12:00:00Z").months[0]
        #expect(m.days[0].chats.map(\.id) == ["b", "a"] && m.days[0].chats[0].summary.tokens.total == 5000)
        #expect(m.days[0].projects.map(\.name) == ["q", "p"])
        #expect(m.days[1].chats.map(\.summary.tokens.total) == [2000] && m.days[1].chats[0].start == d("2026-12-01T21:00:00Z"))
        #expect(m.days.flatMap(\.chats).reduce(0) { $0 + $1.summary.tokens.total } == m.total.tokens.total)
    }

    @Test func defaultDayAndTitle() {
        let r = report([at("2026-11-04T08:00:00Z", 100), at("2026-11-07T08:00:00Z", 900), at("2026-11-09T08:00:00Z", 900)],
                       first: "2026-11-04T08:00:00Z", now: "2026-12-02T12:00:00Z")
        #expect(r.months.map(\.defaultDay) == [7, 2]) // the first on a tie; today in this month, even if it is empty
        #expect(r.months[0].title(of: r.months[0].days[6]) == "Saturday, Nov 7")
        #expect(r.months[1].title(of: r.months[1].days[0]) == "Tuesday, Dec 1")
        #expect(r.months.map(\.headline) == ["2k tokens in November", "No usage in December"])
    }

    /// This month goes by its place, not its name; months of another year include the year.
    @Test func wheelNames() {
        let r = report([at("2025-11-04T08:00:00Z", 100)], first: "2025-11-04T08:00:00Z", now: "2026-02-02T12:00:00Z")
        #expect(r.wheelNames == ["Nov 2025", "Dec 2025", "January", "This month"])
        #expect(report([], first: "2026-12-01T08:00:00Z", now: "2026-12-02T12:00:00Z").wheelNames == ["This month"])
    }

    @Test func brightness() {
        let m = report([at("2026-12-01T08:00:00Z", 100), at("2026-12-02T08:00:00Z", 400)], first: "2026-12-01T08:00:00Z", now: "2026-12-02T12:00:00Z").months[0]
        #expect(m.level(m.days[0]) == 0.5 && m.level(m.days[1]) == 1 && m.level(m.days[2]) == 0)
    }
}
