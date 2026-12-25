import Observation
import SwiftUI

/// The data the panel or the window shows. It freezes while hidden: otherwise every refresh would redraw,
/// with animation, numbers nobody sees.
@MainActor @Observable
final class Surface {
    private(set) var visible = false
    @ObservationIgnored private var data: PanelData?
    @ObservationIgnored private var error: String?

    /// Moves to the latest data without animation on opening, so it doesn't slide in from an old number.
    func show() { set(true) }
    func hide() { set(false) }

    private func set(_ on: Bool) {
        guard on != visible else { return }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { visible = on }
    }

    /// While hidden the model isn't read, so it isn't tracked. The first data is taken even then: the panel opens at its real height the first time.
    func current(_ model: PanelModel) -> (data: PanelData?, error: String?) {
        if visible || data == nil { (data, error) = (model.data, model.error) }
        return (data, error)
    }
}
