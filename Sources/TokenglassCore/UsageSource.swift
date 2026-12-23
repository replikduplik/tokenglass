import Foundation

/// Kullanımın geldiği araç. Depoda sohbet kimliğinin önekinden okunur: şema değişmediği için
/// önceki sürümlerin dışa aktardığı geçmişler açılmaya devam eder.
public enum UsageSource: String, CaseIterable, Sendable {
    case claude, codex

    static let codexPrefix = "codex:"
    static let key = "usageSources"

    public init(chat: String) { self = chat.hasPrefix(Self.codexPrefix) ? .codex : .claude }

    public var name: String { self == .claude ? "Claude Code" : "Codex" }

    /// Seçilenlerden kullanımı olanlar; hiçbiri yoksa kullanımı olanların hepsi.
    public static func shown(_ picked: Set<UsageSource>, of available: Set<UsageSource>) -> Set<UsageSource> {
        let s = picked.intersection(available)
        return s.isEmpty ? available : s
    }

    /// Düğmeye basınca; son basılı düğme kalkmaz.
    public static func toggle(_ s: UsageSource, in on: Set<UsageSource>) -> Set<UsageSource> {
        let next = on.symmetricDifference([s])
        return next.isEmpty ? on : next
    }

    /// Kayıt yoksa ya da tanınmıyorsa hepsi.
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
