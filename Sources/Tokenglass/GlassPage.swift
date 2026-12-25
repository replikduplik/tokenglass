import SwiftUI
import TokenglassCore

struct GlassPage: View {
    let r: GlassReport
    @Binding var wholeDay: Bool
    @Binding var selected: String?
    @State private var listOpen = false
    @State private var risen: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `animated: false` only when drawing an image.
    init(r: GlassReport, wholeDay: Binding<Bool>, selected: Binding<String?>, animated: Bool = true) {
        self.r = r
        _wholeDay = wholeDay
        _selected = selected
        _risen = State(initialValue: !animated)
    }

    // Room for the buttons in the header: the glass area is tight.
    private let size = CGSize(width: 880, height: 380)

    private var current: GlassReport.Project? {
        r.projects.first { $0.name == selected } ?? r.biggestChange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                PageTitle(text: headline)
                HStack(spacing: 20) {
                    PageSubtitle(text: subtitle)
                    Spacer(minLength: 0)
                    HStack(spacing: 8) {
                        ChoiceChip(name: "Until \(now)", color: Style.accent, on: !wholeDay) { wholeDay = false }
                        ChoiceChip(name: "Whole day", color: Style.accent, on: wholeDay) { wholeDay = true }
                    }
                    .fixedSize()
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            ZStack(alignment: .topLeading) {
                glass("Yesterday", wholeDay ? "00:00–24:00" : "00:00–\(now)", r.yesterday, \.yesterday).offset(x: 20, y: 12)
                glass("Today", "00:00–\(now)", r.today, \.today).offset(x: 470, y: 12)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            HStack(spacing: 8) {
                ForEach(Array(r.projects.enumerated()), id: \.element.id) { chip($1, $0) }
            }
            Text(current.map(detail) ?? "").font(.system(size: 16)).lineSpacing(3)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                .padding(.top, 6)
                .allowsHitTesting(false)
        }
        // A click on empty space closes the list.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            if listOpen {
                Button { listOpen = false } label: { Color.clear.contentShape(.rect) }
                    .buttonStyle(.plain).focusable(false).accessibilityHidden(true)
            }
        }
        .overlayPreferenceValue(RestChipKey.self) { anchor in
            GeometryReader { g in
                if listOpen, current?.isRest == true, let anchor {
                    let chip = g[anchor]
                    let x = min(max(chip.midX - RestList.width / 2, 0), size.width + 14 - RestList.width)
                    RestList(projects: r.rest, arrow: chip.midX - x) { listOpen = false }
                        .offset(x: x, y: chip.minY - 12 - RestList.height(r.rest.count))
                }
            }
        }
        .onAppear {
            guard !risen else { return }
            withAnimation(reduceMotion ? nil : .spring(duration: 1, bounce: 0.2)) { risen = true }
        }
    }

    // MARK: Glass

    private func glass(_ name: String, _ hours: String, _ side: GlassReport.Side, _ key: KeyPath<GlassReport.Project, GlassReport.Side>) -> some View {
        // A full glass is a little above the larger of the two days: even the highest level stays below the rim.
        let full = Double(max(r.yesterday.tokens, r.today.tokens, 1)) / 0.96
        var y = 296.0
        let layers = r.projects.enumerated().compactMap { i, p -> Layer? in
            let n = p[keyPath: key].tokens
            guard n > 0 else { return nil }
            let h = Double(n) / full * 296
            y -= h
            return Layer(project: p, tokens: n, color: color(i, p), y: y, height: h)
        }
        let labels = GlassReport.spread(layers.map(\.mid), spacing: 28, low: 10, high: 288)
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                ForEach(layers) { l in
                    Rectangle().fill(l.color.opacity(l.id == current?.id ? 1 : Style.dim))
                        .frame(width: 180, height: max(l.height + Style.overlap, 0.5)).tip(r.tip(for: l.project, key)).offset(y: l.y)
                        .onTapGesture { select(l.id) }
                }
            }
            .frame(width: 180, height: 296, alignment: .topLeading)
            .scaleEffect(y: risen ? 1 : 0, anchor: .bottom)
            .clipShape(GlassShape(closed: true))
            GlassShape(closed: false).stroke(Style.outline, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .frame(width: 180, height: 296)
                .glow(Style.neon)
            VStack(spacing: 4) {
                Text("\(name) · \(Format.tokens(side.tokens))").font(.system(size: 24, weight: .bold))
                Text("\(hours) · ≈ \(Format.dollars(side.summary.cost))").font(.system(size: 15)).foregroundStyle(Style.soft)
            }
            .fixedSize()
            .frame(width: 180)
            .offset(y: 306)
            .allowsHitTesting(false)
            ForEach(Array(layers.enumerated()), id: \.element.id) { i, l in
                Path { p in
                    p.move(to: CGPoint(x: 180 - 18 * min(l.mid, 276) / 276, y: l.mid))
                    p.addLine(to: CGPoint(x: 205, y: labels[i]))
                }
                .stroke(Style.leader, lineWidth: 1)
                HStack(spacing: 9) {
                    Circle().fill(l.color).frame(width: 12, height: 12)
                    Text(l.project.name).lineLimit(1).truncationMode(.middle)
                    Text("· " + Format.tokens(l.tokens)).fixedSize()
                }
                .font(.system(size: 16))
                .frame(width: 225, height: 24, alignment: .leading)
                .tip(r.tip(for: l.project, key))
                .onTapGesture { select(l.id) }
                .offset(x: 199, y: labels[i] - 12)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(hours): \(Format.tokens(side.tokens)) tokens, \(Format.dollars(side.summary.cost))")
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
        p.isRest ? Style.rest : Style.projects[i % Style.projects.count]
    }

    private func select(_ id: String) {
        // Clicking "Other projects" again while it is selected closes the list.
        listOpen = id == GlassReport.restName && !r.rest.isEmpty && !(listOpen && current?.id == id)
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { selected = id }
    }

    private func chip(_ p: GlassReport.Project, _ i: Int) -> some View {
        ChoiceChip(name: p.name, color: color(i, p), on: p.id == current?.id) { select(p.id) }
        .anchorPreference(key: RestChipKey.self, value: .bounds) { p.isRest ? $0 : nil }
        .accessibilityValue(p.isRest ? (listOpen && p.id == current?.id ? "list open" : "list closed") : "")
    }

    // MARK: Text

    private var now: String { Format.clock(r.now) }

    private var headline: String {
        if wholeDay {
            guard r.yesterday.tokens > 0 else { return "No usage yesterday" }
            return "Today so far: \(Int((Double(r.today.tokens) / Double(r.yesterday.tokens) * 100).rounded()))% of yesterday"
        }
        return switch r.mood {
        case .empty: "Today's glass is still empty"
        case .yesterdayEmpty: "The glass was empty by now yesterday"
        case .nearlyEmpty: "Full glass yesterday, barely a sip today"
        case .behind: "Behind yesterday"
        case .same: "On pace with yesterday"
        case .ahead: "Ahead of yesterday"
        }
    }

    private var subtitle: String {
        if r.mood == .empty { return wholeDay ? "No usage yesterday either." : "No usage by this time yesterday either." }
        let y = wholeDay ? "Yesterday all day: \(Format.tokens(r.yesterday.tokens)) tokens" : "Yesterday until \(now): \(Format.tokens(r.yesterday.tokens)) tokens"
        var s = "\(y), today until \(now): \(Format.tokens(r.today.tokens)). Pick a project to see its difference."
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
        return "\(side("Today", p.today)) \(side(wholeDay ? "Yesterday all day" : "Yesterday until \(now)", p.yesterday)) \(diff)\(big)"
    }
}

