import Foundation

/// Güncellemeden sonra panelde kapatılana kadar duran satır: sürüm ve sürüm notlarının bağlantısı.
public struct WhatsNew: Equatable, Sendable {
    public var version: String

    /// Kapatılan ya da ilk kurulan sürümün kaydı.
    public static let key = "seenVersion"

    /// `hadStore`: açılışta depo zaten vardı mı. 0.4 ve öncesi sürüm kaydetmiyordu;
    /// kayıt yoksa eski kullanıcıyı yeni kurandan depo ayırır.
    public init?(version: String, seen: String?, hadStore: Bool) {
        if let seen {
            guard seen.compare(version, options: .numeric) == .orderedAscending else { return nil }
        } else if !hadStore { return nil }
        self.version = version
    }

    /// Yeni kuran kişi satırı görmez: gördüğü sürüm baştan yazılır.
    public static func seenAtLaunch(_ seen: String?, version: String, hadStore: Bool) -> String? {
        seen ?? (hadStore ? nil : version)
    }

    public var url: URL { URL(string: "https://github.com/replikduplik/tokenglass/releases/tag/v\(version)")! }
}
