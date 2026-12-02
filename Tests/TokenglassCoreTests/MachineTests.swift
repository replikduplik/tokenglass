import Foundation
import Testing
@testable import TokenglassCore

@Suite struct MachineTests {
    let s = Sandbox()
    /// Sahte masaüstü uygulaması kaydı: `PC` adlı bağlantı ve iki SSH oturumu.
    let app = FileManager.default.temporaryDirectory.appending(path: "tokenglass-app-\(UUID())")

    init() throws {
        try json("ssh_configs.json", #"{"configs":[{"name":"PC","sshHost":"10.0.0.5","id":"x"}]}"#)
        try json("claude-code-sessions/acct/inst/local_a.json", #"{"cliSessionId":"c1","sshConfig":{"sshHost":"10.0.0.5"}}"#)
        try json("claude-code-sessions/acct/inst/local_b.json", #"{"cliSessionId":"c2","sshConfig":{"sshHost":"box.lan"}}"#)
        try json("claude-code-sessions/acct/inst/local_c.json", #"{"cliSessionId":"c3"}"#)
    }

    private func json(_ rel: String, _ text: String) throws {
        let url = app.appending(path: rel)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func scan(_ sessions: SSHSessions) throws {
        try LogScanner(root: s.root, store: s.store, sessions: sessions).scan()
    }

    /// Bir kayıtta eski olan, başka kayıtta güncelse geride kalmış sayılmaz.
    @Test func gerideKalanOturumlar() throws {
        try json("claude-code-sessions/acct/inst/local_e.json", #"{"cliSessionId":"c6","priorCliSessionIds":["c4","c5","c1"]}"#)
        #expect(SSHSessions(dir: app).superseded() == ["c4", "c5"])
    }

    @Test func oturumKayitlariMakineAdinaCevrilir() {
        #expect(SSHSessions(dir: app).read() == ["c1": "PC", "c2": "box.lan"])
        #expect(SSHSessions(dir: app.appending(path: "yok")).read().isEmpty)
    }

    @Test func sshKopyasiUzakMakineyeSayilir() throws {
        try s.write("-Users-u-p/l1.jsonl", msg("a", t: "2026-11-10T10:00:00.000Z"))
        try s.write("ssh-c1/c1.jsonl", msg("b", t: "2026-11-10T11:00:00.000Z"))
        try s.write("ssh-c1/c1/subagents/agent-1.jsonl", msg("c", t: "2026-11-10T11:30:00.000Z"))
        try s.write("ssh-c2/c2.jsonl", msg("d", t: "2026-11-10T12:00:00.000Z"))
        try s.write("ssh-c3/c3.jsonl", msg("e", t: "2026-11-10T13:00:00.000Z"))
        try scan(SSHSessions(dir: app))
        #expect(try s.store.messages().map(\.machine) == ["", "PC", "PC", "box.lan", ""])
    }

    @Test func dahaOnceOkunmusGecmisDeEtiketlenir() throws {
        try s.write("ssh-c1/c1.jsonl", msg("a"))
        try LogScanner(root: s.root, store: s.store, sessions: nil).scan()
        #expect(try s.store.messages().map(\.machine) == [""])
        try scan(SSHSessions(dir: app))
        #expect(try s.store.messages().map(\.machine) == ["PC"])
    }

    @Test func uygulamaOturumuSilseDeEtiketKalir() throws {
        try s.write("ssh-c1/c1.jsonl", msg("a"))
        try scan(SSHSessions(dir: app))
        try FileManager.default.removeItem(at: app)
        try scan(SSHSessions(dir: app))
        #expect(try s.store.messages().map(\.machine) == ["PC"])
    }

    @Test func yeniOturumIcinKayitlarYenidenOkunur() throws {
        let sessions = SSHSessions(dir: app)
        try s.write("ssh-c1/c1.jsonl", msg("a"))
        try scan(sessions)
        try json("claude-code-sessions/acct/inst/local_d.json", #"{"cliSessionId":"c4","sshConfig":{"sshHost":"10.0.0.5"}}"#)
        try s.write("ssh-c4/c4.jsonl", msg("b", t: "2026-11-10T11:00:00.000Z"))
        try scan(sessions)
        #expect(try s.store.messages().map(\.machine) == ["PC", "PC"])
    }

    /// Kayıt logdan sonra yazılırsa oturum, uygulama yeniden başlamadan etiketlenir.
    @Test func gecGelenKayitYenidenDenenir() throws {
        let sessions = SSHSessions(dir: app)
        try s.write("ssh-c4/c4.jsonl", msg("a"))
        try scan(sessions)
        #expect(try s.store.messages().map(\.machine) == [""])
        try json("claude-code-sessions/acct/inst/local_d.json", #"{"cliSessionId":"c4"}"#)
        try scan(sessions)
        #expect(try s.store.messages().map(\.machine) == [""])
        // Aynı dosya sonradan tamamlanır.
        try json("claude-code-sessions/acct/inst/local_d.json", #"{"cliSessionId":"c4","sshConfig":{"sshHost":"10.0.0.5"}}"#)
        try scan(sessions)
        #expect(try s.store.messages().map(\.machine) == ["PC"])
    }

    /// Etiket bir kez yazılır: bağlantı adları okunamıyorken adres yazılmaz, beklenir.
    @Test(arguments: [nil, "{\"configs\":[{\"na", "{}"]) func adlarOkunamazsaEtiketYazilmaz(broken: String?) throws {
        let good = try Data(contentsOf: app.appending(path: "ssh_configs.json"))
        let sessions = SSHSessions(dir: app)
        try s.write("ssh-c1/c1.jsonl", msg("a"))
        try s.write("ssh-c2/c2.jsonl", msg("b", t: "2026-11-10T12:00:00.000Z"))
        if let broken { try json("ssh_configs.json", broken) } else { try FileManager.default.removeItem(at: app.appending(path: "ssh_configs.json")) }
        try scan(sessions)
        #expect(try s.store.messages().map(\.machine) == ["", ""])
        try good.write(to: app.appending(path: "ssh_configs.json"))
        try scan(sessions)
        #expect(Set(try s.store.messages().map(\.machine)) == ["PC", "box.lan"])
    }

    /// Değişmeyen kayıt yeniden ayrıştırılmaz, silinen kayıt bellekte kalmaz.
    @Test func yalnizDegisenKayitOkunur() throws {
        let sessions = SSHSessions(dir: app)
        _ = sessions.read()
        #expect(sessions.parsed == 3)
        _ = sessions.read()
        #expect(sessions.parsed == 3)
        try json("claude-code-sessions/acct/inst/local_c.json", #"{"cliSessionId":"c3","sshConfig":{"sshHost":"10.0.0.5"}}"#)
        #expect(sessions.read()["c3"] == "PC" && sessions.parsed == 4)
        try FileManager.default.removeItem(at: app.appending(path: "claude-code-sessions/acct/inst/local_c.json"))
        #expect(sessions.read()["c3"] == nil)
    }

    @Test func tekMakinedeKirilimYok() {
        let m = Message(time: .now, chatID: "c", isSubagent: false, model: "claude-opus-5-5", speed: "standard",
                        tokens: TokenCounts(input: 0, output: 10, write5m: 0, write1h: 0, cacheRead: 0))
        #expect([m, m].machineParts().isEmpty)
        var r = m
        r.machine = "PC"
        r.tokens.output = 30
        let parts = [m, r, r].machineParts()
        #expect(parts.map(\.name) == ["PC", "This Mac"])
        #expect(parts.map(\.summary.tokens.output) == [60, 10])
    }

    @Test func linuxEvKlasoru() {
        #expect(ProjectName.display("/home/trau/Projects/tokenglass") == "tokenglass")
        #expect(ProjectName.display("/home/trau") == "Home folder")
    }
}