/// Where the "Other projects" button is; the list is placed by it.
private struct RestChipKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// List of the projects in the "Other projects" layer: a bubble above the button.
private struct RestList: View {
    let projects: [GlassReport.Project]
    let arrow: CGFloat
    let close: () -> Void

    static let width: CGFloat = 400
    private static func rows(_ n: Int) -> CGFloat { min(CGFloat(n) * 30, 225) }
    static func height(_ n: Int) -> CGFloat { 14 + 22 + 30 + rows(n) + 10 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Format.count(projects.count, "other project")).fontWeight(.semibold).frame(height: 22)
                .accessibilityAddTraits(.isHeader)
            row("Project", "Yesterday", "Today").font(.system(size: 13)).foregroundStyle(Style.soft)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(projects) { p in
                        row(p.name, Format.tokens(p.yesterday.tokens), Format.tokens(p.today.tokens))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(p.name): \(Format.tokens(p.yesterday.tokens)) tokens by this time yesterday, \(Format.tokens(p.today.tokens)) today")
                    }
                }
            }
            .frame(height: Self.rows(projects.count))
        }
        .font(.system(size: 14))
        .padding(EdgeInsets(top: 14, leading: 18, bottom: 10, trailing: 18))
        .frame(width: Self.width, height: Self.height(projects.count), alignment: .top)
        .background {
            ZStack(alignment: .topLeading) {
                // A click inside the bubble must not reach the glass below.
                Button {} label: { Color.clear.contentShape(.rect) }
                    .buttonStyle(.plain).focusable(false).accessibilityHidden(true)
                RoundedRectangle(cornerRadius: 14).fill(Style.card)
                    .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
                    .allowsHitTesting(false)
                RoundedRectangle(cornerRadius: 14).strokeBorder(Self.edge).allowsHitTesting(false)
                tip.allowsHitTesting(false)
            }
        }
        .background { Button("Close list", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }

    private static var edge: Color { Style.edge }

    private var tip: some View {
        let y = Self.height(projects.count)
        return ZStack {
            Path { $0.addLines([CGPoint(x: arrow - 9, y: y - 1.5), CGPoint(x: arrow, y: y + 8), CGPoint(x: arrow + 9, y: y - 1.5)]) }.fill(Style.card)
            Path { $0.addLines([CGPoint(x: arrow - 8.5, y: y - 0.5), CGPoint(x: arrow, y: y + 8), CGPoint(x: arrow + 8.5, y: y - 0.5)]) }.stroke(Self.edge)
        }
    }

    private func row(_ name: String, _ old: String, _ new: String) -> some View {
        HStack(spacing: 0) {
            Text(name).lineLimit(1).truncationMode(.middle).help(name)
            Spacer(minLength: 12)
            Text(old).foregroundStyle(Style.soft).frame(width: 90, alignment: .trailing)
            Text(new).frame(width: 90, alignment: .trailing)
        }
        .frame(height: 30)
    }
}

/// A 180×296 glass that narrows toward a rounded bottom.
private struct GlassShape: Shape {
    var closed: Bool
    func path(in _: CGRect) -> Path {
        Path { p in
            p.move(to: .zero)
            p.addLine(to: CGPoint(x: 18, y: 276))
            p.addQuadCurve(to: CGPoint(x: 40, y: 296), control: CGPoint(x: 20, y: 296))
            p.addLine(to: CGPoint(x: 140, y: 296))
            p.addQuadCurve(to: CGPoint(x: 162, y: 276), control: CGPoint(x: 160, y: 296))
            p.addLine(to: CGPoint(x: 180, y: 0))
            if closed { p.closeSubpath() }
        }
    }
}
