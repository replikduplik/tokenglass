import Foundation

/// Menü çubuğunda ne gösterileceği. Ham değer ayarlarda saklanır, değiştirilmez.
public enum MenuDisplay: String, CaseIterable, Sendable {
    case both, tokens, cost

    public static let key = "menuDisplay"

    public var title: String {
        switch self {
        case .both: "Tokens and Cost"
        case .tokens: "Tokens Only"
        case .cost: "Cost Only"
        }
    }

    /// 16.4M · $8.30 · 16.4M · $8.30
    public func text(tokens: Int, cost: Double) -> String {
        switch self {
        case .both: "\(Format.tokens(tokens)) · \(Format.dollars(cost))"
        case .tokens: Format.tokens(tokens)
        case .cost: Format.dollars(cost)
        }
    }

    /// Kayıt yoksa ya da tanınmıyorsa (ileri sürümden dönüş) ikisi birden.
    public static func load(from defaults: UserDefaults) -> MenuDisplay {
        defaults.string(forKey: key).flatMap(MenuDisplay.init) ?? .both
    }

    public func save(to defaults: UserDefaults) { defaults.set(rawValue, forKey: Self.key) }
}
