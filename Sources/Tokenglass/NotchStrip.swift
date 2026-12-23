import AppKit
import SwiftUI
import TokenglassCore

/// Çentiğin altındaki şerit: üstte seçilen iki bilgi, açılınca altında üçüncüsü.
/// Menü çubuğuna dokunmaz (iki yana taşan kanatlar uygulama menülerini örtüyordu).
/// Dinlenirken tıklama alttaki uygulamaya geçer, fare yaklaştıkça solar;
/// çentiğe ya da ekranın üst kenarına itince açılır, açıkken tıklanınca paneli açar.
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
    /// Gösterilen uyarılar. shortcut: yalnız bellekte; yeniden açılışta süren bir durum bir kez daha söylenir, sorun olursa ayarlara yaz.
    private var seen: Set<String> = []
    private var watching = false
    private static let introKey = "notchIntro", introTimes = 3
    private var top: CGFloat = 0, target = NSRect.zero, strip = NSRect.zero, whole = NSRect.zero

    static let row: CGFloat = 20
    /// Şerit çentiğin arkasına bu kadar uzanır: çentiğin yuvarlak alt köşelerini doldurur, yanlar düz bağlanır (4 pt kavsi kapatmadı, fotoğrafla görüldü).
    static let tuck: CGFloat = 10
    /// Çentiksiz ekranda şeridin genişliği (bir çentik kadar).
    private static let plain: CGFloat = 160
    /// Açma hedefi çentiğin iki yanına bu kadar taşar.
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
        // fullScreenAuxiliary yok: tam ekranda şerit görünmez.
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
        // Menü çubuğu kendini gizliyorsa çentik yüksekliği kadar in.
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

    /// Her yenilemede (30 sn) uyarılara bakılır.
    private func watchData() {
        watching = true
        withObservationTracking { _ = model.data } onChange: { [weak self] in
            Task { @MainActor in
                self?.alert()
                self?.watchData()
            }
        }
    }

    /// Yeni bir uyarı varsa alt satır fare gelmeden açılır; aynı anda tek uyarı, her biri bir kez.
    private func alert() {
        guard isVisible, model.notchAlerts, !state.hint, state.alert == nil, let d = model.data else { return }
        let limits = model.limits
        var all = NotchAlert.current(live: d.live, forecast: d.limit,
                                     calibration: limits.on ? limits.calibration : nil, lastLimit: d.lastLimit, now: .now)
        // Geliştirme: `--uyari-dene` dört örneği sırayla gösterir (gerçek durum beklemeden görünüşe bakmak için).
        if CommandLine.arguments.contains("--uyari-dene") {
            all = ["Limit full at 00:58", "150k cools in 2 min", "Limit reset", "Context 320k · /compact"].enumerated()
                .map { NotchAlert(key: "dene:\($0.offset)", text: $0.element) } + all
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
        // Alt satır fare gelmeden açılır; tıklama yine alttaki uygulamaya geçer, fare yaklaşınca solar.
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
        // Şerit yalnız açıkken tıklama alır; tıklama bize gelirse paneli aç.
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

    /// Üst kenar dahil (NSRect.contains onu dışlar; üste itilen fare tam orada durur).
    private func inside(_ r: NSRect, _ p: NSPoint) -> Bool {
        p.x >= r.minX && p.x <= r.maxX && p.y >= r.minY && p.y <= r.maxY + 1
    }

    private func track() {
        let p = NSEvent.mouseLocation
        let next: Mode
        if state.mode == .open {
            next = inside(target, p) || inside(whole.insetBy(dx: -4, dy: -4), p) ? .open : .rest
        } else if inside(target, p) {
            // Üst kenara itmek bilinçli: hemen aç. Çentikte durmak: kısa bekleme, geçerken açılmasın.
            let since = hoverSince ?? .now
            hoverSince = since
            next = p.y >= top - 2 || Date.now.timeIntervalSince(since) > 0.12 ? .open : .rest
        } else {
            hoverSince = nil
            next = .rest
        }
        set(next)
        // Menü çubuğunun altında fare şeride yaklaştıkça şerit solar: arkası görünür, tıklanır.
        // Menü çubuğunda solmaz (çentiğe giderken). 40 pt'den uzakta tam görünür.
        var fade = 1.0
        if next == .rest, p.y < strip.maxY {
            let dx = max(strip.minX - p.x, 0, p.x - strip.maxX), dy = max(strip.minY - p.y, 0)
            fade = 0.12 + 0.88 * min((dx * dx + dy * dy).squareRoot() / 40, 1)
        }
        if abs(fade - state.fade) > 0.02 || (fade == 1 && state.fade != 1) { state.fade = fade }
        // Fare dururken olay gelmez; açıkken de olaylar bize gelir. Yalnız şeridin yakınında yokla.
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
        // Gövde iki temada da siyah: çentik donanım, simsiyah. Tema yazıda ve kenarda.
        VStack(spacing: 0) {
            HStack(spacing: 10) { ForEach(top.indices, id: \.self) { Text(top[$0]) } }
                .frame(height: NotchStrip.row)
            if shown {
                // İmleç simgesi: açıkken şeride tıklanabilir (paneli açar).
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
        // Kenarın üst çizgisi çerçevenin dışına itilip kesilir: şerit çentikle tek parça görünür.
        .background(shape.fill(.black).overlay(shape.strokeBorder(Style.neon ?? .clear, lineWidth: 1).padding(.top, -2)).clipped())
        .opacity(open ? 1 : state.fade)
        .animation(.linear(duration: 0.08), value: state.fade)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([state.alert] + texts).compactMap(\.self).joined(separator: ", "))
    }
}

/// Şeritte gösterilebilecek bilgiler. Ham değer ayarlarda saklanır, değiştirilmez.
enum NotchItem: String, CaseIterable {
    case none, todayCost, todayTokens, weekCost, monthCost, pace, live, liveCold, reset, limit

    /// Üstte iki, fare gelince altta bir.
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

    /// Kısa tutulur: üst satıra iki tane sığmalı. Bilgi yoksa (hüküm saati gelmedi, açık pencere yok) nil.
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
        // Uzun: üst satırda iki bilgiyle sığmaz, alt yuva için.
        case .liveCold: d.today.resume.map { "\($0.live.count) live · \($0.cold.count) cold" }
        case .reset where !d.hasClaude: d.codexLimit?.short.map { "↻ " + Format.clock($0.reset) }
        case .reset: d.limit.map { "↻ " + Format.clock($0.reset) }
        case .limit where !d.hasClaude: d.codexLimit?.short.map { "\($0.used)%" }
        case .limit: d.limit.flatMap { f in limits.calibration.map { "\(Int(f.used($0).rounded()))%" } }
        }
    }
}
