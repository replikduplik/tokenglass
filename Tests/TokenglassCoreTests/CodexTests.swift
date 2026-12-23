import Foundation
import GRDB
import Testing
@testable import TokenglassCore

private let day = "2026-12-20T"

private func meta(_ cwd: String = "/p/a") -> String {
    #"{"timestamp":"\#(day)09:00:00.000Z","type":"session_meta","payload":{"id":"t1","cwd":"\#(cwd)"}}"# + "\n"
}

private func step(_ id: String, thread: String = "t1", session: String = "t1", model: String = "gpt-6.3-astra", input: Int = 1000,
                  cached: Int = 800, written: Int = 50, out: Int = 20, t: String = "10:00:00.000Z") -> String {
    #"{"timestamp":"\#(day)\#(t)","ordinal":3,"type":"token_usage_record","payload":{"thread_id":"\#(thread)","session_id":"\#(session)","response_id":"\#(id)","model":"\#(model)","usage":{"input_tokens":\#(input),"cached_input_tokens":\#(cached),"cache_write_input_tokens":\#(written),"output_tokens":\#(out),"reasoning_output_tokens":5,"total_tokens":\#(input + out)}}}"# + "\n"
}

/// Codex'in kopyaladığı Claude Code sohbetlerinde yalnız bu satır vardır.
private func count(_ limits: String = "null", t: String = "10:00:00.000Z") -> String {
    #"{"timestamp":"\#(day)\#(t)","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":9,"output_tokens":9}},"rate_limits":\#(limits)}}"# + "\n"
}

private func limits(_ used: Double, reset: String, week: Int, weekReset: String) -> String {
    func at(_ s: String) -> Int { Int(LogParser.date(s)!.timeIntervalSince1970) }
    return #"{"limit_id":"codex","primary":{"used_percent":\#(used),"window_minutes":300,"resets_at":\#(at(reset))},"secondary":{"used_percent":\#(week),"window_minutes":10080,"resets_at":\#(at(weekReset))}}"#
}

@Suite struct CodexTests {
    let s = Sandbox()
    private let gmt = { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }()
    private let file = "sessions/2026/12/20/rollout-t1.jsonl"

    private func scan(chunk: Int = 4 << 20) throws -> ScanResult {
        try LogScanner(root: s.root, store: s.store, source: .codex, chunkSize: chunk).scan()
    }

    /// Codex'in toplamı girdi + çıktı; ayrılan parçalar aynı toplamı vermeli.
    @Test func girdiParcalaraAyrilirToplamDegismez() throws {
        try s.write(file, meta() + step("r1"))
        #expect(try scan().newMessages == 1)
        let m = try #require(try s.store.messages().first)
        #expect(m.tokens == TokenCounts(input: 150, output: 20, write5m: 50, cacheRead: 800) && m.tokens.total == 1020)
        #expect(m.chatID == "codex:t1" && m.project == "/p/a" && m.source == .codex && !m.isSubagent)
        #expect(try scan().changedFiles == 0)
    }

    @Test func altAjanAnaSohbeteYazilir() throws {
        try s.write(file, meta() + step("r1"))
        try s.write("sessions/2026/12/20/rollout-t2.jsonl", meta("/p/a") + step("r2", thread: "t2"))
        _ = try scan()
        #expect(try s.store.messages().map(\.chatID) == ["codex:t1", "codex:t1"])
        #expect(try s.store.messages().map(\.isSubagent) == [false, true])
    }

    @Test func iceAktarilanClaudeSohbetiSayilmaz() throws {
        try s.write(file, meta() + count() + count())
        #expect(try scan().newMessages == 0)
        #expect(try s.store.isEmpty())
    }

    @Test func arsiveTasinanOturumIkiKezSayilmaz() throws {
        try s.write(file, meta() + step("r1"))
        _ = try scan()
        try FileManager.default.removeItem(at: s.root.appending(path: file))
        try s.write("archived_sessions/rollout-t1.jsonl", meta() + step("r1"))
        #expect(try scan().newMessages == 0)
        #expect(try s.store.messages().count == 1)
    }

