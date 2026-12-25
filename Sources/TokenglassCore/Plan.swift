import Foundation

/// The Claude subscription, from the account record Claude Code writes to `~/.claude.json`. Monthly list price in US dollars.
public struct Plan: Equatable, Sendable {
    public var name: String
    public var price: Int

    /// Team, Enterprise and API keys are nil: the price depends on the customer, or there is no subscription.
    // shortcut: Max's names in the record are a guess (only a Pro record was seen); verify with the file of someone on Max.
    public init?(account a: [String: Any]?) {
        switch a?["organizationType"] as? String {
        case "claude_pro": (name, price) = ("Pro", 20)
        case "claude_max":
            let tier = [a?["organizationRateLimitTier"], a?["userRateLimitTier"]].compactMap { $0 as? String }.joined()
            (name, price) = tier.contains("20x") ? ("Max 20x", 200) : ("Max 5x", 100)
        default: return nil
        }
    }

    /// Only reads; nil if the file is missing or its format changed.
    public static func read(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Plan? {
        let o = (try? Data(contentsOf: home.appending(path: ".claude.json")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return Plan(account: o?["oauthAccount"] as? [String: Any])
    }

    /// "about 32× your $20 Pro plan"; nil if the cost is under five thousandths of the plan.
    public func share(of cost: Double) -> String? {
        let x = cost / Double(price)
        guard x >= 0.005 else { return nil }
        let amount = x >= 2 ? "\(Int(x.rounded()))×" : x >= 1 ? String(format: "%.1f×", x) : "\(Int((x * 100).rounded()))% of"
        return "about \(amount) your $\(price) \(name) plan"
    }
}
