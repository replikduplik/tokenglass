import Foundation
import Synchronization

/// Claude masaüstü uygulamasının SSH oturumları. Uygulama uzak logun kopyasını bu Mac'te
/// `projects/ssh-<oturum>/` altında tutar; oturumun hangi makinede çalıştığını kendi kayıtlarına yazar.
public final class SSHSessions: Sendable {
    /// `~/Library/Application Support/Claude`.
    public let dir: URL
    private let cache = Mutex<(names: [String: String], tried: Set<String>)>(([:], []))

    public init(dir: URL) { self.dir = dir }

    public static let standard = SSHSessions(dir: URL.applicationSupportDirectory.appending(path: "Claude"))

    /// Oturum kimliğinden makine adına. Bilinmeyen kimlik görülünce kayıtlar bir kez yeniden okunur.
    func machines(for ids: Set<String>) -> [String: String] {
        cache.withLock { c in
            if !ids.subtracting(c.names.keys).subtracting(c.tried).isEmpty {
                c.names = read()
                c.tried.formUnion(ids)
            }
            return c.names.filter { ids.contains($0.key) }
        }
    }

    /// Makine adı uygulamadaki bağlantının adıdır ("PC"); bağlantı silinmişse adres.
    func read() -> [String: String] {
        var hosts: [String: String] = [:]
        if let configs = json(dir.appending(path: "ssh_configs.json"))?["configs"] as? [[String: Any]] {
            for c in configs {
                if let host = c["sshHost"] as? String, let name = c["name"] as? String, hosts[host] == nil {
                    hosts[host] = name.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        var names: [String: String] = [:]
        let fm = FileManager.default
        let sessions = dir.appending(path: "claude-code-sessions")
        // claude-code-sessions/<hesap>/<kurulum>/local_<id>.json
        for a in (try? fm.contentsOfDirectory(at: sessions, includingPropertiesForKeys: nil)) ?? [] {
            for b in (try? fm.contentsOfDirectory(at: a, includingPropertiesForKeys: nil)) ?? [] {
                for f in (try? fm.contentsOfDirectory(at: b, includingPropertiesForKeys: nil)) ?? []
                where f.lastPathComponent.hasPrefix("local_") && f.pathExtension == "json" {
                    guard let s = json(f), let id = s["cliSessionId"] as? String,
                          let host = (s["sshConfig"] as? [String: Any])?["sshHost"] as? String, !host.isEmpty
                    else { continue }
                    names[id] = hosts[host].flatMap { $0.isEmpty ? nil : $0 } ?? host
                }
            }
        }
        return names
    }

    private func json(_ url: URL) -> [String: Any]? {
        (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
}
