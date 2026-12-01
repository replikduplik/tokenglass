import SwiftUI
import TokenglassCore

/// Haftalar tekerleği ve seçili haftanın bir öncekiyle yarışı.
struct RacePage: View {
    let r: HistoryReport
    let wheel: WheelState
    /// Görüntüye çizerken AppKit görünümü konmaz.
    var interactive = true
    /// Elle seçilen gün; hafta değişince o haftanın kendi gününe döner.
    @State private var selected: (week: Date, day: Int)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let short = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    private var index: Int { min(wheel.nearest, r.weeks.count - 1) }
    private var week: HistoryReport.Week { r.weeks[index] }
    private var day: Int { selected.flatMap { $0.week == week.start ? $0.day : nil } ?? week.defaultDay }

    var body: some View {
        ZStack(alignment: .topLeading) {
            WeekWheel(names: r.weeks.map(\.name), wheel: wheel, interactive: interactive).offset(y: -15)
            Group {
                RaceHeadline(r: r, wheel: wheel).offset(y: 40)
                Text(subtitle).font(.system(size: 16)).foregroundStyle(Style.soft)
                    .lineLimit(1).minimumScaleFactor(0.8).frame(width: 880, alignment: .leading).offset(y: 88)
                RaceChart(r: r, wheel: wheel, day: day)
                    .frame(width: 880, height: 362)
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { d in
                                Color.clear.frame(width: RaceChart.width / 7, height: 310).tip(r.tip(week: index, day: d))
                            }
                        }
                        .offset(x: RaceChart.left, y: 13)
                    }
                    .offset(y: 106)
                    .gesture(SpatialTapGesture().onEnded { tap in
                        let d = (tap.location.x - RaceChart.left) / RaceChart.width * 7
                        if d >= 0, d < 7 { select(Int(d)) }
                    })
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Cumulative tokens: \(week.name) \(Format.tokens(week.race.this.tokens.total)), week before \(Format.tokens(week.race.last.tokens.total))")
                HStack(spacing: 8) { ForEach(week.race.days) { chip($0) } }.offset(y: 469)
                Text(detail).font(.system(size: 16)).lineSpacing(3).lineLimit(2)
                    .frame(width: 880, height: 46, alignment: .topLeading).offset(y: 521)
            }
            // "Hareketi azalt": kayma yok, haftalar solarak değişir.
            .id(reduceMotion ? index : -1)
            .transition(.opacity)
        }
        .frame(width: 880, height: 564, alignment: .topLeading)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : nil, value: index)
        .onAppear { wheel.sync(r.weeks.map(\.start)) }
        .onChange(of: r.weeks.map(\.start)) { wheel.sync($1) }
    }

    private func select(_ d: Int) { selected = (week.start, d) }

    private func chip(_ d: RaceReport.Day) -> some View {
        Button { select(d.id) } label: {
            HStack(spacing: 8) {
                Circle().fill(d.state == .future ? Style.muted : RaceChart.blue.color).overlay { Circle().strokeBorder(Style.ring) }.frame(width: 10, height: 10)
                Text(short[d.id]).font(.system(size: 14))
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(d.id == day ? Style.selected : Style.card, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(d.id == day ? .isSelected : [])
    }

    // MARK: Yazılar

    private var subtitle: String {
        func part(_ s: Summary) -> String { "\(Format.tokens(s.tokens.total)) ≈ \(Format.dollars(s.cost))" }
        let w = week, before = index > 0 ? r.weeks[index - 1] : nil
        if w.race.this.tokens.total == 0, w.race.last.tokens.total == 0 {
            return before == nil && w.isCurrent ? "The line starts with your first message." : "Nothing recorded in either week."
        }
        var s: String
        if w.isCurrent {
            s = "This week \(part(w.race.this))"
            if r.isComparable(index) {
                s = "\(Format.tokens(w.race.lastSoFar)) by this point last week. " + s
            }
            s += before == nil ? "." : ", all of last week \(part(w.race.last))\(before!.isPartial ? " (incomplete)" : "")."
        } else {
            s = "\(w.name): \(part(w.race.this))."
            if let before { s += " \(before.name): \(part(w.race.last))\(before.isPartial ? " (incomplete)" : "")." }
        }
        let n = w.race.this.unpricedMessages + w.race.last.unpricedMessages
        if n > 0 { s += " \(Format.count(n, "step")) unpriced." }
        return s
    }

    private var detail: String {
        let w = week, d = w.race.days[day], name = short[day]
        let which = w.isCurrent ? "last \(name)" : "the \(name) before"
        let before = d.last.tokens.total == 0 ? "none \(which)" : "\(which) \(Format.tokens(d.last.tokens.total))"
        if d.state == .future { return "\(name): not here yet, \(before)." }
        let until = d.state == .today ? " (as of \(Format.clock(w.race.now)))" : ""
        if d.this.tokens.total == 0 { return "\(name): no usage\(until), \(before)." }
        let top = d.projects.prefix(3).map { "\($0.name) \(Format.dollars($0.cost))" }.joined(separator: ", ")
        return "\(name): \(Format.tokens(d.this.tokens.total)) ≈ \(Format.dollars(d.this.cost))\(until), \(before). \(Format.count(d.chats, "session")). Top: \(top)."
    }
}

/// Manşetteki fark tekerlekle birlikte akar.
private struct RaceHeadline: View {
    let r: HistoryReport
    let wheel: WheelState

    var body: some View {
        let p = min(max(wheel.pos, 0), Double(r.weeks.count - 1))
        let a = Int(p), b = min(a + 1, r.weeks.count - 1), t = p - Double(a), n = min(Int(p.rounded()), r.weeks.count - 1)
        let lead = t > 0 && r.isComparable(a) && r.isComparable(b)
            ? Int(Double(r.weeks[a].race.lead) * (1 - t) + Double(r.weeks[b].race.lead) * t) : nil
        Text(r.headline(n, lead: lead)).foregroundStyle(Style.hero).font(.system(size: 34, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
            .frame(width: 880, alignment: .leading)
    }
}

/// Her haftanın rolü tekerleğin konumundan gelir: 0 = seçili (mavi), 1 = bir önceki (gri), dışı solar.
private struct RaceChart: View {
    static var blue: RGB { Style.race }
    static var gray: RGB { Style.raceBefore }
    static let left = 50.0, width = 700.0, bottom = 323.0, height = 300.0

    let r: HistoryReport
    let wheel: WheelState
    let day: Int

    private func top(_ i: Int) -> Double {
        Double(max(r.weeks[i].race.this.tokens.total, r.weeks[i].race.last.tokens.total, 1)) * 1.06
    }
    private func x(_ d: Double) -> Double { Self.left + d / 7 * Self.width }

    var body: some View {
        let p = min(max(wheel.pos, 0), Double(r.weeks.count - 1))
        // Canvas'ın içindeki okuma izlenmez; tema değişince yeniden çizilsin.
        let _ = ThemeState.shared.theme
        Canvas { ctx, _ in draw(&ctx, p) }
    }

    private func draw(_ ctx: inout GraphicsContext, _ p: Double) {
        let a = Int(p), b = min(a + 1, r.weeks.count - 1), t = p - Double(a)
        let top = top(a) * (1 - t) + top(b) * t
        func y(_ tokens: Int) -> Double { Self.bottom - Double(tokens) / top * Self.height }
        func text(_ s: String, _ size: Double, _ c: Color) -> Text { Text(s).font(.system(size: size)).foregroundStyle(c) }

        ctx.fill(Path(roundedRect: CGRect(x: x(Double(day)), y: 13, width: Self.width / 7, height: 310), cornerRadius: 10), with: .color(Style.card))
        for v in top < 3 ? [0] : RaceReport.ticks(upTo: Int(top)) {
            ctx.stroke(Path { $0.move(to: CGPoint(x: Self.left, y: y(v))); $0.addLine(to: CGPoint(x: Self.left + Self.width, y: y(v))) },
                       with: .color(Style.grid), lineWidth: 1)
            ctx.draw(text(Format.tokens(v), 13, Style.soft), at: CGPoint(x: 42, y: y(v)), anchor: .trailing)
        }
        for (i, s) in ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].enumerated() {
            ctx.draw(text(s, 13, Style.soft), at: CGPoint(x: x(Double(i) + 0.5), y: 341))
        }

        var labels: [(x: Double, y: Double, alpha: Double, name: String)] = []
        var plot = ctx
        plot.clip(to: Path(CGRect(x: Self.left - 6, y: 8, width: Self.width + 12, height: 324)))
        // Önce gri, üstüne mavi.
        for (i, w) in r.weeks.enumerated() {
            let role = p - Double(i)
            guard role > -1, role < 2, let end = w.race.thisLine.last else { continue }
            let alpha = role < 0 ? 1 + role : role > 1 ? 2 - role : 1
            let shift = role < 0 ? -role * 120 : role > 1 ? -(role - 1) * 120 : 0
            let g = min(max(role, 0), 1), color = Self.blue.mix(Self.gray, g).color
            var layer = plot
            layer.opacity = alpha
            layer.translateBy(x: shift, y: 0)
            layer.stroke(Path { $0.addLines(w.race.thisLine.map { CGPoint(x: x($0.day), y: y($0.tokens)) }) },
                         with: .color(color), style: StrokeStyle(lineWidth: 4 - g, lineCap: .round, lineJoin: .round))
            if w.isCurrent {
                layer.fill(Path(ellipseIn: CGRect(x: x(end.day) - 5, y: y(end.tokens) - 5, width: 10, height: 10)), with: .color(color))
            }
            labels.append((x(end.day) + 12 + shift, min(y(end.tokens), Self.bottom - 10), alpha, w.name))
        }
        // Yan yana biten çizgilerin adları üst üste binmesin.
        labels.sort { $0.y < $1.y }
        for i in labels.indices.dropFirst().reversed() where abs(labels[i].x - labels[i - 1].x) < 90 {
            labels[i - 1].y = min(labels[i - 1].y, labels[i].y - 19)
        }
        for l in labels where l.y > 8 {
            var layer = ctx
            layer.opacity = l.alpha
            let label = layer.resolve(text(l.name, 15, Style.text)), size = label.measure(in: CGSize(width: 200, height: 30))
            // Grafiğin içinde kalan ad çizgiye binmesin.
            if l.x < Self.left + Self.width {
                layer.fill(Path(roundedRect: CGRect(x: l.x - 3, y: l.y - size.height / 2, width: size.width + 6, height: size.height), cornerRadius: 4),
                           with: .color(Style.window.opacity(0.85)))
            }
            layer.draw(label, at: CGPoint(x: l.x, y: l.y), anchor: .leading)
        }
    }
}
