import SwiftUI
import TokenglassCore

/// Basılı kalan iki düğme: basılı aracın kullanımı sayılır, ikisi birden toplamdır. Son basılı düğme kalkmaz.
struct SourceKeys: View {
    let on: Set<UsageSource>
    /// Büyük pencerenin alt çubuğu: yalnız düğmeler, sayfa sekmeleriyle aynı boyda.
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
                .saturation(down ? 1 : 0).opacity(down ? 1 : 0.45)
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

/// Simge kurulu uygulamadan okunur: başkasının logosu bu repoya ve pakete girmez.
struct SourceIcon: View {
    let source: UsageSource

    private static let images = Dictionary(uniqueKeysWithValues: UsageSource.allCases.compactMap { s in image(s).map { (s, $0) } })

    var body: some View {
        if let i = Self.images[source] {
            Image(decorative: i, scale: 1).resizable()
        } else {
            // Uygulama kurulu değil (ör. yalnız terminalde kullanılıyor).
            Image(systemName: source == .claude ? "asterisk" : "chevron.left.forwardslash.chevron.right")
                .resizable().scaledToFit().padding(3).foregroundStyle(Style.text)
        }
    }

    /// 8 bit sRGB'ye çizilir: simgenin HDR katmanı bütün paneli solduruyordu.
    private static func image(_ s: UsageSource) -> CGImage? {
        let id = s == .claude ? "com.anthropic.claudefordesktop" : "com.openai.codex", side = 96
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false)).draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        return c.makeImage()
    }
}
