import SwiftUI

/// Neon Coast background: night, sunset, sea and palms. It doesn't affect the layout and is tied to the bottom edge.
struct NeonScene: View {
    struct Palm { var x, height, lean, scale: Double }
    /// Distance of the horizon from the bottom edge.
    var sea: Double
    var sun: (x: Double, radius: Double)
    var palms: [Palm]

    static let panel = NeonScene(sea: 58, sun: (262, 56), palms: [Palm(x: 14, height: 104, lean: 10, scale: 0.62), Palm(x: 40, height: 66, lean: -6, scale: 0.42)])
    static let window = NeonScene(sea: 78, sun: (770, 108), palms: [Palm(x: 905, height: 330, lean: 18, scale: 1.55), Palm(x: 948, height: 230, lean: -34, scale: 1.1), Palm(x: 22, height: 120, lean: 10, scale: 0.7)])

    var body: some View {
        Canvas { ctx, size in draw(&ctx, size) }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height, horizon = h - sea, r = sun.radius
        func c(_ hex: Int) -> Color { Color(hex: hex) }
        func down(_ stops: [(Int, Double)], _ from: Double, _ to: Double) -> GraphicsContext.Shading {
            .linearGradient(Gradient(stops: stops.map { .init(color: c($0.0), location: $0.1) }),
                            startPoint: CGPoint(x: 0, y: from), endPoint: CGPoint(x: 0, y: to))
        }
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Path { Path(CGRect(x: x, y: y, width: w, height: h)) }

        ctx.fill(box(0, 0, w, h), with: down([(0x160B2E, 0), (0x25103F, 0.55), (0x40124A, 0.82), (0x56164A, 1)], 0, horizon))
        ctx.fill(box(0, 0, w, horizon), with: .radialGradient(Gradient(colors: [c(0xFF5C7A).opacity(0.16), c(0xFF5C7A).opacity(0)]),
                                                              center: CGPoint(x: sun.x, y: horizon), startRadius: 0, endRadius: r * 2.6))
        for i in 0..<46 {
            let d = 1.2 + Double(i % 3) * 0.5
            let y = Double((i * 89 + 13) % max(1, Int(horizon * 0.62)))
            ctx.fill(Path(ellipseIn: CGRect(x: Double((i * 197 + 31) % max(1, Int(w))), y: y, width: d, height: d)),
                     with: .color(.white.opacity(0.07 + Double(i % 4) * 0.035)))
        }

        var disc = ctx
        disc.clip(to: box(0, 0, w, horizon))
        disc.clip(to: Path(ellipseIn: CGRect(x: sun.x - r, y: horizon - r, width: 2 * r, height: 2 * r)))
        disc.opacity = 0.27
        disc.fill(box(0, 0, w, horizon), with: down([(0xFFA04D, 0), (0xFF5C7A, 0.5), (0xE91974, 1)], horizon - r, horizon))
        for (k, t) in [1.5, 2.5, 3.5, 5].enumerated() {
            disc.fill(box(sun.x - r, horizon - r * (0.62 - 0.16 * Double(k)), 2 * r, t), with: .color(c(0x4A1548)))
        }

        // Low buildings on the shore.
        var x = 0.0, i = 0
        while x < w {
            let bw = [26.0, 18, 34, 22, 30, 16][i % 6], bh = [16.0, 28, 12, 22, 9, 32][(i * 5 + 2) % 6]
            if abs(x + bw / 2 - sun.x) > r * 1.05 { ctx.fill(box(x, horizon - bh, bw - 3, bh), with: .color(c(0x1B0B33).opacity(0.5))) }
            x += bw
            i += 1
        }

        ctx.fill(box(0, horizon, w, sea), with: down([(0x0E4A5C, 0), (0x0B1F3A, 1)], horizon, h))
        for k in 0..<9 {
            let y = horizon + 5 + Double(k * k) * 1.15 + Double(k) * 2
            guard y < h - 4 else { break }
            ctx.fill(box(sun.x - r * (1 - 0.06 * Double(k)) + Double((k * 37) % 19), y, r * (1.75 - 0.1 * Double(k)), 1.6),
                     with: .color(c(k % 2 == 0 ? 0xFF7AA8 : 0x5FE9E2).opacity(0.2 - 0.015 * Double(k))))
        }
        for p in palms { ctx.fill(Self.path(p, ground: horizon + 10), with: .color(c(0x120724))) }
    }

    /// A leaning trunk and seven drooping leaves.
    private static func path(_ p: Palm, ground y: Double) -> Path {
        let s = p.scale, tip = CGPoint(x: p.x + p.lean, y: y - p.height)
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        return Path { o in
            o.move(to: at(p.x - 5 * s, y))
            o.addQuadCurve(to: at(tip.x - 2 * s, tip.y), control: at(p.x - 2 * s + p.lean * 0.1, y - p.height * 0.55))
            o.addLine(to: at(tip.x + 2 * s, tip.y))
            o.addQuadCurve(to: at(p.x + 5 * s, y), control: at(p.x + 6 * s + p.lean * 0.1, y - p.height * 0.5))
            o.closeSubpath()
            for (deg, len) in [(-172.0, 58.0), (-150, 66), (-122, 60), (-80, 48), (-58, 58), (-30, 66), (-8, 60)] {
                let a = deg * .pi / 180, l = len * s
                let end = at(tip.x + cos(a) * l, tip.y + sin(a) * l * 0.62 + l * 0.34)
                let mid = at(tip.x + cos(a) * l * 0.55, tip.y + sin(a) * l * 0.75 - 8 * s)
                o.move(to: tip)
                o.addQuadCurve(to: end, control: at(mid.x, mid.y - 7 * s))
                o.addQuadCurve(to: at(tip.x, tip.y + 3 * s), control: at(mid.x + 2 * s, mid.y + 9 * s))
                o.closeSubpath()
            }
        }
    }
}
