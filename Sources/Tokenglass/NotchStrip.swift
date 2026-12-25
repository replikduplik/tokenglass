import AppKit
import SwiftUI
import TokenglassCore

/// The strip under the notch: two chosen values on top, a third below when it opens.
/// It leaves the menu bar alone (wings on both sides covered the apps' menus).
/// At rest, clicks go to the app below and the strip fades as the mouse comes near;
/// pushing the mouse to the notch or the top edge opens it, and a click while it is open opens the panel.
@MainActor
final class NotchStrip {
    enum Mode { case rest, open }

    private let state = StripState()
    private let model: PanelModel
    private let panel: NSPanel
    private let click: () -> Void
    private var monitors: [Any] = []
    private var poll: Timer?
    private var hoverSince: Date?
    private var introduced = false
    /// Alerts already shown. shortcut: in memory only; something still going on after a relaunch is said once more, keep them in the settings if that becomes a problem.
    private var seen: Set<String> = []
    private var watching = false
    private static let introKey = "notchIntro", introTimes = 3
    private var top: CGFloat = 0, target = NSRect.zero, strip = NSRect.zero, whole = NSRect.zero

    static let row: CGFloat = 20
    /// How far the strip reaches behind the notch: it fills the notch's round lower corners, so the sides meet in a straight line (4 pt didn't cover the curve, as a photo showed).
    static let tuck: CGFloat = 10
    /// Width of the strip on a screen without a notch (about one notch).
    private static let plain: CGFloat = 160
    /// The target that opens it extends this far past both sides of the notch.
    private static let reach: CGFloat = 24

    init(model: PanelModel, click: @escaping () -> Void) {
        self.click = click
        self.model = model
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        // No fullScreenAuxiliary: the strip isn't shown in full screen.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: StripView(model: model, state: state))
    }

    var isVisible: Bool { panel.isVisible }

    func show(on screen: NSScreen?) {
        guard let screen = screen ?? NSScreen.screens.first else { return }
        let f = screen.frame
        let left = screen.auxiliaryTopLeftArea?.width, right = screen.auxiliaryTopRightArea?.width
        let width: CGFloat, x: CGFloat
        if screen.safeAreaInsets.top > 0, let left, let right {
            (width, x) = (f.width - left - right, f.minX + left)
        } else {
            (width, x) = (Self.plain, f.midX - Self.plain / 2)
        }
        // If the menu bar hides itself, go down by the height of the notch.
        let bar = max(f.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top)
        top = f.maxY
        target = NSRect(x: x - Self.reach, y: top - bar, width: width + 2 * Self.reach, height: bar)
        strip = NSRect(x: x, y: top - bar - Self.row, width: width, height: Self.row)
        whole = NSRect(x: x, y: strip.minY - Self.row, width: width, height: 2 * Self.row + Self.tuck)
        panel.setFrame(whole, display: true)
        panel.orderFrontRegardless()
        if monitors.isEmpty { watch() }
        if !watching { watchData() }
        introduce()
    }

    /// Alerts are checked at every refresh (30 s).
    private func watchData() {
        watching = true
        withObservationTracking { _ = model.data } onChange: { [weak self] in
            Task { @MainActor in
                self?.alert()
                self?.watchData()
            }
        }
    }

