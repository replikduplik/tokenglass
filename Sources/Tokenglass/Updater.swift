import AppKit
import os
import Sparkle

/// Checks for updates. Only in the released version: `app.sh` removes `SUFeedURL` from local builds,
/// otherwise a local build would be replaced by the released version.
@MainActor
final class Updater {
    private let controller: SPUStandardUpdaterController
    private let delegate: UpdateDelegate // Sparkle holds it weakly

    /// `onChange`: the version found; nil if up to date or if that version was skipped.
    init?(onChange: @escaping @MainActor (String?) -> Void) {
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return nil }
        delegate = UpdateDelegate(onChange: onChange)
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: delegate, userDriverDelegate: delegate)
    }

    var canCheck: Bool { controller.updater.canCheckForUpdates }

    /// If an update was found in the background, brings its window to the front.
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

    // An update found in the background opens no window; the dot in the menu bar and the line in the panel announce it.
    var supportsGentleScheduledUpdateReminders: Bool { true }
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus focus: Bool) -> Bool { false }
    func standardUserDriverWillHandleShowingUpdate(_ handled: Bool, forUpdate item: SUAppcastItem, state: SPUUserUpdateState) {
        // false: Sparkle shows no window, so announcing it is up to us.
        if !handled { publish(item.displayVersionString) }
    }
}
