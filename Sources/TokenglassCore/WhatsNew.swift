import Foundation

/// The line that stays in the panel after an update until it is closed: the version and a link to its notes.
public struct WhatsNew: Equatable, Sendable {
    public var version: String

    /// The version that was closed or first installed.
    public static let key = "seenVersion"

    /// `hadStore`: whether the store already existed at launch. Versions up to 0.4 didn't save theirs;
    /// without that record, the store tells an existing user from a new one.
    public init?(version: String, seen: String?, hadStore: Bool) {
        if let seen {
            guard seen.compare(version, options: .numeric) == .orderedAscending else { return nil }
        } else if !hadStore { return nil }
        self.version = version
    }

    /// A new user doesn't see the line: the version is written as seen from the start.
    public static func seenAtLaunch(_ seen: String?, version: String, hadStore: Bool) -> String? {
        seen ?? (hadStore ? nil : version)
    }

    public var url: URL { URL(string: "https://github.com/replikduplik/tokenglass/releases/tag/v\(version)")! }
}
