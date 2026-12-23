import SwiftUI
import TokenglassCore

/// Gün × saat haritası.
struct RhythmPanel: View {
    let r: RhythmReport
    /// 5 saatlik pencereler Claude'undur.
    var windows = true
    var codex: CodexLimit?

    private let left = 40.0, step = 11.6
    private let shades = [0, 0.45, 0.65, 0.82, 1]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(r.headline).foregroundStyle(Style.hero).font(.system(size: 20, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Text(r.subtitle).font(.system(size: 13)).foregroundStyle(Style.soft).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 5) {
                if r.headlineIsLastWeek { Text("This week").font(.system(size: 13, weight: .semibold)) }
                ForEach(0..<7, id: \.self) { row($0) }
                ZStack(alignment: .topLeading) {
                    ForEach([0, 6, 12, 18], id: \.self) { h in
                        Text(String(format: "%02d", h)).offset(x: left + Double(h) * step)
                    }
                }
                .font(.system(size: 12)).foregroundStyle(Style.soft)
                .accessibilityHidden(true)
                Text("Box = one hour. Brighter = more of that hour in use.")
                    .font(.system(size: 12)).foregroundStyle(Style.soft).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .infoMark(RhythmReport.boxTip)
            }
            VStack(alignment: .leading, spacing: 3) {
                if windows { WindowLine(r: r, named: codex != nil) }
                if let codex {
                    Text(codex.text(now: .now)).fontWeight(codex.isLow ? .semibold : .regular)
                        .foregroundStyle(codex.isLow ? AnyShapeStyle(Style.warning) : AnyShapeStyle(Style.soft))
                }
            }
            .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ d: Int) -> some View {
        let q = r.this.quarters[d], future = d > r.today
        return HStack(spacing: 0) {
            Text(dayNames[d]).font(.system(size: 13)).foregroundStyle(future ? Style.soft : Style.text).frame(width: left, alignment: .leading)
            ForEach(0..<24, id: \.self) { h in
                RoundedRectangle(cornerRadius: 3)
                    .fill(q[h] > 0 ? Style.accent.opacity(shades[min(q[h], 4)]) : (future ? Style.future : Style.cell))
                    .frame(width: 10, height: 20)
                    .padding(.trailing, step - 10)
                    .tip(r.tip(day: d, hour: h))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(dayNames[d])
        .accessibilityValue(future ? "not yet" : spoken(q))
    }

    private func spoken(_ q: [Int]) -> String {
        let hours = q.indices.filter { q[$0] > 0 }
        return hours.isEmpty ? "no usage" : "used in hours " + hours.map(String.init).joined(separator: ", ")
    }
}

/// Limitli haftada öne çıkar; yoksa sessiz bir satır.
struct WindowLine: View {
    let r: RhythmReport
    /// Altında Codex'in satırı varken hangisinin olduğu yazılır.
    var named = false
    var body: some View {
        Text((named ? "Claude: " : "") + r.windowText).fontWeight(r.limited > 0 ? .semibold : .regular)
            .foregroundStyle(r.limited > 0 ? AnyShapeStyle(Style.warning) : AnyShapeStyle(Style.soft))
    }
}
