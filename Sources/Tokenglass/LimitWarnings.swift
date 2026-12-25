import Foundation
import Observation
import TokenglassCore
import UserNotifications

/// What stands in the warning's place in the panel.
enum LimitCard: Equatable {
    case warning(LimitForecast.Warning)
    /// No ratio: asks for the percentage.
    case invite
    /// Entered below 10%: the warning is on, and the card asks again.
    case low(Int)
}

/// Settings and notification of the limit warning. Values are kept in the settings; windows are recognized by their start.
@MainActor @Observable
final class LimitWarnings {
    private let defaults = UserDefaults.standard
    private static let onKey = "limitWarnings", dismissedKey = "limitDismissed", notifiedKey = "limitNotified"

    var on: Bool { didSet { defaults.set(on, forKey: Self.onKey) } }
    private(set) var calibration: LimitCalibration?
    /// The card hidden with × for that window.
    private var dismissed: Double { didSet { defaults.set(dismissed, forKey: Self.dismissedKey) } }

    init() {
        on = defaults.object(forKey: Self.onKey) as? Bool ?? true
        calibration = LimitCalibration.load(from: defaults)
        dismissed = defaults.double(forKey: Self.dismissedKey)
    }

    func card(for data: PanelData?) -> LimitCard? {
        guard on, let data, data.firstRun == nil, data.hasClaude, let f = data.limit else { return nil }
        let hidden = dismissed == f.start.timeIntervalSince1970
        guard let c = calibration else { return hidden ? nil : .invite }
        if let w = f.warning(c) { return .warning(w) }
        return c.provisional && !hidden ? .low(c.percent) : nil
    }

    /// The reset is saved first: when the panel is read again the window lines up with it, and the percentage is matched to that window's cost.
    func setReset(_ e: LimitEvent) { e.save(to: defaults) }

    /// The percentage is matched to the cost of the current window; without a cost (steps with an unknown price) it isn't saved.
    func calibrate(_ percent: Int, with f: LimitForecast?) {
        guard let f, let c = LimitCalibration(percent: percent, windowCost: f.cost, at: f.now) else { return }
        c.save(to: defaults)
        calibration = c
        // The user just asked for it: the right moment for the permission question.
        center?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func dismiss(_ f: LimitForecast?) {
        if let f { dismissed = f.start.timeIntervalSince1970 }
    }

    /// "Plan changed, or the reset time differs? Enter both again."
    func forget() {
        defaults.removeObject(forKey: LimitCalibration.key)
        defaults.removeObject(forKey: LimitEvent.userKey)
        calibration = nil
        dismissed = 0
    }

    /// One notification per window; none once it is full (Claude Code says so).
    func notify(_ f: LimitForecast?) {
        guard on, let f, let c = calibration, let w = f.warning(c), let center,
              defaults.double(forKey: Self.notifiedKey) != f.start.timeIntervalSince1970 else { return }
        defaults.set(f.start.timeIntervalSince1970, forKey: Self.notifiedKey)
        let content = UNMutableNotificationContent()
        content.title = LimitForecast.Warning.titles.randomElement()!
        content.body = w.note()
        center.add(UNNotificationRequest(identifier: "limit", content: content, trigger: nil))
    }

    /// Without a bundle (swift run, images) the notification center crashes.
    private var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }
}
