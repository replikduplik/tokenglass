import Foundation
import Observation
import TokenglassCore

/// Depoda hiç mesaj yokken gösterilen ekran.
enum FirstRun: Sendable { case noFolder(String), noUsage(String) }

struct PanelData: Sendable {
    var firstRun: FirstRun?
    var today: TodayReport
    var week: WeekReport
    var recap: RecapReport
    var why: WhyReport
    var glass: GlassReport
    /// Bardak sayfasının "Whole day" görünümü.
    var glassWhole: GlassReport
    var race: HistoryReport
    var month: MonthReport
    var rhythm: RhythmReport
    var rhythmPage: RhythmPageReport
    var whyPage: WhyPageReport
    var addons: AddonsReport
    /// Açık 5 saatlik pencere; yoksa nil.
    var limit: LimitForecast?
    /// Son limite takılma; şerit sıfırlanınca söyler.
    var lastLimit: LimitEvent?
    /// Kullanımı olan araçlar ve sayılara girenler.
    var available: Set<UsageSource>
    var sources: Set<UsageSource>
    /// Sıcak Claude oturumları; çentik uyarısı seçimden bağımsız çalışır.
    var live: [SessionHeat] = []
    /// Yalnız Codex sayılırken.
    var codexLimit: CodexLimit?

    var hasClaude: Bool { sources.contains(.claude) }
}

/// Taramayı arka planda yapar, son raporu ana iş parçacığında tutar.
@MainActor @Observable
final class PanelModel {
    private(set) var data: PanelData?
    private(set) var error: String?
    /// Bulunan yeni sürüm.
    var update: String?
    /// Güncellemeden sonraki satır; kapatılınca nil.
    var news: WhatsNew?
    let limits = LimitWarnings()
    private let reader = Reader()
    let others: OtherMachines
    private var loop: Task<Void, Never>?
    /// Süren tarama; bitmesini beklemek isteyen ona `await` eder.
    private var running: Task<Void, Never>?

    /// Kullanıcının seçtiği araçlar; tek seçim panelde, pencerede, menü çubuğunda ve şeritte geçerli.
    private(set) var picked: Set<UsageSource>

    init(picked: Set<UsageSource> = UsageSource.load(from: .standard)) {
        self.picked = picked
        others = OtherMachines(reader: reader)
    }

    /// Düğmelerin gösterdiği seçim; iki araç da kullanılmıyorsa nil, düğme yok.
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

    /// Taramadan önce çağrılır: tarama depoyu oluşturur.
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
        // running görev bitmeden boşalır: bekleyen biri bitmiş göreve yeniden takılmaz.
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

    /// Seçilen klasör varsayılanın yerine geçmez, onunla birlikte okunur.
    func use(extraRoot: URL) async {
        UserDefaults.standard.set(extraRoot.path(percentEncoded: false), forKey: Reader.extraRootKey)
        await refreshAgain()
    }

    /// Süren tarama yeni klasörü ya da içe aktarılanı görmemiş olabilir.
    func refreshAgain() async {
        while let running { await running.value }
        await refresh()
    }

    /// Dışa aktarılacak bir şey var mı.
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
        // İki araç da kullanılıyorken tek araç sayılıyorsa hangisi olduğu: yoksa "0 · $0.00" bozuk sanılır.
        let tool = data.map { $0.available.count > 1 && $0.sources.count == 1 ? ($0.hasClaude ? "Claude " : "Codex ") : "" } ?? ""
        return tool + menuDisplay.text(tokens: r.today.tokens.total, cost: r.today.cost, partial: r.today.unpricedMessages > 0) + arrow
    }

    /// Menü çubuğunda ne gösterileceği; değişince başlık hemen yenilenir.
    var menuDisplay = MenuDisplay.load(from: .standard) {
        didSet { menuDisplay.save(to: .standard) }
    }

    /// Sayılar menü çubuğu yerine çentiğin altındaki şeritte; menü çubuğunda yalnız simge kalır.
    var notch = UserDefaults.standard.bool(forKey: "notch") {
        didSet { UserDefaults.standard.set(notch, forKey: "notch") }
    }

    /// Önemli anda şeridin alt satırı kendiliğinden açılır.
    var notchAlerts = UserDefaults.standard.object(forKey: "notchAlerts") as? Bool ?? true {
        didSet { UserDefaults.standard.set(notchAlerts, forKey: "notchAlerts") }
    }

    /// Şeridin yuvaları: sol, sağ, fare gelince alt.
    var notchItems = NotchItem.load() {
        didSet { NotchItem.save(notchItems) }
    }
}

actor Reader {
    static let extraRootKey = "extraLogRoot"
    /// Geliştirme: TOKENGLASS_DIR ile gerçek depoya dokunmadan kopyada çalışılır.
    static let storeURL = (ProcessInfo.processInfo.environment["TOKENGLASS_DIR"].map { URL(filePath: $0) }
        ?? URL.applicationSupportDirectory.appending(path: "Tokenglass")).appending(path: "tokenglass.sqlite")
    private var scanner: (Store, LogScanner)?
    /// Kapanmış haftalar, seçime göre; anahtar değişmedikçe yeniden hesaplanmaz.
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
        // Parmak izi makine etiketini ve başlıkları görmez.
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
        // Hepsi seçiliyken süzgeç yok.
        let only = on == available ? nil : on.first
        // Geçen haftanın başı her zaman dünden öncedir; oturum zinciri için biraz daha geriden başlanır.
        let anchor = try store.sessionAnchor(before: WeekReport.start(for: now))
        // Özet bir hafta daha geriye bakar; tek okuma ikisine de yeter.
        let wide = try store.messages(from: min(anchor, RecapReport.from(now: now)), only: only)
        let messages = Array(wide.drop { $0.time < anchor })
        // 5 saatlik pencere, limit ve cache ısısı Claude'undur: seçim ne olursa olsun yalnız onun adımlarından.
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
        // Günlük olağan, seçilen araçların hepsinin yedi günü dolunca söylenir: yeni başlanan araç "olağanın üstü" gösterirdi.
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
        // Kullanıcının girdiği sıfırlanma yalnız uyarıyı hizalar; oturumlar ve "limite takıldı" işaretleri loglardan kalır.
        data.limit = LimitForecast(messages: claude, limits: limits + [LimitEvent.load(from: .standard)].compactMap { $0 }, now: now)
        data.lastLimit = limits.last
        // Claude aboneliğinin fiyatı Codex'in tutarıyla kıyaslanmaz.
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
