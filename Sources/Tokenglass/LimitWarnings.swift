import Foundation
import Observation
import TokenglassCore
import UserNotifications

/// Panelde uyarının yerinde ne durur.
enum LimitCard: Equatable {
    case warning(LimitForecast.Warning)
    /// Oran yok: yüzdeyi sorar.
    case invite
    /// %10 altında girildi: uyarı açık, yeniden sorar.
    case low(Int)
}

/// Limit uyarısının ayarları ve bildirimi. Değerler ayarlarda; pencereler başlangıç anıyla tanınır.
@MainActor @Observable
final class LimitWarnings {
    private let defaults = UserDefaults.standard
    private static let onKey = "limitWarnings", dismissedKey = "limitDismissed", notifiedKey = "limitNotified"

    var on: Bool { didSet { defaults.set(on, forKey: Self.onKey) } }
    private(set) var calibration: LimitCalibration?
    /// × ile o pencere için gizlenen kart.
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

    /// Sıfırlanma önce kaydedilir: panel yeniden okununca pencere ona hizalanır, yüzde o pencerenin tutarıyla eşlenir.
    func setReset(_ e: LimitEvent) { e.save(to: defaults) }

    /// Yüzde, o anki pencerenin tutarıyla eşlenir; tutar yoksa (fiyatı bilinmeyen adımlar) kaydedilmez.
    func calibrate(_ percent: Int, with f: LimitForecast?) {
        guard let f, let c = LimitCalibration(percent: percent, windowCost: f.cost, at: f.now) else { return }
        c.save(to: defaults)
        calibration = c
        // Kullanıcı az önce istedi: izin sorusu tam yerinde.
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

    /// Pencere başına bir bildirim; dolunca yok (Claude Code söyler).
    func notify(_ f: LimitForecast?) {
        guard on, let f, let c = calibration, let w = f.warning(c), let center,
              defaults.double(forKey: Self.notifiedKey) != f.start.timeIntervalSince1970 else { return }
        defaults.set(f.start.timeIntervalSince1970, forKey: Self.notifiedKey)
        let content = UNMutableNotificationContent()
        content.title = LimitForecast.Warning.titles.randomElement()!
        content.body = w.note()
        center.add(UNNotificationRequest(identifier: "limit", content: content, trigger: nil))
    }

    /// Paketsiz çalışmada (swift run, görüntü) bildirim merkezi çöker.
    private var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }
}