    @Test(arguments: [7, 333, 4096]) func devamEdenDosyaProjesiniUnutmaz(chunk: Int) throws {
        try s.write(file, meta() + step("r1"))
        _ = try scan(chunk: chunk)
        try s.append(file, step("r2", t: "11:00:00.000Z") + "{bozuk \"token_usage_record\"\n")
        #expect(try scan(chunk: chunk).newMessages == 1)
        #expect(try s.store.messages().map(\.project) == ["/p/a", "/p/a"])
    }

    @Test func baslikListedenGelirSonuncusuKalir() throws {
        try s.write("session_index.jsonl", #"{"id":"t1","thread_name":"ilk"}"# + "\n" + #"{"id":"t1","thread_name":"son"}"# + "\n")
        _ = try scan()
        #expect(try s.store.titles() == ["codex:t1": "son"])
    }

    @Test func yalnizOturumKlasorleriOkunur() throws {
        try s.write("worktrees/x/log.jsonl", meta() + step("r1"))
        #expect(try scan().newMessages == 0)
    }

    @Test func depoAracaGoreSuzer() throws {
        try s.write(file, meta() + step("r1", t: "05:00:00.000Z") + step("r2"))
        _ = try scan()
        try s.write("p/s1.jsonl", msg("a", t: "\(day)12:00:00.000Z"))
        try s.scan()
        let all = try s.store.messages()
        #expect(all.map(\.source) == [.codex, .codex, .claude])
        for src in UsageSource.allCases {
            let own = all.filter { $0.source == src }
            #expect(try s.store.messages(only: src) == own)
            #expect(try s.store.firstMessage(only: src) == own.first?.time)
            #expect(try s.store.activity(only: src).count == own.count)
            #expect(try s.store.usedQuarters(from: .distantPast, to: .distantFuture, only: src).count == own.count)
        }
        #expect(try Set([nil, .claude, .codex].map { try s.store.fingerprint(before: .distantFuture, only: $0) }).count == 3)
    }

    @Test func disaAktarilanGecmisteAracKorunur() throws {
        try s.write(file, meta() + step("r1"))
        _ = try scan()
        let out = s.root.appending(path: "yedek.tokenglass"), other = Sandbox()
        try s.store.exportHistory(to: out)
        _ = try other.store.importHistory(from: out)
        #expect(try other.store.messages() == s.store.messages())
        #expect(try other.store.messages().map(\.source) == [.codex])
        #expect(try migrations(out).contains("codex"))
    }

    /// 1.1.1 tanımadığı göçü görünce "newer" der; yalnız Claude taşıyan dosyayı açmaya devam etmeli.
    @Test func claudeDosyasiIsaretlenmez() throws {
        try s.write("p/s1.jsonl", msg("a"))
        try s.scan()
        let out = s.root.appending(path: "yedek.tokenglass")
        try s.store.exportHistory(to: out)
        #expect(try migrations(out) == Store.migrator.migrations)
    }

    private func migrations(_ url: URL) throws -> [String] {
        try DatabaseQueue(path: url.path(percentEncoded: false)).read { try String.fetchAll($0, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid") }
    }

    @Test(arguments: [(89, false), (90, true)]) func dolmakUzereOlanLimitUyarir(_ used: Int, _ low: Bool) throws {
        let line = Data(count(limits(5, reset: "\(day)13:00:00Z", week: used, weekReset: "2026-12-26T00:00:00Z")).utf8)
        #expect(CodexLimit(line: line, now: LogParser.date("\(day)11:00:00.000Z")!)?.isLow == low)
    }

    @Test(arguments: [("gpt-6.3-astra", "Astra"), ("gpt-6.1-terra", "Terra"), ("gpt-5.5", "gpt-5.5"), ("claude-opus-5-6", "Opus")])
    func modelinKisaAdi(_ model: String, _ name: String) { #expect(MonthReport.family(model) == name) }

    /// Claude'un 5 saatlik zinciri 11 saatlik boşlukta kopar; aradaki Codex adımı boşluğu doldurmaz.
    @Test func codexClaudePenceresiniUzatmaz() throws {
        try s.write("p/s1.jsonl", msg("a", t: "\(day)01:00:00.000Z") + msg("b", t: "\(day)12:00:00.000Z"))
        try s.scan()
        try s.write(file, meta() + step("r1", t: "06:00:00.000Z"))
        _ = try scan()
        #expect(try s.store.sessionAnchor(before: .distantFuture) == LogParser.date("\(day)12:00:00.000Z"))
    }

    @Test func fiyatlarKisaVeUzunTarife() {
        func cost(_ model: String, _ t: TokenCounts) -> Double? { PriceTable.builtin.cost(of: message(0, model, tokens: t)) }
        let m = 1_000_000
        #expect(abs(cost("gpt-6.3-astra", TokenCounts(output: m))! - 40) < 1e-9)
        #expect(abs(cost("gpt-6.3-astra", TokenCounts(input: 1000, output: 1000, write5m: 1000, cacheRead: 100_000))! - 0.098) < 1e-9)
        #expect(abs(cost("gpt-6.3-astra", TokenCounts(input: 1, cacheRead: 272_000))! - (16 + 272_000 * 0.8) / 1e6) < 1e-9)
        #expect(cost("codex-auto-review", TokenCounts(input: m)) == 0)
    }

    @Test func limitSonSatirdanOkunur() throws {
        let now = LogParser.date("\(day)11:00:00.000Z")!
        try s.write(file, count(limits(5, reset: "\(day)13:00:00Z", week: 3, weekReset: "2026-12-26T00:00:00Z"))
            + count(limits(17.4, reset: "\(day)13:00:00Z", week: 8, weekReset: "2026-12-26T00:00:00Z")) + count())
        let l = try #require(CodexLimit.read(root: s.root, now: now))
        #expect(l.short?.used == 17 && l.week?.used == 8)
        #expect(l.text(now: now, calendar: gmt) == "Codex limit: 17% used, resets 13:00 · weekly 8%" && !l.isLow)
        // Kapanan pencerenin yüzdesi bayattır.
        let later = CodexLimit.read(root: s.root, now: now + 3 * 3600)
        #expect(later?.text(now: now, calendar: gmt) == "Codex weekly limit: 8% used, resets Sat")
        // Sıfırlanacağı gün, gün adı yerine saat.
        #expect(later?.text(now: LogParser.date("2026-12-26T00:00:00Z")!, calendar: gmt) == "Codex weekly limit: 8% used, resets 00:00")
        #expect(CodexLimit.read(root: s.root, now: now + 7 * 86400) == nil)
    }

    @Test func codexCalismaKopyasiAnaProjeyeSayilir() {
        #expect(ProjectName.display("/Users/x/.codex/worktrees/deneme/uygulama/src") == "uygulama")
    }
}

@Suite struct UsageSourceTests {
    @Test func sonBasiliDugmeKalkmaz() {
        #expect(UsageSource.toggle(.claude, in: [.claude, .codex]) == [.codex])
        #expect(UsageSource.toggle(.codex, in: [.codex]) == [.codex])
        #expect(UsageSource.toggle(.claude, in: [.codex]) == [.claude, .codex])
    }

    @Test func kullanimiOlmayanSecimYokSayilir() {
        #expect(UsageSource.shown([.codex], of: [.claude]) == [.claude])
        #expect(UsageSource.shown([.codex], of: [.claude, .codex]) == [.codex])
        #expect(UsageSource.shown([.claude, .codex], of: [.claude]) == [.claude])
    }

    @Test func secimSaklanirKayitYoksaHepsi() throws {
        let name = "tokenglass-\(UUID())", d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        #expect(UsageSource.load(from: d) == [.claude, .codex])
        UsageSource.save([.codex], to: d)
        #expect(UsageSource.load(from: d) == [.codex])
    }
}
