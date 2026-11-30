import SwiftUI
import TokenglassCore

struct GlassPage: View {
    let r: GlassReport
    @State private var selected: String?
    @State private var risen: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `animated: false` yalnızca görüntü çiziminde.
    init(r: GlassReport, animated: Bool = true) {
        self.r = r
        _risen = State(initialValue: !animated)
    }

    private static let colors = [0x2F78C4, 0x7FBCF7, 0xD9793F, 0xF2C14E, 0x58C7A5, 0xA58BE0].map(Color.init(hex:))
    private let outline = Color(hex: 0x9FB4C7)
    private let size = CGSize(width: 880, height: 396)

    private var current: GlassReport.Project? {
        r.projects.first { $0.name == selected } ?? r.biggestChange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(headline).font(.system(size: 38, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
            Text(subtitle).font(.system(size: 16)).foregroundStyle(Style.soft).padding(.top, 8)
            ZStack(alignment: .topLeading) {
                glass("Yesterday", r.yesterday, \.yesterday).offset(x: 20, y: 10)
                glass("Today", r.today, \.today).offset(x: 470, y: 10)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            HStack(spacing: 8) {
                ForEach(Array(r.projects.enumerated()), id: \.element.id) { chip($1, $0) }
            }
            Text(current.map(detail) ?? "").font(.system(size: 16)).lineSpacing(3)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                .padding(.top, 10)
        }
        .onAppear {
            guard !risen else { return }
            withAnimation(reduceMotion ? nil : .spring(duration: 1, bounce: 0.2)) { risen = true }
        }
    }

    // MARK: Bardak

    private func glass(_ name: String, _ side: GlassReport.Side, _ key: KeyPath<GlassReport.Project, GlassReport.Side>) -> some View {
        // Dolu bardak, iki günün büyüğünün biraz üstü: en yüksek sıvı da ağza değmez.
        let full = Double(max(r.yesterday.tokens, r.today.tokens, 1)) / 0.96
        var y = 320.0
        let layers = r.projects.enumerated().compactMap { i, p -> Layer? in
            let n = p[keyPath: key].tokens
            guard n > 0 else { return nil }
            let h = Double(n) / full * 320
            y -= h
            return Layer(project: p, tokens: n, color: color(i, p), y: y, height: h)
        }
        let labels = GlassReport.spread(layers.map(\.mid), spacing: 28, low: 10, high: 312)
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                ForEach(layers) { l in
                    Rectangle().fill(l.color.opacity(l.id == current?.id ? 1 : 0.5))
                        .frame(width: 180, height: l.height + 0.5).offset(y: l.y)
                        .onTapGesture { select(l.id) }
                }
            }
            .frame(width: 180, height: 320, alignment: .topLeading)
            .scaleEffect(y: risen ? 1 : 0, anchor: .bottom)
            .clipShape(GlassShape(closed: true))
            GlassShape(closed: false).stroke(outline, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .frame(width: 180, height: 320)
            VStack(spacing: 4) {
                Text("\(name) · \(Format.tokens(side.tokens))").font(.system(size: 24, weight: .bold))
                Text("≈ \(Format.dollars(side.summary.cost))").font(.system(size: 15)).foregroundStyle(Style.soft)
            }
            .fixedSize()
            .frame(width: 180)
            .offset(y: 330)
            ForEach(Array(layers.enumerated()), id: \.element.id) { i, l in
                Path { p in
                    p.move(to: CGPoint(x: 180 - 18 * min(l.mid, 300) / 300, y: l.mid))
                    p.addLine(to: CGPoint(x: 205, y: labels[i]))
                }
                .stroke(Color(hex: 0x6D8195), lineWidth: 1)
                HStack(spacing: 9) {
                    Circle().fill(l.color).frame(width: 12, height: 12)
                    Text(l.project.name).lineLimit(1).truncationMode(.middle)
                    Text("· " + Format.tokens(l.tokens)).fixedSize()
                }
                .font(.system(size: 16))
                .frame(width: 225, height: 24, alignment: .leading)
                .contentShape(.rect)
                .onTapGesture { select(l.id) }
                .offset(x: 199, y: labels[i] - 12)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(Format.tokens(side.tokens)) tokens, \(Format.dollars(side.summary.cost))")
    }

    private struct Layer: Identifiable {
        var project: GlassReport.Project
        var tokens: Int
        var color: Color
        var y: Double
        var height: Double
        var id: String { project.id }
        var mid: Double { y + height / 2 }
    }

    private func color(_ i: Int, _ p: GlassReport.Project) -> Color {
        p.isRest ? Style.muted : Self.colors[i % Self.colors.count]
    }

    private func select(_ id: String) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { selected = id }
    }

    private func chip(_ p: GlassReport.Project, _ i: Int) -> some View {
        Button { select(p.id) } label: {
            HStack(spacing: 8) {
                Circle().fill(color(i, p)).frame(width: 10, height: 10)
                Text(p.name).font(.system(size: 14)).lineLimit(1).truncationMode(.middle)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(p.id == current?.id ? Style.selected : Style.card, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(p.id == current?.id ? .isSelected : [])
    }

    // MARK: Yazılar

    private var headline: String {
        switch r.mood {
        case .empty: "Today's glass is still empty"
        case .yesterdayEmpty: "The glass was empty by now yesterday"
        case .nearlyEmpty: "Full glass yesterday, barely a sip today"
        case .behind: "Behind yesterday"
        case .same: "On pace with yesterday"
        case .ahead: "Ahead of yesterday"
        }
    }

    private var subtitle: String {
        if r.mood == .empty { return "No usage by this time yesterday either." }
        let y = r.yesterday.tokens == 0 ? "No usage by this time yesterday" : "\(Format.tokens(r.yesterday.tokens)) tokens by this time yesterday"
        var s = "\(y), \(Format.tokens(r.today.tokens)) today. Click a project to see its difference."
        let n = r.yesterday.summary.unpricedMessages + r.today.summary.unpricedMessages
        if n > 0 { s += " \(Format.count(n, "step")) unpriced." }
        return s
    }

    private func detail(_ p: GlassReport.Project) -> String {
        func side(_ name: String, _ s: GlassReport.Side) -> String {
            guard s.tokens > 0, let a = s.first, let b = s.last else { return "\(name): none." }
            let from = Format.clock(a), to = Format.clock(b)
            let when = from == to ? "around \(from)" : "\(from)–\(to)"
            return "\(name): \(Format.tokens(s.tokens)) ≈ \(Format.dollars(s.summary.cost)), \(when), \(Format.count(s.chats, "session")), \(Format.count(s.summary.messages, "step"))."
        }
        let d = p.difference
        let diff = d == 0 ? "No difference." : "\(Format.tokens(abs(d))) \(d < 0 ? "less" : "more")."
        let big = r.projects.count > 1 && d != 0 && p.id == r.biggestChange?.id ? " Biggest part of the difference." : ""
        return "\(side("Today", p.today)) \(side("Yesterday by this time", p.yesterday)) \(diff)\(big)"
    }
}

/// 180×320 bardak: aşağı doğru daralan, dibi yuvarlak.
private struct GlassShape: Shape {
    var closed: Bool
    func path(in _: CGRect) -> Path {
        Path { p in
            p.move(to: .zero)
            p.addLine(to: CGPoint(x: 18, y: 300))
            p.addQuadCurve(to: CGPoint(x: 40, y: 320), control: CGPoint(x: 20, y: 320))
            p.addLine(to: CGPoint(x: 140, y: 320))
            p.addQuadCurve(to: CGPoint(x: 162, y: 300), control: CGPoint(x: 160, y: 320))
            p.addLine(to: CGPoint(x: 180, y: 0))
            if closed { p.closeSubpath() }
        }
    }
}
