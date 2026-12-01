import SwiftUI
import TokenglassCore

/// Açık ipucu ve hedefinin yeri. Metin her çizimde yeniden gelir: sayılar açıkken yenilenirse balon da yenilenir.
struct TipKey: PreferenceKey {
    struct Shown { var tip: Tip; var wide: Bool; var anchor: Anchor<CGRect> }
    static var defaultValue: Shown? { nil }
    static func reduce(value: inout Shown?, nextValue: () -> Shown?) { value = nextValue() ?? value }
}

extension View {
    /// `wide`: balon geniş ve hedefin sağında; altındaki yazıları örtmez.
    func tip(_ tip: Tip, wide: Bool = false) -> some View { modifier(TipTarget(tip: tip, wide: wide)) }

    /// "i" sağ kenar boşluğunda durur: satırdan yer alsaydı cümle alta iner, sayı küçülürdü.
    @ViewBuilder func infoMark(_ tip: Tip?) -> some View {
        if let tip {
            overlay(alignment: .trailingFirstTextBaseline) { InfoMark(tip: tip).offset(x: 16) }
        } else {
            self
        }
    }

    /// Balonların çizildiği yer: kırpılmasın diye en dış görünüm.
    func tipLayer() -> some View {
        overlayPreferenceValue(TipKey.self) { value in
            GeometryReader { g in
                if let value { TipBubble(tip: value.tip, wide: value.wide, target: g[value.anchor], space: g.size) }
            }
            .allowsHitTesting(false)
        }
    }
}

private struct TipTarget: ViewModifier {
    let tip: Tip
    let wide: Bool
    @State private var shown = false
    @State private var wait: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .onHover { $0 ? arm() : hide() }
            .anchorPreference(key: TipKey.self, value: .bounds) { shown ? TipKey.Shown(tip: tip, wide: wide, anchor: $0) : nil }
            .accessibilityHint(tip.text)
            // Panel fare üstündeyken kapanırsa çıkış olayı gelmeyebilir.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in hide() }
            .onDisappear(perform: hide)
    }

    /// Fare geçerken balonlar yanıp sönmesin.
    private func arm() {
        wait?.cancel()
        wait = Task {
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { shown = true }
        }
    }

    private func hide() {
        wait?.cancel()
        shown = false
    }
}

/// Kavramı açıklayan işaret.
struct InfoMark: View {
    let tip: Tip
    var size = 12.0
    var wide = false

    var body: some View {
        Image(systemName: "info.circle")
            .font(.system(size: size))
            .foregroundStyle(Style.soft)
            .padding(4)
            .tip(tip, wide: wide)
            .padding(-4)
            .accessibilityLabel(tip.title)
    }
}

private struct TipBubble: View {
    let tip: Tip
    let wide: Bool
    let target: CGRect
    let space: CGSize

    private var width: CGFloat { wide ? 400 : 272 }
    private static let margin: CGFloat = 12, gap: CGFloat = 6

    var body: some View {
        // Hedef alt yarıdaysa balon üstte: panelin dışına taşmaz.
        let above = target.midY > space.height / 2
        // Yüksek hedefte balon yanda durur; altta ya da üstte başka yazıları örterdi.
        let beside = wide || (target.height > 120 && space.width > 600)
        let left = target.maxX + Self.gap + width + Self.margin > space.width
        let x = min(max(target.midX - width / 2, Self.margin), max(Self.margin, space.width - Self.margin - width))
        VStack(alignment: .leading, spacing: 2) {
            Text(tip.title).fontWeight(.semibold).foregroundStyle(Style.text).lineLimit(2)
            Text(tip.text).foregroundStyle(Style.soft)
        }
        .font(.system(size: 13))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(width: width, alignment: .leading)
        .background(Style.card, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Style.edge) }
        .compositingGroup()
        .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
        .frame(height: beside ? nil : above ? max(0, target.minY - Self.gap) : max(0, space.height - target.maxY - Self.gap),
               alignment: above ? .bottom : .top)
        .offset(x: beside ? (left ? target.minX - Self.gap - width : target.maxX + Self.gap) : x,
                y: wide ? target.midY - 54 : beside ? target.minY + 8 : above ? 0 : target.maxY + Self.gap)
        .accessibilityHidden(true)
    }
}