    /// A new alert opens the lower line without the mouse; one alert at a time, each of them once.
    private func alert() {
        guard isVisible, model.notchAlerts, !state.hint, state.alert == nil, let d = model.data else { return }
        let limits = model.limits
        var all = NotchAlert.current(live: d.live, forecast: d.limit,
                                     calibration: limits.on ? limits.calibration : nil, lastLimit: d.lastLimit, now: .now)
        // Development: `--try-alerts` shows four examples in turn (to judge the look without waiting for the real thing).
        if CommandLine.arguments.contains("--try-alerts") {
            all = ["Limit full at 00:58", "150k cools in 2 min", "Limit reset", "Context 320k · /compact"].enumerated()
                .map { NotchAlert(key: "try:\($0.offset)", text: $0.element) } + all
        }
        guard let next = all.first(where: { !seen.contains($0.key) }) else { return }
        seen.insert(next.key)
        withAnimation(.easeOut(duration: 0.18)) { state.alert = next.text }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(6))
            withAnimation(.easeOut(duration: 0.18)) { self?.state.alert = nil }
            self?.alert()
        }
    }

    private func introduce() {
        let seen = UserDefaults.standard.integer(forKey: Self.introKey)
        guard !introduced, seen < Self.introTimes else { return }
        introduced = true
        UserDefaults.standard.set(seen + 1, forKey: Self.introKey)
        // The lower line opens without the mouse; clicks still go to the app below, and it fades as the mouse comes near.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.8))
            guard let self, self.isVisible else { return }
            withAnimation(.easeOut(duration: 0.18)) { self.state.hint = true }
            try? await Task.sleep(for: .seconds(3.5))
            withAnimation(.easeOut(duration: 0.18)) { self.state.hint = false }
            self.alert()
        }
    }

    func hide() {
        panel.orderOut(nil)
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        poll?.invalidate()
        poll = nil
        hoverSince = nil
        set(.rest)
    }

    private func watch() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.track() }
        }) { monitors.append(m) }
        // The strip takes clicks only while it is open; a click that reaches us opens the panel.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            let number = event.windowNumber
            let used = MainActor.assumeIsolated {
                guard let self, number == self.panel.windowNumber, self.state.mode == .open else { return false }
                self.click()
                return true
            }
            return used ? nil : event
        }) { monitors.append(m) }
    }

    /// Includes the top edge (NSRect.contains leaves it out, and a mouse pushed to the top stops exactly there).
    private func inside(_ r: NSRect, _ p: NSPoint) -> Bool {
        p.x >= r.minX && p.x <= r.maxX && p.y >= r.minY && p.y <= r.maxY + 1
    }

    private func track() {
        let p = NSEvent.mouseLocation
        let next: Mode
        if state.mode == .open {
            next = inside(target, p) || inside(whole.insetBy(dx: -4, dy: -4), p) ? .open : .rest
        } else if inside(target, p) {
            // Pushing to the top edge is deliberate: open at once. Resting on the notch: a short wait, so passing by doesn't open it.
            let since = hoverSince ?? .now
            hoverSince = since
            next = p.y >= top - 2 || Date.now.timeIntervalSince(since) > 0.12 ? .open : .rest
        } else {
            hoverSince = nil
            next = .rest
        }
        set(next)
        // Below the menu bar the strip fades as the mouse comes near: what is behind it can be seen and clicked.
        // It doesn't fade in the menu bar (on the way to the notch). Fully visible from 40 pt away.
        var fade = 1.0
        if next == .rest, p.y < strip.maxY {
            let dx = max(strip.minX - p.x, 0, p.x - strip.maxX), dy = max(strip.minY - p.y, 0)
            fade = 0.12 + 0.88 * min((dx * dx + dy * dy).squareRoot() / 40, 1)
        }
        if abs(fade - state.fade) > 0.02 || (fade == 1 && state.fade != 1) { state.fade = fade }
        // A resting mouse sends no events, and while the strip is open they come to us. Poll only near the strip.
        let near = next != .rest || hoverSince != nil
        if near, poll == nil {
            poll = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.track() }
            }
        } else if !near {
            poll?.invalidate()
            poll = nil
        }
    }

    private func set(_ mode: Mode) {
        panel.ignoresMouseEvents = mode != .open
        guard mode != state.mode else { return }
        withAnimation(.easeOut(duration: 0.18)) { state.mode = mode }
    }
}

@MainActor @Observable
private final class StripState {
    var mode = NotchStrip.Mode.rest
    var fade = 1.0
    var hint = false
    var alert: String?
}

private struct StripView: View {
    let model: PanelModel
    let state: StripState

