import AppKit
import QuartzCore
import SwiftUI

/// Tekerleğin konumu (Week'te haftalar, Month'ta aylar): tam sayı = dönem, kesir = iki dönemin arası. Yaylanma kendi adımıyla
/// yürür; çizim de aynı sayıdan beslendiği için grafik parmakla birlikte akar.
@MainActor @Observable
final class WheelState: NSObject {
    private(set) var pos = 0.0
    /// En yakın hafta; yalnızca değişince yazılır ki sayfanın kalanı her karede çizilmesin.
    private(set) var nearest = 0
    @ObservationIgnored private var goal = 0
    @ObservationIgnored private var velocity = 0.0
    @ObservationIgnored private var starts: [Date] = []
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var stamp = 0.0
    @ObservationIgnored weak var view: NSView?

    static let spacing = 180.0
    private var last: Int { max(starts.count - 1, 0) }
    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Yeni hafta başlayınca: bu haftadaysa yenisine geçer, eski haftadaysa orada kalır.
    func sync(_ new: [Date]) {
        guard new != starts else { return }
        let old = starts.indices.contains(goal) ? starts[goal] : nil
        let wasLast = goal >= last
        starts = new
        stop()
        goal = wasLast ? last : old.flatMap { new.firstIndex(of: $0) } ?? last
        set(Double(goal))
    }

    func reset() { jump(to: Double(last)) }

    func jump(to p: Double) {
        stop()
        let p = min(max(p, 0), Double(last))
        goal = Int(p.rounded())
        set(p)
    }

    func step(_ n: Int) { go(goal + n) }

    func go(_ i: Int, velocity v: Double? = nil) {
        goal = min(max(i, 0), last)
        if let v { velocity = v }
        guard !calm, let view else { stop(); set(Double(goal)); return }
        guard link == nil else { return }
        stamp = CACurrentMediaTime()
        link = view.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    /// Elle tutulunca yay durur, konum parmağa geçer.
    func grab() { stop() }

    func drag(to p: Double) {
        let end = Double(last)
        let eased = p < 0 ? p * 0.3 : p > end ? end + (p - end) * 0.3 : p
        set(calm ? min(max(eased.rounded(), 0), end) : eased)
    }

    /// Hızlı bırakış en çok bir hafta daha götürür.
    func release(velocity v: Double) {
        let v = min(max(v, -12), 12)
        go(Int((pos + min(max(v * 0.12, -1), 1)).rounded()), velocity: v)
    }

    @objc private func tick() {
        let t = CACurrentMediaTime()
        var left = min(t - stamp, 0.1)
        stamp = t
        var p = pos
        while left > 0 {
            let dt = min(left, 1.0 / 240)
            velocity += ((Double(goal) - p) * 170 - velocity * 24) * dt
            p += velocity * dt
            left -= dt
        }
        if abs(Double(goal) - p) < 0.0008, abs(velocity) < 0.01 { p = Double(goal); stop() }
        set(p)
    }

    private func stop() {
        link?.invalidate()
        link = nil
        velocity = 0
    }

    private func set(_ p: Double) {
        pos = p
        let n = min(max(Int(p.rounded()), 0), last)
        if n != nearest { nearest = n }
    }
}

/// Seçili dönem ortada; komşular silindirin arkasına doğru küçülüp solar.
struct WeekWheel: View {
    let names: [String]
    let wheel: WheelState
    var label = "Week"
    var interactive = true

    static let angle = 0.62, radius = 300.0

