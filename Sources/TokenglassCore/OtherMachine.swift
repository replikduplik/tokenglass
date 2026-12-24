import Foundation

/// Another computer whose logs are read over SSH, as kept in the settings.
public struct OtherMachine: Codable, Equatable, Sendable, Identifiable {
    /// What `ssh` is called with: `user@host`, or a name from `~/.ssh/config`.
    public var host: String
    /// Its label in the usage; chats keep it even after the computer is removed.
    public var name: String
    /// All of its logs were read at least once.
    public var wasRead = false
    /// Kept because later scans read only new lines.
    public var codexLimit: CodexLimit?

    public var id: String { host }

    public init(host: String, name: String) {
        self.host = host
        self.name = name
    }

    static let key = "otherMachines"

    public static func load(from defaults: UserDefaults) -> [OtherMachine] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([OtherMachine].self, from: $0) } ?? []
    }

    public static func save(_ all: [OtherMachine], to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(all), forKey: key)
    }

    /// The address in what the user typed or pasted ("ssh me@box"); nil if `ssh` could take it for something else.
    public static func host(from input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("ssh ") { s = String(s.dropFirst(4)).trimmingCharacters(in: .whitespaces) }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "@.:-_%[]/"))
        guard !s.isEmpty, !s.hasPrefix("-"), s.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return s
    }

    /// The desktop app's name for the same computer, so its sessions there don't show up as a second one; otherwise the address.
    /// `target`: where an address leads (`RemoteShell.target`), as `me@box` and `box` can be the same.
    public static func name(for host: String, connections: [(name: String, host: String)], target: (String) -> String?) -> String {
        let named = connections.filter { !$0.name.isEmpty }
        if let c = named.first(where: { $0.host == host }) { return c.name }
        if let t = target(host), let c = named.first(where: { target($0.host) == t }) { return c.name }
        let bare = host.hasPrefix("ssh://") ? String(host.dropFirst(6)) : host
        return String(bare.split(separator: "@").last ?? Substring(bare))
    }
}
