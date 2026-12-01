import AppKit
import os
import Sparkle

/// Güncelleme denetimi. Yalnız dağıtılan sürümde: `app.sh` yerel sürümden `SUFeedURL`'yi çıkarır,
/// yoksa yerel derleme yayınlanan sürümle değiştirilirdi.
@MainActor
final class Updater {
    private let controller: SPUStandardUpdaterController
    private let delegate: UpdateDelegate // Sparkle zayıf tutar

    /// `onChange`: bulunan sürüm; güncelse ya da sürüm atlandıysa nil.
    init?(onChange: @escaping @MainActor (String?) -> Void) {
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return nil }
        delegate = UpdateDelegate(onChange: onChange)
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: delegate, userDriverDelegate: delegate)
    }

    var canCheck: Bool { controller.updater.canCheckForUpdates }

    /// Arka planda bulunmuş güncelleme varsa onun penceresini öne getirir.
    func check() {
        NSApp.activate()
        controller.checkForUpdates(nil)
    }
}

@MainActor
private final class UpdateDelegate: NSObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    private let onChange: @MainActor (String?) -> Void

    init(onChange: @escaping @MainActor (String?) -> Void) { self.onChange = onChange }

    private func publish(_ version: String?) {
        Logger(subsystem: "Tokenglass", category: "update").notice("available: \(version ?? "none", privacy: .public)")
        onChange(version)
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { publish(item.displayVersionString) }
    func updaterDidNotFindUpdate(_ updater: SPUUpdater) { publish(nil) }
    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice,
                 forUpdate item: SUAppcastItem, state: SPUUserUpdateState) {
        if choice == .skip { publish(nil) }
    }

    // Arka planda bulunan güncelleme pencere açmaz; menü çubuğundaki nokta ve paneldeki yazı haber verir.
    var supportsGentleScheduledUpdateReminders: Bool { true }
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus focus: Bool) -> Bool { false }
    func standardUserDriverWillHandleShowingUpdate(_ handled: Bool, forUpdate item: SUAppcastItem, state: SPUUserUpdateState) {
        // false: Sparkle pencere göstermiyor, haber vermek bize ait.
        if !handled { publish(item.displayVersionString) }
    }
}
