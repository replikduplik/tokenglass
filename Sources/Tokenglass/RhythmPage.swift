import SwiftUI
import TokenglassCore

/// Saat başına kullanım olan gün sayısı.
struct RhythmPage: View {
    let r: RhythmReport
    @State private var hovered: Int?

    private var blue: Color { Style.line }
    private var gray: Color { Style.raceBefore.color }
    private let bottom = 336.0, unit = 46.0

    private var hour: Int { hovered ?? r.topHour ?? Calendar.current.component(.hour, from: Date()) }
    private func x(_ h: Int) -> Double { 56 + Double(h) * 34 }
    private func y(_ n: Int) -> Double { bottom - Double(n) * unit }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(r.headline).foregroundStyle(Style.hero).font(.system(size: 38, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6).frame(width: 880, alignment: .leading)
            Text(r.subtitle).font(.system(size: 16)).foregroundStyle(Style.soft).offset(y: 53)
            if r.this.slots + r.last.slots > 0 {
                HStack {
                    Text("When you use Claude").fontWeight(.bold)
                    Spacer()
                    Text(r.hourText(hour)).foregroundStyle(Style.soft)
                }
                .font(.system(size: 16)).frame(width: 880).offset(y: 104)
                HStack(spacing: 6) {
                    Text("Column = days with usage in that hour. Bright = \(RhythmReport.minDays) or more days.")
                    Spacer()
                    RoundedRectangle(cornerRadius: 3).fill(blue).frame(width: 12, height: 12)
                    Text("This week")
                    Capsule().fill(gray).frame(width: 16, height: 3).padding(.leading, 6)
                    Text("All of last week")
                }
                .font(.system(size: 13)).foregroundStyle(Style.soft).frame(width: 880).infoMark(RhythmReport.columnTip).offset(y: 130)
                chart.offset(y: 158)
            } else {
                Text("No usage in these two weeks").font(.system(size: 16)).offset(y: 104)
            }
            WindowLine(r: r).font(.system(size: 16)).offset(y: 536)
        }
        .frame(width: 880, height: 564, alignment: .topLeading)
    }

    private var chart: some View {
        let this = r.this.days, last = r.last.days
        return ZStack(alignment: .topLeading) {
            ForEach([0, 1, 3, 5, 7], id: \.self) { n in
                Path { $0.move(to: CGPoint(x: 46, y: y(n))); $0.addLine(to: CGPoint(x: 880, y: y(n))) }
                    .stroke(Style.grid, lineWidth: 1)
                Text(n == 7 ? "7 days" : "\(n)").font(.system(size: 13)).foregroundStyle(Style.soft)
                    .fixedSize().frame(width: 40, height: 16, alignment: .trailing).offset(y: y(n) - 8)
            }
            RoundedRectangle(cornerRadius: 8).fill(Style.card).frame(width: 34, height: 7 * unit + 6).offset(x: x(hour) - 3, y: y(7) - 6)
            ForEach(0..<24, id: \.self) { h in
                if this[h] > 0 {
                    RoundedRectangle(cornerRadius: 4).fill(blue.opacity(this[h] >= RhythmReport.minDays ? 1 : 0.5))
                        .frame(width: 24, height: Double(this[h]) * unit).offset(x: x(h) + 2, y: y(this[h]))
                }
                if last[h] > 0 { Capsule().fill(gray).frame(width: 30, height: 3).offset(x: x(h) - 1, y: y(last[h]) - 1.5) }
                if h % 3 == 0 {
                    Text(String(format: "%02d", h)).font(.system(size: 13)).foregroundStyle(Style.soft)
                        .frame(width: 34, height: 16).offset(x: x(h) - 3, y: bottom + 8)
                }
                Color.clear.contentShape(.rect).frame(width: 34, height: 350).offset(x: x(h) - 3)
                    .onHover { if $0 { hovered = h } }
            }
        }
        .frame(width: 880, height: 362, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Days with usage by hour, this week and last week")
        .accessibilityValue(r.hourText(hour))
        .accessibilityAdjustableAction { hovered = min(23, max(0, hour + ($0 == .increment ? 1 : -1))) }
    }
}
