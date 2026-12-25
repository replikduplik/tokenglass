import Foundation

/// The look the user picked. The raw value is kept in the settings; don't change it.
public enum AppTheme: String, CaseIterable, Sendable {
    case standard = "default", neonCoast

    public static let key = "theme"

    public var title: String {
        switch self {
        case .standard: "Default"
        case .neonCoast: "Neon Coast"
        }
    }

    /// The default if nothing is saved or the value is unknown (back from a later version).
    public static func load(from defaults: UserDefaults) -> AppTheme {
        defaults.string(forKey: key).flatMap(AppTheme.init) ?? .standard
    }

    public func save(to defaults: UserDefaults) { defaults.set(rawValue, forKey: Self.key) }
}
