import Foundation
import Observation
import TokenglassCore

/// The screen shown while the store has no messages.
enum FirstRun: Sendable { case noFolder(String), noUsage(String) }

struct PanelData: Sendable {
    var firstRun: FirstRun?
    var today: TodayReport
    var week: WeekReport
    var recap: RecapReport
    var why: WhyReport
    var glass: GlassReport
    /// The glass page's "Whole day" view.
    var glassWhole: GlassReport
    var race: HistoryReport
    var month: MonthReport
    var rhythm: RhythmReport
    var rhythmPage: RhythmPageReport
    var whyPage: WhyPageReport
    var addons: AddonsReport
    /// The open five-hour window; nil if there is none.
    var limit: LimitForecast?
    /// The last time the limit was hit; the strip says when it has reset.
    var lastLimit: LimitEvent?
    /// The tools that have usage, and those counted in the numbers.
    var available: Set<UsageSource>
    var sources: Set<UsageSource>
    /// Warm Claude sessions; the notch alert works whatever is selected.
    var live: [SessionHeat] = []
    /// Only while Codex alone is counted.
    var codexLimit: CodexLimit?

    var hasClaude: Bool { sources.contains(.claude) }
}

/// Scans in the background and keeps the latest report on the main thread.
@MainActor @Observable
final class PanelModel {
    private(set) var data: PanelData?
    private(set) var error: String?
    /// The new version that was found.
    var update: String?
    /// The line after an update; nil once closed.
    var news: WhatsNew?
    let limits = LimitWarnings()
    private let reader = Reader()
    let others: OtherMachines
    private var loop: Task<Void, Never>?
    /// The scan in progress; whoever wants to wait for its end `await`s it.
    private var running: Task<Void, Never>?

    /// The tools the user picked; one selection for the panel, window, menu bar and strip.
    private(set) var picked: Set<UsageSource>

    init(picked: Set<UsageSource> = UsageSource.load(from: .standard)) {
        self.picked = picked
        others = OtherMachines(reader: reader)
    }

    /// The selection the buttons show; nil, so no buttons, unless both tools are in use.
    var keys: Set<UsageSource>? {
        guard let all = data?.available, all.count > 1 else { return nil }
        return UsageSource.shown(picked, of: all)
    }

    func toggle(_ s: UsageSource) {
        guard let keys else { return }
        let next = UsageSource.toggle(s, in: keys)
        guard next != picked else { return }
        picked = next
        UsageSource.save(next, to: .standard)
        Task { await refreshAgain() }
    }

    func start() {
        guard loop == nil else { return }
        others.arrived = { [weak self] first in
            // What 1% costs was learned without that computer's usage.
            if first, self?.limits.calibration != nil { self?.limits.forget() }
            await self?.refreshAgain()
        }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                // After the first local scan: a session copied to another computer is known as this Mac's by then.
                self?.others.start()
                try? await Task.sleep(for: .seconds(30), tolerance: .seconds(5))
            }
        }
    }

    /// Called before the scan: the scan creates the store.
    func loadNews() {
        let d = UserDefaults.standard, seen = d.string(forKey: WhatsNew.key)
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return }
        let hadStore = FileManager.default.fileExists(atPath: Reader.storeURL.path(percentEncoded: false))
        news = WhatsNew(version: version, seen: seen, hadStore: hadStore)
        if let s = WhatsNew.seenAtLaunch(seen, version: version, hadStore: hadStore) { d.set(s, forKey: WhatsNew.key) }
    }

    func closeNews() {
        if let news { UserDefaults.standard.set(news.version, forKey: WhatsNew.key) }
        news = nil
    }

    func refresh(at now: Date? = nil) async {
        guard running == nil else { return }
        // running is cleared before the task ends: a waiter doesn't get stuck on a finished one again.
        let task = Task { await load(at: now); running = nil }
        running = task
        await task.value
    }

    private func load(at now: Date?) async {
        do {
            let (d, failed) = try await reader.read(at: now, picked: picked)
            data = d
            limits.notify(d.limit)
            error = failed == 0 ? nil : "Couldn't read \(Format.count(failed, "log file")). Numbers may be incomplete."
        } catch {
            self.error = "Couldn't read data: \(error.localizedDescription)"
        }
    }

    /// The chosen folder doesn't replace the default; both are read.
    func use(extraRoot: URL) async {
        UserDefaults.standard.set(extraRoot.path(percentEncoded: false), forKey: Reader.extraRootKey)
        await refreshAgain()
    }

    /// A scan in progress may have missed the new folder or what was imported.
    func refreshAgain() async {
        while let running { await running.value }
        await refresh()
    }

    /// Whether there is anything to export.
    var hasHistory: Bool { data != nil && data?.firstRun == nil }

    func exportHistory(to url: URL) async throws { try await reader.exportHistory(to: url) }

    func historyRange(of url: URL) async throws -> ClosedRange<Date>? { try await reader.historyRange(of: url) }

    func importHistory(from url: URL) async throws -> HistoryImport {
        let result = try await reader.importHistory(from: url)
        await refreshAgain()
        return result
    }

    var menuTitle: String {
        guard let r = data?.today else { return "…" }
        if data?.firstRun != nil { return "Tokenglass" }
        let arrow = switch r.pace {
        case .calm: " ↓"
        case .busy: " ↑"
        case .usual, nil: ""
        }
        // Which tool it is, when both are in use but only one is counted: otherwise "0 · $0.00" looks broken.
        let tool = data.map { $0.available.count > 1 && $0.sources.count == 1 ? ($0.hasClaude ? "Claude " : "Codex ") : "" } ?? ""
        return tool + menuDisplay.text(tokens: r.today.tokens.total, cost: r.today.cost, partial: r.today.unpricedMessages > 0) + arrow
    }

    /// What the menu bar shows; the title is refreshed at once when it changes.
    var menuDisplay = MenuDisplay.load(from: .standard) {
        didSet { menuDisplay.save(to: .standard) }
    }

    /// The numbers are in the strip under the notch instead of the menu bar, which keeps only the icon.
    var notch = UserDefaults.standard.bool(forKey: "notch") {
        didSet { UserDefaults.standard.set(notch, forKey: "notch") }
    }

    /// At important moments the strip's lower line opens by itself.
    var notchAlerts = UserDefaults.standard.object(forKey: "notchAlerts") as? Bool ?? true {
        didSet { UserDefaults.standard.set(notchAlerts, forKey: "notchAlerts") }
    }

    /// The strip's slots: left, right, and below when the mouse comes.
    var notchItems = NotchItem.load() {
        didSet { NotchItem.save(notchItems) }
    }
}

