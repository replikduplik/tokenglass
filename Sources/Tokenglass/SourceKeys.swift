import SwiftUI
import TokenglassCore

/// Two buttons that stay pressed: a pressed tool's usage is counted, both together are the sum. The last pressed button doesn't come up.
struct SourceKeys: View {
    let on: Set<UsageSource>
    /// For the bottom bar of the big window: buttons only, as tall as the page tabs.
    var bar = false
    let toggle: (UsageSource) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(UsageSource.allCases, id: \.self) { key($0) }
            if !bar {
                Text(UsageSource.allCases.filter(on.contains).map(\.name).joined(separator: " + "))
                    .font(.system(size: 13)).foregroundStyle(Style.soft).padding(.leading, 4)
                    .accessibilityHidden(true)
                Spacer()
            }
        }
    }

    private func key(_ s: UsageSource) -> some View {
        let down = on.contains(s)
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button { toggle(s) } label: {
            SourceIcon(source: s)
                .frame(width: 24, height: 24)
                .opacity(down ? 1 : 0.7)
                .offset(y: down ? 1 : 0)
                .frame(width: bar ? 48 : 44, height: bar ? 44 : 34)
                .background {
                    if down {
                        shape.fill(Style.selected.shadow(.inner(color: .black.opacity(0.55), radius: 3, y: 2)))
                    } else {
                        shape.fill(Style.tile).shadow(color: .black.opacity(0.35), radius: 1.5, y: 1.5)
                    }
                }
                .overlay { shape.strokeBorder(down ? Style.accent.opacity(0.7) : Color.white.opacity(0.14)) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(s.name)
        .accessibilityLabel("Count \(s.name)")
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(down ? "on" : "off")
    }
}

/// Neutral symbols: the Anthropic and OpenAI logos can't be used without permission, nor dimmed.
struct SourceIcon: View {
    let source: UsageSource

    var body: some View {
        Image(systemName: source == .claude ? "asterisk" : "chevron.left.forwardslash.chevron.right")
            .resizable().scaledToFit().padding(3).foregroundStyle(Style.text)
    }
}
