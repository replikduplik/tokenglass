import AppKit

/// Neon Coast'nin menü çubuğu etiketi. Zemini kendinden olduğu için her duvar kâğıdında okunur.
@MainActor
enum NeonLabel {
    static func image(_ title: String, update: Bool) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let text = NSMutableAttributedString(string: title, attributes: [.font: font])
        let n = text.length
        // Renk, pembeden turuncuya harf harf akar.
        for i in 0..<n {
            let c = color(0xFF8AC2).blended(withFraction: CGFloat(i) / CGFloat(max(n - 1, 1)), of: color(0xFFB36B)) ?? .white
            text.addAttribute(.foregroundColor, value: c, range: NSRange(location: i, length: 1))
        }
        let line = text.size(), left: CGFloat = update ? 17 : 8, sun: CGFloat = 12
        let size = NSSize(width: ceil(left + sun + 5 + line.width + 8), height: 18)
        let image = NSImage(size: size, flipped: false) { box in
            let pill = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 8.5, yRadius: 8.5)
            NSGradient(starting: color(0x1B0B33), ending: color(0x3A124A))?.draw(in: pill, angle: -90)
            color(0xFF5FA8).withAlphaComponent(0.7).setStroke()
            pill.stroke()
            if update {
                color(0x8FF3EC).setFill()
                NSBezierPath(ovalIn: NSRect(x: 7, y: 6, width: 6, height: 6)).fill()
            }
            sunset(NSRect(x: left, y: 3, width: sun, height: 12))
            text.draw(at: NSPoint(x: left + sun + 5, y: (box.height - line.height) / 2))
            return true
        }
        image.isTemplate = false
        return image
    }

    /// Yarım güneş ve altında iki dalga.
    nonisolated private static func sunset(_ r: NSRect) {
        let dome = NSBezierPath()
        let base = r.minY + 5
        dome.appendArc(withCenter: NSPoint(x: r.midX, y: base), radius: 5.5, startAngle: 0, endAngle: 180)
        dome.close()
        NSGradient(starting: color(0xFF4F93), ending: color(0xFFB24D))?.draw(in: dome, angle: 90)
        color(0x64F7F6).setFill()
        NSRect(x: r.minX, y: base - 2.5, width: r.width, height: 1).fill()
        NSRect(x: r.minX + 2.5, y: base - 4.5, width: r.width - 5, height: 1).fill()
    }

    nonisolated private static func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
