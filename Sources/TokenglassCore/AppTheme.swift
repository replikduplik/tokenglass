import Foundation

/// Görünüm seçimi. Ham değer ayarlarda saklanır, değiştirilmez.
public enum AppTheme: String, CaseIterable, Sendable {
    case standard = "default", neonCoast

    public static let key = "theme"

    public var title: String {
        switch self {
        case .standard: "Default"
        case .neonCoast: "Neon Coast"
        }
    }

    /// Kayıt yoksa ya da tanınmıyorsa (ileri sürümden dönüş) varsayılan.
    public static func load(from defaults: UserDefaults) -> AppTheme {
        defaults.string(forKey: key).flatMap(AppTheme.init) ?? .standard
    }

    public func save(to defaults: UserDefaults) { defaults.set(rawValue, forKey: Self.key) }
}
