import Observation
import SwiftUI
import TokenglassCore

/// The selected theme. Views read their colors from it, so a choice shows at once in an open panel and window.
@MainActor @Observable
final class ThemeState {
    static let shared = ThemeState()
    var theme = AppTheme.load(from: .standard)

    func select(_ t: AppTheme) {
        theme = t
        t.save(to: .standard)
    }
}

/// All colors of a theme.
struct Palette: Sendable {
    var text, soft, gear, link, warning, accent, muted, rest, card, selected: Color
    /// Background of the panel, background of the big window, empty part of the small columns.
    var ground, window, well: Color
    /// In the panel: boxes, the tab pill, empty and future hours of the rhythm map.
    var tile, pill, cell, future: Color
    var grid, edge, outline, leader, ring: Color
    var projects, tools, kinds, panelKinds: [Color]
    var line, area: Color
    /// Last week in the race, and last week's mark in the rhythm.
    var race: RGB, raceBefore: RGB
    /// Opacity of the glass layers that aren't selected, and the overlap between layers (negative = a gap).
    var dim, overlap: Double
    var hero, bar: [Color]
    var neon: Color?

    static func of(_ t: AppTheme) -> Palette {
        switch t {
        case .standard: standard
        case .neonCoast: neonCoast
        }
    }

    private static let standard = Palette(
        text: Color(red: 0.953, green: 0.965, blue: 0.976), soft: Color(red: 0.81, green: 0.847, blue: 0.882), gear: Color(red: 0.81, green: 0.847, blue: 0.882),
        link: Color(hex: 0xA9D0FB), warning: .orange, accent: Color(red: 0.427, green: 0.694, blue: 0.969),
        muted: Color(red: 0.486, green: 0.529, blue: 0.576), rest: Color(red: 0.486, green: 0.529, blue: 0.576),
        card: Color(hex: 0x1E3142), selected: Color(hex: 0x2F5F88),
        ground: Color(red: 0.086, green: 0.118, blue: 0.153), window: Color(hex: 0x14212D), well: Color(hex: 0x0F1A24),
        tile: .white.opacity(0.07), pill: .white.opacity(0.2), cell: .white.opacity(0.07), future: .white.opacity(0.03),
        grid: Color(hex: 0x2B3F52), edge: Color(hex: 0x3D566D), outline: Color(hex: 0x9FB4C7), leader: Color(hex: 0x6D8195), ring: .clear,
        projects: [0x2F78C4, 0x7FBCF7, 0xD9793F, 0xF2C14E, 0x58C7A5, 0xA58BE0].map(Color.init(hex:)),
        tools: [0x5FABF5, 0xD9793F, 0xF2C14E, 0x6D8195].map(Color.init(hex:)),
        kinds: [0x8CC4FB, 0x3F88D8, 0xE28A4D].map(Color.init(hex:)),
        panelKinds: [Color(red: 0.663, green: 0.816, blue: 0.984), Color(red: 0.294, green: 0.576, blue: 0.871), Color(red: 0.851, green: 0.475, blue: 0.247)],
        line: Color(hex: 0x5FABF5), area: Color(hex: 0x2F6EA8).opacity(0.45),
        race: RGB(r: 0x5F, g: 0xAB, b: 0xF5), raceBefore: RGB(r: 0x8C, g: 0x9A, b: 0xA8),
        dim: 0.5, overlap: 0.5,
        hero: [Color(red: 0.953, green: 0.965, blue: 0.976)], bar: [Color(red: 0.427, green: 0.694, blue: 0.969)], neon: nil)

    /// The chart colors were chosen with a color blindness simulation; measure again if you change them.
    private static let neonCoast = Palette(
        text: Color(hex: 0xFBF4FF), soft: Color(hex: 0xE8DBF5), gear: Color(hex: 0xFF8AC2),
        link: Color(hex: 0x8FF3EC), warning: Color(hex: 0xFFC65C), accent: Color(hex: 0xFF8AC2),
        muted: Color(hex: 0x857EC4), rest: Color(hex: 0x8F83A8),
        card: Color(hex: 0x351B54), selected: Color(hex: 0x9C185C),
        ground: Color(hex: 0x1A0F30), window: Color(hex: 0x1A0F30), well: Color(hex: 0x1A0B2E),
        tile: Color(hex: 0x3A1F5A).opacity(0.8), pill: Color(hex: 0xA81C66), cell: Color(hex: 0x3A1F5A).opacity(0.8), future: Color(hex: 0x3A1F5A).opacity(0.4),
        grid: Color(hex: 0x56366F), edge: Color(hex: 0x8A4F9C), outline: Color(hex: 0xFF9CCB), leader: Color(hex: 0xA58CC4), ring: .white.opacity(0.75),
        projects: [0xE91974, 0x64F7F6, 0xFF7F0B, 0x8643EF, 0xFBDD4A, 0xE092DE].map(Color.init(hex:)),
        tools: [0x64F7F6, 0xE91974, 0xFBDD4A, 0x8F83A8].map(Color.init(hex:)),
        kinds: [0x64F7F6, 0xE91974, 0xFF9A3D].map(Color.init(hex:)),
        panelKinds: [0x64F7F6, 0xE91974, 0xFF9A3D].map(Color.init(hex:)),
        line: Color(hex: 0xFF8AC2), area: Color(hex: 0xB01E6C).opacity(0.4),
        race: RGB(r: 0xFF, g: 0x8A, b: 0xC2), raceBefore: RGB(r: 0x85, g: 0x7E, b: 0xC4),
        dim: 0.78, overlap: -1.5,
        hero: [Color(hex: 0xFF8AC2), Color(hex: 0xFFB36B)], bar: [Color(hex: 0xFF5FA8), Color(hex: 0xFF9A5C)], neon: Color(hex: 0xFF5FA8))
}

struct RGB: Sendable {
    var r, g, b: Double
    var color: Color { Color(red: r / 255, green: g / 255, blue: b / 255) }
    func mix(_ o: RGB, _ t: Double) -> RGB { RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
}

/// The selected theme's colors, like `Style.text`.
@MainActor @dynamicMemberLookup
enum Style {
    static var palette: Palette { .of(ThemeState.shared.theme) }
    static subscript<T>(dynamicMember path: KeyPath<Palette, T>) -> T { palette[keyPath: path] }

    /// Black or white digits in a calendar cell? The threshold was measured: contrast is at least 4.5 in both themes (in Neon at 0.57).
    static func darkText(on level: Double) -> Bool { level > 0.57 }

    static var hero: AnyShapeStyle { fill(palette.hero) }
    static var bar: AnyShapeStyle { fill(palette.bar) }
    private static func fill(_ c: [Color]) -> AnyShapeStyle {
        c.count == 1 ? AnyShapeStyle(c[0]) : AnyShapeStyle(LinearGradient(colors: c, startPoint: .leading, endPoint: .trailing))
    }
}

extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension View {
    /// Neon glow; if the theme has no neon the view stays as it is.
    @ViewBuilder func glow(_ color: Color?) -> some View {
        if let color { shadow(color: color.opacity(0.8), radius: 5) } else { self }
    }
}