    var body: some View {
        let pos = wheel.pos
        ZStack {
            ForEach(names.indices.filter { abs((Double($0) - pos) * Self.angle) < 1.5 }, id: \.self) { i in
                let a = (Double(i) - pos) * Self.angle, c = cos(a), k = 0.46 + 0.54 * c * c * c
                Text(names[i]).font(.system(size: 24, weight: .semibold)).fixedSize()
                    .foregroundStyle(abs(Double(i) - pos) < 0.5 ? Style.text : Style.soft)
                    .scaleEffect(x: k * (0.7 + 0.3 * c), y: k)
                    .opacity(pow(c, 1.6))
                    .offset(x: sin(a) * Self.radius)
            }
            if interactive { WheelInput(wheel: wheel, count: names.count) }
        }
        .frame(width: 880, height: 42)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(names.indices.contains(wheel.nearest) ? names[wheel.nearest] : "")
        .accessibilityAdjustableAction { wheel.step($0 == .increment ? 1 : -1) }
    }
}

private struct WheelInput: NSViewRepresentable {
    let wheel: WheelState
    let count: Int
    func makeNSView(context: Context) -> WheelInputView { WheelInputView(wheel) }
    func updateNSView(_ v: WheelInputView, context: Context) { v.count = count }
}

final class WheelInputView: NSView {
    let wheel: WheelState
    var count = 0
    private var from: (x: Double, pos: Double)?
    private var moved = 0.0
    private var trail: (x: Double, t: Double, v: Double) = (0, 0, 0)
    private var scrolling: Double?

    init(_ wheel: WheelState) {
        self.wheel = wheel
        super.init(frame: .zero)
        wheel.view = self
    }
    required init?(coder: NSCoder) { fatalError() }

    // Pencere arka planından taşınabiliyor; burada sürüklemek tekerleği çevirir.
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func viewDidMoveToWindow() { if window != nil { wheel.view = self } }

    private func x(_ e: NSEvent) -> Double { convert(e.locationInWindow, from: nil).x - bounds.midX }

    override func mouseDown(with e: NSEvent) {
        wheel.grab()
        from = (x(e), wheel.pos)
        moved = 0
        trail = (x(e), e.timestamp, 0)
    }

    override func mouseDragged(with e: NSEvent) {
        guard let from else { return }
        let x = x(e)
        moved = max(moved, abs(x - from.x))
        wheel.drag(to: from.pos - (x - from.x) / WheelState.spacing)
        track(x, e.timestamp)
    }

    override func mouseUp(with e: NSEvent) {
        guard from != nil else { return }
        from = nil
        if moved < 4 { wheel.go(hit(x(e))) } else { wheel.release(velocity: speed(e.timestamp)) }
    }

    override func scrollWheel(with e: NSEvent) {
        let d = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY
        // Çentikli fare: her çentik bir hafta.
        if e.phase.isEmpty, e.momentumPhase.isEmpty {
            if !e.hasPreciseScrollingDeltas, d != 0 { wheel.step(d > 0 ? -1 : 1) }
            return
        }
        // Sistemin savurması yerine kendi yayımız.
        guard e.momentumPhase.isEmpty else { return }
        if e.phase.contains(.began) { wheel.grab(); scrolling = wheel.pos; trail = (0, e.timestamp, 0) }
        guard let p = scrolling else { return }
        if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
            scrolling = nil
            wheel.release(velocity: speed(e.timestamp))
        } else if d != 0 {
            scrolling = p - d / WheelState.spacing
            wheel.drag(to: scrolling!)
            track(trail.x + d, e.timestamp)
        }
    }

    private func track(_ x: Double, _ t: Double) {
        guard t > trail.t else { return }
        trail = (x, t, -(x - trail.x) / WheelState.spacing / (t - trail.t))
    }

    /// Durup bırakınca savurma yok.
    private func speed(_ t: Double) -> Double { t - trail.t > 0.08 ? 0 : trail.v }

    private func hit(_ x: Double) -> Int {
        (0..<max(count, 1)).filter { abs((Double($0) - wheel.pos) * WeekWheel.angle) < 1.5 }
            .min { abs(place($0) - x) < abs(place($1) - x) } ?? wheel.nearest
    }
    private func place(_ i: Int) -> Double { sin((Double(i) - wheel.pos) * WeekWheel.angle) * WeekWheel.radius }
}
