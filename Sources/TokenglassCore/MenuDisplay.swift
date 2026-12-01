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
    /// `partial`: fiyatı bilinmeyen adım var, tutar en az bu kadar: $8.30+
    public func text(tokens: Int, cost: Double, partial: Bool = false) -> String {
        let dollars = Format.dollars(cost) + (partial ? "+" : "")
        return switch self {
        case .both: "\(Format.tokens(tokens)) · \(dollars)"
        case .tokens: Format.tokens(tokens)
        case .cost: dollars
        }
    }

    /// Kayıt yoksa ya da tanınmıyorsa (ileri sürümden dönüş) ikisi birden.
    public static func load(from defaults: UserDefaults) -> MenuDisplay {
        defaults.string(forKey: key).flatMap(MenuDisplay.init) ?? .both
    }

    public func save(to defaults: UserDefaults) { defaults.set(rawValue, forKey: Self.key) }
}
