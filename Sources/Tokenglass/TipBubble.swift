import SwiftUI
import TokenglassCore

/// The open tip and where its target is. The text comes anew with every draw: if the numbers refresh while it is open, so does the bubble.
struct TipKey: PreferenceKey {
    struct Shown { var tip: Tip; var wide: Bool; var anchor: Anchor<CGRect> }
    static var defaultValue: Shown? { nil }
    static func reduce(value: inout Shown?, nextValue: () -> Shown?) { value = nextValue() ?? value }
}

extension View {
    /// `wide`: the bubble is wide and to the right of its target, so it doesn't cover the text below.
    func tip(_ tip: Tip, wide: Bool = false) -> some View { modifier(TipTarget(tip: tip, wide: wide)) }

    /// The "i" sits in the right margin: inside the row it would push the sentence down a line and shrink the number.
    @ViewBuilder func infoMark(_ tip: Tip?) -> some View {
        if let tip {
            overlay(alignment: .trailingFirstTextBaseline) { InfoMark(tip: tip).offset(x: 16) }
        } else {
            self
        }
    }

    /// Where bubbles are drawn: the outermost view, so they aren't clipped.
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
            // If the panel closes while the mouse is on it, the exit event may not come.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in hide() }
            .onDisappear(perform: hide)
    }

    /// Keeps bubbles from flashing as the mouse passes by.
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

/// A mark that explains a term.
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
        // If the target is in the lower half the bubble goes above it, so it stays inside the panel.
        let above = target.midY > space.height / 2
        // Beside a tall target: above or below, it would cover other text.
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
