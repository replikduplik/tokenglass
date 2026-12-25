import Foundation

/// The tool the usage comes from. In the store it is read from the prefix of the chat's id: the schema doesn't change,
/// so histories exported by earlier versions can still be opened.
public enum UsageSource: String, CaseIterable, Sendable {
    case claude, codex

    static let codexPrefix = "codex:"
    static let key = "usageSources"

    public init(chat: String) { self = chat.hasPrefix(Self.codexPrefix) ? .codex : .claude }

    public var name: String { self == .claude ? "Claude Code" : "Codex" }

    /// Those of the selected that have usage; if none do, all that have usage.
    public static func shown(_ picked: Set<UsageSource>, of available: Set<UsageSource>) -> Set<UsageSource> {
        let s = picked.intersection(available)
        return s.isEmpty ? available : s
    }

    /// On a button press; the last pressed button doesn't come up.
    public static func toggle(_ s: UsageSource, in on: Set<UsageSource>) -> Set<UsageSource> {
        let next = on.symmetricDifference([s])
        return next.isEmpty ? on : next
    }

    /// All of them if nothing is saved or the value is unknown.
    public static func load(from defaults: UserDefaults) -> Set<UsageSource> {
        let s = Set((defaults.stringArray(forKey: key) ?? []).compactMap(UsageSource.init))
        return s.isEmpty ? Set(allCases) : s
    }

    public static func save(_ s: Set<UsageSource>, to defaults: UserDefaults) {
        defaults.set(s.map(\.rawValue).sorted(), forKey: key)
    }
}

extension Message {
    public var source: UsageSource { UsageSource(chat: chatID) }
}
