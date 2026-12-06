import Foundation

/// Claude aboneliği, Claude Code'un `~/.claude.json`'a yazdığı hesap kaydından. Aylık liste fiyatı, ABD doları.
public struct Plan: Equatable, Sendable {
    public var name: String
    public var price: Int

    /// Team, Enterprise ve API anahtarı nil: fiyat kişiye göre değişir ya da abonelik yok.
    // shortcut: Max'in kayıttaki adları tahmin (yalnız Pro kaydı görüldü); Max kullanan birinin dosyasıyla doğrulanmalı.
    public init?(account a: [String: Any]?) {
        switch a?["organizationType"] as? String {
        case "claude_pro": (name, price) = ("Pro", 20)
        case "claude_max":
            let tier = [a?["organizationRateLimitTier"], a?["userRateLimitTier"]].compactMap { $0 as? String }.joined()
            (name, price) = tier.contains("20x") ? ("Max 20x", 200) : ("Max 5x", 100)
        default: return nil
        }
    }

    /// Yalnız okur; dosya yoksa ya da biçim değiştiyse nil.
    public static func read(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Plan? {
        let o = (try? Data(contentsOf: home.appending(path: ".claude.json")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return Plan(account: o?["oauthAccount"] as? [String: Any])
    }

    /// "about 32× your $20 Pro plan"; tutar planın binde beşinden azsa nil.
    public func share(of cost: Double) -> String? {
        let x = cost / Double(price)
        guard x >= 0.005 else { return nil }
        let amount = x >= 2 ? "\(Int(x.rounded()))×" : x >= 1 ? String(format: "%.1f×", x) : "\(Int((x * 100).rounded()))% of"
        return "about \(amount) your $\(price) \(name) plan"
    }
}