    var body: some View {
        let texts = model.notchItems.map { item in model.data.flatMap { item.text($0, limits: model.limits) } }
        let top = texts.prefix(2).compactMap(\.self)
        let below = texts.count > 2 ? texts[2] : nil
        let open = state.mode == .open
        let shown = open || state.hint || state.alert != nil
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10)
        // The body is black in both themes: the notch is hardware, pure black. The theme shows in the text and the edge.
        VStack(spacing: 0) {
            HStack(spacing: 10) { ForEach(top.indices, id: \.self) { Text(top[$0]) } }
                .frame(height: NotchStrip.row)
            if shown {
                // Cursor icon: the strip can be clicked while it is open (it opens the panel).
                HStack(spacing: 5) {
                    if state.hint {
                        Text("Push up to open")
                    } else if let alert = state.alert {
                        Text(alert).foregroundStyle(Style.warning)
                    } else if let below {
                        Text(below)
                    }
                    Image(systemName: "cursorarrow.click").foregroundStyle(Style.accent)
                }
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(Style.soft)
                .frame(height: NotchStrip.row)
                .transition(.opacity)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
        .foregroundStyle(Style.hero)
        .glow(Style.neon)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .padding(.top, NotchStrip.tuck)
        // The top line of the edge is pushed out of the frame and cut off: the strip looks like one piece with the notch.
        .background(shape.fill(.black).overlay(shape.strokeBorder(Style.neon ?? .clear, lineWidth: 1).padding(.top, -2)).clipped())
        .opacity(open ? 1 : state.fade)
        .animation(.linear(duration: 0.08), value: state.fade)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([state.alert] + texts).compactMap(\.self).joined(separator: ", "))
    }
}

/// What the strip can show. The raw value is kept in the settings; don't change it.
enum NotchItem: String, CaseIterable {
    case none, todayCost, todayTokens, weekCost, monthCost, pace, live, liveCold, reset, limit

    /// Two on top, one below when the mouse comes.
    static let slots = [("Left", "notchLeft", todayCost), ("Right", "notchRight", todayTokens), ("On Hover", "notchHover", liveCold)]

    static func load() -> [NotchItem] {
        slots.map { UserDefaults.standard.string(forKey: $0.1).flatMap(NotchItem.init) ?? $0.2 }
    }

    static func save(_ items: [NotchItem]) {
        for (slot, item) in zip(slots, items) { UserDefaults.standard.set(item.rawValue, forKey: slot.1) }
    }

    var title: String {
        switch self {
        case .none: "Nothing"
        case .todayCost: "Today's Cost"
        case .todayTokens: "Today's Tokens"
        case .weekCost: "This Week's Cost"
        case .monthCost: "This Month's Cost"
        case .pace: "Today's Pace"
        case .live: "Live Sessions"
        case .liveCold: "Live and Cold Sessions"
        case .reset: "5-Hour Window Reset"
        case .limit: "5-Hour Limit %"
        }
    }

    /// Kept short: two have to fit in the top row. nil when there is nothing to say (before the verdict hour, no open window).
    @MainActor func text(_ d: PanelData, limits: LimitWarnings) -> String? {
        let today = d.today.today
        return switch self {
        case .none: nil
        case .todayCost: MenuDisplay.cost.text(tokens: 0, cost: today.cost, partial: today.unpricedMessages > 0)
        case .todayTokens: Format.tokens(today.tokens.total)
        case .weekCost: "wk " + Format.dollars(d.week.this.cost)
        case .monthCost: d.month.months.last(where: \.isCurrent).map { "mo " + Format.dollars($0.total.cost) }
        case .pace: d.today.pace.map { switch $0 { case .calm: "Quiet ↓"; case .usual: "On pace"; case .busy: "Busy ↑" } }
        case .live: d.today.resume.map { "\($0.live.count) live" }
        // Long: it doesn't fit beside another one in the top row, so it is meant for the lower slot.
        case .liveCold: d.today.resume.map { "\($0.live.count) live · \($0.cold.count) cold" }
        case .reset where !d.hasClaude: d.codexLimit?.short.map { "↻ " + Format.clock($0.reset) }
        case .reset: d.limit.map { "↻ " + Format.clock($0.reset) }
        case .limit where !d.hasClaude: d.codexLimit?.short.map { "\($0.used)%" }
        case .limit: d.limit.flatMap { f in limits.calibration.map { "\(Int(f.used($0).rounded()))%" } }
        }
    }
}
