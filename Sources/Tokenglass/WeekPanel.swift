import SwiftUI
import TokenglassCore

struct WeekPanel: View {
    let r: WeekReport
    let recap: RecapReport
    let answer: String

    private let short = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    private let barHeight: CGFloat = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if recap.last.tokens.total > 0 { RecapCard(r: recap) }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Text(Format.tokens(r.this.tokens.total)).font(.system(size: 42, weight: .semibold)))\(Text(" tokens").font(.system(size: 18, weight: .semibold)))")
                        .foregroundStyle(Style.hero)
                    Spacer(minLength: 12)
                    Text("≈ " + Format.dollars(r.this.cost)).font(.system(size: 24, weight: .semibold)).foregroundStyle(Style.soft)
                }
                .infoMark(.cost)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
                Text(answer).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 16) {
                legend("This week", nil, Style.accent)
                // Geçen haftanın toplamı üstteki şeritte.
                legend("Last week", nil, Style.muted)
            }
            if !r.machines.isEmpty { MachineRows(parts: r.machines) }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(r.days) { day($0) }
            }
            Text(footer).font(.system(size: 13)).foregroundStyle(Style.soft).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .infoMark(WeekReport.freshTip)
        }
        .animation(.smooth, value: r)
    }

    private func legend(_ name: String, _ s: Summary?, _ color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(s.map { "\(name) \(Format.tokens($0.tokens.total)) · $\(Int($0.cost.rounded()))" } ?? name)
                .font(.system(size: 12)).foregroundStyle(Style.soft).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func day(_ d: WeekReport.Day) -> some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 2) {
                bar(d.last, Style.muted)
                bar(d.this, Style.accent)
            }
            .frame(height: barHeight, alignment: .bottom)
            Text(short[d.id]).font(.system(size: 12)).foregroundStyle(Style.soft)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .tip(r.tip(for: d))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(d))
    }

    private func bar(_ s: Summary, _ color: Color) -> some View {
        let n = s.tokens.total
        // Sıfır çubuk çizilmez; küçük ama var olan kullanım en az 1 pt görünür.
        let h = n == 0 ? 0 : max(1, barHeight * CGFloat(n) / CGFloat(max(1, r.peak)))
        return UnevenRoundedRectangle(topLeadingRadius: min(3, h), topTrailingRadius: min(3, h))
            .fill(color).frame(width: 12, height: h)
    }

    private func label(_ d: WeekReport.Day) -> String {
        func part(_ s: Summary) -> String { "\(Format.tokens(s.tokens.total)) tokens (≈ \(Format.dollars(s.cost)))" }
        return "\(short[d.id]): this week \(d.isFuture ? "not yet" : part(d.this)), last week \(part(d.last))"
    }

    private var footer: String {
        var s = "Without cache reads: \(Format.tokens(r.this.tokens.fresh)), all of last week \(Format.tokens(r.last.tokens.fresh))"
        let n = r.this.unpricedMessages + r.last.unpricedMessages
        if n > 0 { s += "\n" + Format.unpriced(n) }
        return s
    }
}
