import Observation
import SwiftUI

/// Panelin ya da pencerenin gösterdiği veri. Gizliyken donar: yoksa her yenilemede kimsenin görmediği sayılar
/// animasyonla yeniden çizilir.
@MainActor @Observable
final class Surface {
    private(set) var visible = false
    @ObservationIgnored private var data: PanelData?
    @ObservationIgnored private var error: String?

    /// Açılırken son veriye animasyonsuz geçer; eski sayıdan kayarak gelmesin.
    func show() { set(true) }
    func hide() { set(false) }

    private func set(_ on: Bool) {
        guard on != visible else { return }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { visible = on }
    }

    /// Gizliyken model okunmaz, böylece izlenmez. İlk veri gizliyken de alınır: panel ilk açılışta gerçek boyunda gelir.
    func current(_ model: PanelModel) -> (data: PanelData?, error: String?) {
        if visible || data == nil { (data, error) = (model.data, model.error) }
        return (data, error)
    }
}
