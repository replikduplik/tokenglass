import Foundation

/// What the menu bar shows. The raw value is kept in the settings; don't change it.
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
    /// `partial`: some steps have an unknown price, so the cost is at least this much: $8.30+
    public func text(tokens: Int, cost: Double, partial: Bool = false) -> String {
        let dollars = Format.dollars(cost) + (partial ? "+" : "")
        return switch self {
        case .both: "\(Format.tokens(tokens)) · \(dollars)"
        case .tokens: Format.tokens(tokens)
        case .cost: dollars
        }
    }

    /// Both if nothing is saved or the value is unknown (back from a later version).
    public static func load(from defaults: UserDefaults) -> MenuDisplay {
        defaults.string(forKey: key).flatMap(MenuDisplay.init) ?? .both
    }

    public func save(to defaults: UserDefaults) { defaults.set(rawValue, forKey: Self.key) }
}
