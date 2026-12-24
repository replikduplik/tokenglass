import Foundation
import Synchronization

/// Claude masaüstü uygulamasının SSH oturumları. Uygulama uzak logun kopyasını bu Mac'te
/// `projects/ssh-<oturum>/` altında tutar; oturumun hangi makinede çalıştığını kendi kayıtlarına yazar.
public final class SSHSessions: Sendable {
    /// `~/Library/Application Support/Claude`.
    public let dir: URL

    private struct Record {
        var stamp: [FileAttributeKey: AnyHashable]
        /// nil: SSH oturumu değil ya da kayıt henüz eksik.
        var session: (id: String, host: String)?
        /// Aynı sohbetin uygulamanın geçtiği eski CLI oturumları; onlara artık yazılamaz.
        var prior: [String] = []
        var current: String?
    }
    /// Kayıtlar dosya başına saklanır; yalnız değişen dosya yeniden ayrıştırılır.
    private let cache = Mutex<(records: [String: Record], parsed: Int)>(([:], 0))

    public init(dir: URL) { self.dir = dir }

    public static let standard = SSHSessions(dir: URL.applicationSupportDirectory.appending(path: "Claude"))

    /// Bugüne kadar ayrıştırılan kayıt sayısı (test için).
    var parsed: Int { cache.withLock { $0.parsed } }

    /// Oturum kimliğinden makine adına. Bulunamayan kimlik her taramada yeniden aranır:
    /// uygulama kaydı logdan sonra yazmış ya da sonradan tamamlamış olabilir.
    func machines(for ids: Set<String>) -> [String: String] {
        read().filter { ids.contains($0.key) }
    }

    /// Uygulamanın sohbet içinde geride bıraktığı CLI oturumları. Bir kayıtta güncel olan hiç sayılmaz.
    public func superseded() -> Set<String> {
        let r = records()
        return Set(r.flatMap(\.prior)).subtracting(r.compactMap(\.current))
    }

    /// Makine adı uygulamadaki bağlantının adıdır ("PC"); bağlantı silinmişse adres.
    /// Etiket bir kez yazılıp değişmediği için bağlantı adları okunamıyorsa hiçbir ad verilmez.
    func read() -> [String: String] {
        guard let connections = connections() else { return [:] }
        let hosts = Dictionary(connections.map { ($0.host, $0.name) }) { a, _ in a }
        var names: [String: String] = [:]
        for s in records().compactMap(\.session) { names[s.id] = hosts[s.host].flatMap { $0.isEmpty ? nil : $0 } ?? s.host }
        return names
    }

    /// The app's SSH connections; nil if they can't be read.
    public func connections() -> [(name: String, host: String)]? {
        (json(dir.appending(path: "ssh_configs.json"))?["configs"] as? [[String: Any]])?.compactMap { c in
            guard let host = c["sshHost"] as? String, let name = c["name"] as? String else { return nil }
            return (name.trimmingCharacters(in: .whitespacesAndNewlines), host)
        }
    }

    /// Damga kilidin dışına çıkmaz (Sendable değil); yalnız ayrıştırılan alanlar döner.
    private func records() -> [(session: (id: String, host: String)?, prior: [String], current: String?)] {
        cache.withLock { c in
            var seen: [String: Record] = [:]
            for f in files() {
                let path = f.path(percentEncoded: false)
                guard let a = try? FileManager.default.attributesOfItem(atPath: path) else { continue }
                let stamp = a.filter { [.modificationDate, .size, .systemFileNumber].contains($0.key) } as? [FileAttributeKey: AnyHashable] ?? [:]
                if let old = c.records[path], old.stamp == stamp {
                    seen[path] = old
                } else if let s = json(f) {
                    c.parsed += 1
                    let host = (s["sshConfig"] as? [String: Any])?["sshHost"] as? String ?? ""
                    let id = s["cliSessionId"] as? String
                    seen[path] = Record(stamp: stamp, session: id.flatMap { host.isEmpty ? nil : ($0, host) },
                                        prior: s["priorCliSessionIds"] as? [String] ?? [], current: id)
                }
            }
            c.records = seen
            return seen.values.map { ($0.session, $0.prior, $0.current) }
        }
    }

    /// claude-code-sessions/<hesap>/<kurulum>/local_<id>.json
    private func files() -> [URL] {
        func list(_ u: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? [] }
        return list(dir.appending(path: "claude-code-sessions")).flatMap(list).flatMap(list)
            .filter { $0.lastPathComponent.hasPrefix("local_") && $0.pathExtension == "json" }
    }

    private func json(_ url: URL) -> [String: Any]? {
        (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
}