actor Reader {
    static let extraRootKey = "extraLogRoot"
    /// Development: with TOKENGLASS_DIR the app works on a copy and leaves the real store alone.
    static let storeURL = (ProcessInfo.processInfo.environment["TOKENGLASS_DIR"].map { URL(filePath: $0) }
        ?? URL.applicationSupportDirectory.appending(path: "Tokenglass")).appending(path: "tokenglass.sqlite")
    private var scanner: (Store, LogScanner)?
    /// Closed weeks per selection; not computed again until the key changes.
    private var closed: [Set<UsageSource>: (key: String, weeks: [HistoryReport.Week])] = [:]
    private var closedMonths: [Set<UsageSource>: (key: String, months: [MonthReport.Month])] = [:]

    private func open() throws -> (Store, LogScanner) {
        if scanner == nil {
            try FileManager.default.createDirectory(at: Self.storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let store = try Store(path: Self.storeURL.path(percentEncoded: false))
            scanner = (store, LogScanner(store: store))
        }
        return scanner!
    }

    /// The same store, for reading other computers alongside the local scan.
    func store() throws -> Store { try open().0 }

    func exportHistory(to url: URL) throws { try open().0.exportHistory(to: url) }

    func historyRange(of url: URL) throws -> ClosedRange<Date>? { try HistoryFile.range(of: url) }

    func importHistory(from url: URL) throws -> HistoryImport {
        // The fingerprint doesn't see computer labels and titles.
        defer { closed = [:]; closedMonths = [:] }
        return try open().0.importHistory(from: url)
    }

    func read(at date: Date?, picked: Set<UsageSource>) throws -> (PanelData, failed: Int) {
        let (store, logs) = try open()
        var failed = try logs.scan().failed.count
        let extra = UserDefaults.standard.string(forKey: Self.extraRootKey).map { URL(filePath: $0) }
        if let extra { failed += try LogScanner(root: extra, store: store).scan().failed.count }
        failed += try LogScanner(root: LogScanner.codexRoot, store: store, sessions: nil, source: .codex).scan().failed.count
        let now = date ?? Date()
        let firsts = try UsageSource.allCases.reduce(into: [UsageSource: Date]()) { $0[$1] = try store.firstMessage(only: $1) }
        let available = Set(firsts.keys), on = UsageSource.shown(picked, of: available)
        // No filter when everything is selected.
        let only = on == available ? nil : on.first
        // The start of last week is always before yesterday; the session chain starts a little earlier still.
        let anchor = try store.sessionAnchor(before: WeekReport.start(for: now))
        // The recap looks one more week back; one read serves both.
        let wide = try store.messages(from: min(anchor, RecapReport.from(now: now)), only: only)
        let messages = Array(wide.drop { $0.time < anchor })
        // The five-hour window, the limit and cache heat are Claude's: only from its steps, whatever is selected.
        let claude = on.contains(.claude) ? messages.filter { $0.source == .claude } : try store.messages(from: anchor, only: .claude)
        let titles = try store.titles(), first = on.compactMap { firsts[$0] }.min()
        let limits = try store.limitEvents()
        let sessions = SessionReport(messages: claude, limits: limits, now: now)
        var firstRun: FirstRun?
        if try store.isEmpty() {
            let root = (extra ?? logs.root).path(percentEncoded: false)
            let path = (root as NSString).abbreviatingWithTildeInPath
            firstRun = FileManager.default.fileExists(atPath: root) ? .noUsage(path) : .noFolder(path)
        }
        // Other computers' add-ons are set up in their own settings, which aren't read: here they'd look like this Mac's.
        let own = claude.filter { $0.machine.isEmpty }
        let tools = try store.toolCalls(from: WeekReport.start(for: now), to: now)
        // The daily usual is given only once every selected tool has seven full days: a tool just started would show "above usual".
        var data = PanelData(firstRun: firstRun,
                             today: TodayReport(messages: messages, first: on.compactMap { firsts[$0] }.max(), now: now),
                             week: WeekReport(messages: messages, now: now),
                             recap: RecapReport(messages: wide,
                                                activity: try store.activity(only: only), now: now),
                             why: WhyReport(messages: messages, titles: titles,
                                            chatStarts: try store.chatStarts(), now: now),
                             glass: GlassReport(messages: messages, now: now),
                             glassWhole: GlassReport(messages: messages, now: now, wholeYesterday: true),
                             race: try history(store, on, only, messages, first ?? now, now),
                             month: try months(store, on, only, titles, first ?? now, now),
                             rhythm: RhythmReport(sessions: sessions, messages: messages, now: now),
                             rhythmPage: RhythmPageReport(times: try store.usedQuarters(from: RhythmPageReport.from(now: now), to: now, only: only),
                                                          first: first,
                                                          limited: !on.contains(.claude) ? [] : sessions.days.flatMap { $0.this + $0.last }.filter(\.confirmed).map(\.start),
                                                          turns: !on.contains(.claude) ? [] : try store.turns(from: RhythmPageReport.weekStart(now: now), to: now), now: now),
                             whyPage: WhyPageReport(messages: messages, titles: titles, tools: tools,
                                                    prompts: try store.turnStarts(from: WeekReport.start(for: now), to: now), now: now),
                             addons: AddonsReport(messages: own, loads: try store.addonLoads(from: WeekReport.start(for: now)),
                                                  uses: try store.addonUses(), tools: tools,
                                                  config: .read(projects: Set(own.compactMap(\.project))), now: now),
                             available: available, sources: on)
        let heats = SessionHeat.sessions(claude, now: now, titles: titles, excluding: SSHSessions.standard.superseded())
        data.live = heats.filter { $0.isWarm(at: now) }
        if data.hasClaude {
            let why = only == .claude || available.count < 2 ? data.why
                : WhyReport(messages: claude, titles: titles, chatStarts: try store.chatStarts(), now: now)
            data.today.heat = SessionHeat.byProject(heats, now: now)
            data.today.resume = ResumeReport(heats, now: now, newStart: why.openingLoad)
        }
        if on.contains(.codex) { data.codexLimit = CodexLimit.newest([CodexLimit.read(now: now)].compactMap { $0 } + OtherMachine.load(from: .standard).compactMap(\.codexLimit), now: now) }
        // The reset the user entered only lines up the warning; sessions and the "rate limited" marks still come from the logs.
        data.limit = LimitForecast(messages: claude, limits: limits + [LimitEvent.load(from: .standard)].compactMap { $0 }, now: now)
        data.lastLimit = limits.last
        // The price of the Claude subscription isn't compared with Codex's cost.
        data.month.plan = on == [.claude] ? Plan.read() : nil
        return (data, failed)
    }

    private func months(_ store: Store, _ on: Set<UsageSource>, _ only: UsageSource?, _ titles: [String: String], _ first: Date, _ now: Date) throws -> MonthReport {
        let start = MonthReport.start(of: now)
        let key = "\(start.timeIntervalSince1970) \(TimeZone.current.identifier) \(try store.fingerprint(before: start, only: only))"
        if closedMonths[on]?.key != key {
            closedMonths[on] = (key, MonthReport.closedMonths(messages: try store.messages(to: start, only: only), first: first, now: now))
        }
        let closed = closedMonths[on]!.months
        return MonthReport(closed: closed, messages: try store.messages(from: MonthReport.from(now: now, closed: closed), only: only), first: first, now: now,
                           titles: titles)
    }

    private func history(_ store: Store, _ on: Set<UsageSource>, _ only: UsageSource?, _ messages: [Message], _ first: Date, _ now: Date) throws -> HistoryReport {
        let monday = HistoryReport.monday(of: now)
        let key = "\(monday.timeIntervalSince1970) \(TimeZone.current.identifier) \(try store.fingerprint(before: monday, only: only))"
        if closed[on]?.key != key {
            closed[on] = (key, HistoryReport.closedWeeks(messages: try store.messages(to: monday, only: only), first: first, now: now))
        }
        return HistoryReport(closed: closed[on]!.weeks, messages: messages, first: first, now: now)
    }
}
