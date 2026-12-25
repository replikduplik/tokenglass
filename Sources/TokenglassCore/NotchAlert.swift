import Foundation

/// An alert the notch strip shows by itself: something that needs an action right now.
/// The strip is visible while sharing the screen: no project or session names, only numbers.
public struct NotchAlert: Equatable, Sendable {
    /// The same situation is shown once; the key identifies it.
    public var key: String
    public var text: String

    public init(key: String, text: String) {
        self.key = key
        self.text = text
    }

    /// Warns this many minutes before a session goes cold.
    static let coolingMinutes = 3
    /// Said if seen within this time after the limit reset; after that it is stale.
    static let resetFresh: TimeInterval = 10 * 60

    /// In order of importance: the limit is about to fill, a session is going cold, the limit is back, the context grew.
    /// `live`: warm sessions. Without a `calibration` (or with limit warnings off) there is no warning about filling up.
    public static func current(live: [SessionHeat], forecast: LimitForecast?, calibration: LimitCalibration?,
                               lastLimit: LimitEvent?, now: Date) -> [NotchAlert] {
        var out: [NotchAlert] = []
        if let f = forecast, let c = calibration, let w = f.warning(c) {
            out.append(NotchAlert(key: "full:\(f.start.timeIntervalSince1970)", text: "Limit full at \(Format.clock(w.full))"))
        }
        let warm = live.filter { $0.isWarm(at: now) }
        for h in warm where h.context >= SessionHeat.coldFloor && h.minutesLeft(at: now) <= coolingMinutes {
            // Each new step extends the time: it is said again when the session is about to go cold again.
            out.append(NotchAlert(key: "cool:\(h.id):\(h.warmUntil.timeIntervalSince1970)",
                                  text: "\(Format.tokens(h.context)) cools in \(h.minutesLeft(at: now)) min"))
        }
        if let l = lastLimit, l.resetsAt <= now, now.timeIntervalSince(l.resetsAt) < resetFresh {
            out.append(NotchAlert(key: "reset:\(l.resetsAt.timeIntervalSince1970)", text: "Limit reset"))
        }
        for h in warm where h.isBig {
            out.append(NotchAlert(key: "big:\(h.id)", text: "Context \(Format.tokens(h.context)) · /compact"))
        }
        return out
    }
}
