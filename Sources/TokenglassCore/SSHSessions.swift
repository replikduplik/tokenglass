import Foundation
import Synchronization

/// The Claude desktop app's SSH sessions. The app keeps a copy of the remote log on this Mac under
/// `projects/ssh-<session>/` and writes which computer the session ran on to its own records.
public final class SSHSessions: Sendable {
    /// `~/Library/Application Support/Claude`.
    public let dir: URL

    private struct Record {
        var stamp: [FileAttributeKey: AnyHashable]
        /// nil: not an SSH session, or the record is still incomplete.
        var session: (id: String, host: String)?
        /// Older CLI sessions of the same chat that the app moved on from; nothing can be written to them anymore.
        var prior: [String] = []
        var current: String?
    }
    /// Records are kept per file; only a changed file is parsed again.
    private let cache = Mutex<(records: [String: Record], parsed: Int)>(([:], 0))

    public init(dir: URL) { self.dir = dir }

    public static let standard = SSHSessions(dir: URL.applicationSupportDirectory.appending(path: "Claude"))

    /// Number of records parsed so far (for tests).
    var parsed: Int { cache.withLock { $0.parsed } }

    /// From session id to computer name. An id that isn't found is looked up again at every scan:
    /// the app may have written the record after the log, or completed it later.
    func machines(for ids: Set<String>) -> [String: String] {
        read().filter { ids.contains($0.key) }
    }

    /// CLI sessions the app left behind within a chat. One that is current in any record never counts.
    public func superseded() -> Set<String> {
        let r = records()
        return Set(r.flatMap(\.prior)).subtracting(r.compactMap(\.current))
    }

    /// The computer's name is the connection's name in the app ("PC"), or the address if the connection was deleted.
    /// A label is written once and never changes, so if the connection names can't be read, no name is given.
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

    /// The stamp doesn't leave the lock (it isn't Sendable); only the parsed fields are returned.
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

    /// claude-code-sessions/<account>/<installation>/local_<id>.json
    private func files() -> [URL] {
        func list(_ u: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? [] }
        return list(dir.appending(path: "claude-code-sessions")).flatMap(list).flatMap(list)
            .filter { $0.lastPathComponent.hasPrefix("local_") && $0.pathExtension == "json" }
    }

    private func json(_ url: URL) -> [String: Any]? {
        (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
}
