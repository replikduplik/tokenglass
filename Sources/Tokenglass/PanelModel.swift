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
    private var loop: Task<Void, Never>?
    /// Süren tarama; bitmesini beklemek isteyen ona `await` eder.
    private var running: Task<Void, Never>?

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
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
            let (d, failed) = try await reader.read(at: now)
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
        return menuDisplay.text(tokens: r.today.tokens.total, cost: r.today.cost, partial: r.today.unpricedMessages > 0) + arrow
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
    /// Kapanmış haftalar; anahtar değişmedikçe yeniden hesaplanmaz.
    private var closed: (key: String, weeks: [HistoryReport.Week])?
    private var closedMonths: (key: String, months: [MonthReport.Month])?

    private func open() throws -> (Store, LogScanner) {
        if scanner == nil {
            try FileManager.default.createDirectory(at: Self.storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let store = try Store(path: Self.storeURL.path(percentEncoded: false))
            scanner = (store, LogScanner(store: store))
        }
        return scanner!
    }

    func exportHistory(to url: URL) throws { try open().0.exportHistory(to: url) }

    func historyRange(of url: URL) throws -> ClosedRange<Date>? { try HistoryFile.range(of: url) }

    func importHistory(from url: URL) throws -> HistoryImport {
        // Parmak izi makine etiketini ve başlıkları görmez.
        defer { closed = nil; closedMonths = nil }
        return try open().0.importHistory(from: url)
    }

    func read(at date: Date?) throws -> (PanelData, failed: Int) {
        let (store, logs) = try open()
        var failed = try logs.scan().failed.count
        let extra = UserDefaults.standard.string(forKey: Self.extraRootKey).map { URL(filePath: $0) }
        if let extra { failed += try LogScanner(root: extra, store: store).scan().failed.count }
        let now = date ?? Date()
        // Geçen haftanın başı her zaman dünden öncedir; oturum zinciri için biraz daha geriden başlanır.
        let anchor = try store.sessionAnchor(before: WeekReport.start(for: now))
        // Özet bir hafta daha geriye bakar; tek okuma ikisine de yeter.
        let wide = try store.messages(from: min(anchor, RecapReport.from(now: now)))
        let messages = Array(wide.drop { $0.time < anchor })
        let titles = try store.titles(), first = try store.firstMessage()
        let limits = try store.limitEvents()
        let sessions = SessionReport(messages: messages, limits: limits, now: now)
        var firstRun: FirstRun?
        if try store.isEmpty() {
            let root = (extra ?? logs.root).path(percentEncoded: false)
            let path = (root as NSString).abbreviatingWithTildeInPath
            firstRun = FileManager.default.fileExists(atPath: root) ? .noUsage(path) : .noFolder(path)
        }
        let tools = try store.toolCalls(from: WeekReport.start(for: now), to: now)
        var data = PanelData(firstRun: firstRun,
                             today: TodayReport(messages: messages, first: first, now: now),
                             week: WeekReport(messages: messages, now: now),
                             recap: RecapReport(messages: wide,
                                                activity: try store.activity(), now: now),
                             why: WhyReport(messages: messages, titles: titles,
                                            chatStarts: try store.chatStarts(), now: now),
                             glass: GlassReport(messages: messages, now: now),
                             glassWhole: GlassReport(messages: messages, now: now, wholeYesterday: true),
                             race: try history(store, messages, first ?? now, now),
                             month: try months(store, titles, first ?? now, now),
                             rhythm: RhythmReport(sessions: sessions, messages: messages, now: now),
                             rhythmPage: RhythmPageReport(times: try store.usedQuarters(from: RhythmPageReport.from(now: now), to: now),
                                                          first: first,
                                                          limited: sessions.days.flatMap { $0.this + $0.last }.filter(\.confirmed).map(\.start),
                                                          turns: try store.turns(from: RhythmPageReport.weekStart(now: now), to: now), now: now),
                             whyPage: WhyPageReport(messages: messages, titles: titles, tools: tools,
                                                    prompts: try store.turnStarts(from: WeekReport.start(for: now), to: now), now: now),
                             addons: AddonsReport(messages: messages, loads: try store.addonLoads(from: WeekReport.start(for: now)),
                                                  uses: try store.addonUses(), tools: tools,
                                                  config: .read(projects: Set(messages.compactMap(\.project))), now: now))
        let heats = SessionHeat.sessions(messages, now: now, titles: titles, excluding: SSHSessions.standard.superseded())
        data.today.heat = SessionHeat.byProject(heats, now: now)
        data.today.resume = ResumeReport(heats, now: now, newStart: data.why.openingLoad)
        // Kullanıcının girdiği sıfırlanma yalnız uyarıyı hizalar; oturumlar ve "limite takıldı" işaretleri loglardan kalır.
        data.limit = LimitForecast(messages: messages, limits: limits + [LimitEvent.load(from: .standard)].compactMap { $0 }, now: now)
        data.lastLimit = limits.last
        data.month.plan = Plan.read()
        return (data, failed)
    }

    private func months(_ store: Store, _ titles: [String: String], _ first: Date, _ now: Date) throws -> MonthReport {
        let start = MonthReport.start(of: now)
        let key = "\(start.timeIntervalSince1970) \(TimeZone.current.identifier) \(try store.fingerprint(before: start))"
        if closedMonths?.key != key {
            closedMonths = (key, MonthReport.closedMonths(messages: try store.messages(to: start), first: first, now: now))
        }
        let closed = closedMonths!.months
        return MonthReport(closed: closed, messages: try store.messages(from: MonthReport.from(now: now, closed: closed)), first: first, now: now,
                           titles: titles)
    }

    private func history(_ store: Store, _ messages: [Message], _ first: Date, _ now: Date) throws -> HistoryReport {
        let monday = HistoryReport.monday(of: now)
        let key = "\(monday.timeIntervalSince1970) \(TimeZone.current.identifier) \(try store.fingerprint(before: monday))"
        if closed?.key != key {
            closed = (key, HistoryReport.closedWeeks(messages: try store.messages(to: monday), first: first, now: now))
        }
        return HistoryReport(closed: closed!.weeks, messages: messages, first: first, now: now)
    }
}
