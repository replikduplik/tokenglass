import SwiftUI
import TokenglassCore

/// Saatlerin son dört haftası, profil ve son yedi gün.
struct RhythmPage: View {
    let r: RhythmPageReport

    private let left = 64.0, step = 30.5, rowHeight = 27.0, unit = 15.0
    private let shades = [0, 0.34, 0.56, 0.78, 1]
    private let hours = Array(0..<24)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(r.headline).foregroundStyle(Style.hero).font(.system(size: 38, weight: .bold))
                if let why = r.why { InfoMark(tip: why, size: 17, wide: true) }
            }
            Text(r.line).font(.system(size: 17)).foregroundStyle(Style.soft).padding(.top, 6)
            if r.hasUsage {
                map.padding(.top, 44)
                legend.padding(.leading, left).padding(.top, 8)
                Rectangle().fill(Style.grid).frame(height: 1).padding(.vertical, 16)
                HStack(spacing: 6) {
                    Text(r.weekHeadline).font(.system(size: 17, weight: .semibold))
                    Spacer()
                    RoundedRectangle(cornerRadius: 3).fill(Style.accent).frame(width: 12, height: 12)
                    Text("Last 7 days").foregroundStyle(Style.soft)
                    if r.before != nil {
                        Capsule().fill(Style.raceBefore.color).frame(width: 16, height: 3).padding(.leading, 8)
                        Text("The 7 before").foregroundStyle(Style.soft)
                    }
                }
                .font(.system(size: 13))
                columns.padding(.top, 14)
                facts.padding(.top, 12)
            }
        }
        .frame(width: 880, height: 564, alignment: .topLeading)
    }

    private var map: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<7, id: \.self) { d in
                HStack(spacing: 0) {
                    Text(dayNames[d]).font(.system(size: 15)).frame(width: left, alignment: .leading)
                    ForEach(hours, id: \.self) { h in
                        let n = r.map[d][h]
                        RoundedRectangle(cornerRadius: 4).fill(n == 0 ? Style.cell : Style.accent.opacity(shades[min(n, 4)]))
                            .frame(width: step - 2, height: rowHeight - 3).frame(width: step, height: rowHeight)
                            .tip(r.tip(day: d, hour: h))
                    }
                    Text(r.average(d)).font(.system(size: 14)).frame(width: 84, alignment: .trailing)
                }
                .foregroundStyle(Style.soft)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(dayNames[d])
                .accessibilityValue(spoken(d))
            }
            ZStack(alignment: .topLeading) {
                ForEach(Array(stride(from: 0, through: 24, by: 3)), id: \.self) { h in
                    Text(String(format: "%02d", h)).fixedSize().frame(width: 30).offset(x: left + Double(h) * step - 15)
                }
            }
            .font(.system(size: 13)).foregroundStyle(Style.soft)
            .padding(.top, 2)
            .accessibilityHidden(true)
        }
        .overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                ForEach(r.marks, id: \.self) { m in
                    let width = Double(m.count) * step
                    VStack(spacing: 3) {
                        Text("Usual").font(.system(size: 13)).foregroundStyle(Style.soft).fixedSize()
                        Capsule().fill(Style.text).frame(width: width - 4, height: 3)
                    }
                    .frame(width: width)
                    .tip(RhythmPageReport.usualTip)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Usual hours, \(m.lowerBound) to \(m.upperBound)")
                    .offset(x: left + Double(m.lowerBound) * step, y: -27)
                }
                Text("Average").font(.system(size: 13)).foregroundStyle(Style.soft).frame(width: 880, alignment: .trailing).offset(y: -24)
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 5) {
            Text(r.span == 28 ? "Last 4 weeks. Days you used that hour:" : "Days you used that hour:")
            ForEach(1..<5, id: \.self) { n in
                RoundedRectangle(cornerRadius: 3).fill(Style.accent.opacity(shades[n])).frame(width: 14, height: 14).padding(.leading, 6)
                Text("\(n)")
            }
        }
        .font(.system(size: 13)).foregroundStyle(Style.soft)
    }

    private var columns: some View {
        let height = 7 * unit
        return ZStack(alignment: .topLeading) {
            ForEach([0, 7], id: \.self) { n in
                Rectangle().fill(Style.grid).frame(width: 24 * step, height: 1).offset(x: left, y: height - Double(n) * unit)
                Text(n == 7 ? "7 days" : "0").font(.system(size: 13)).foregroundStyle(Style.soft).fixedSize()
                    .offset(y: height - Double(n) * unit - 8)
            }
            ForEach(hours, id: \.self) { h in
                let x = left + Double(h) * step, n = Double(r.days[h]) * unit
                UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(Style.accent)
                    .frame(width: step - 6, height: n).offset(x: x + 3, y: height - n)
                if let b = r.before?[h], b > 0 {
                    let y = height - Double(b) * unit
                    Capsule().fill(Style.window).frame(width: step, height: 6).offset(x: x, y: y - 3)
                    Capsule().fill(Style.raceBefore.color).frame(width: step - 1, height: 3).offset(x: x + 0.5, y: y - 1.5)
                }
                Color.clear.frame(width: step, height: height).tip(r.tip(hour: h)).offset(x: x)
            }
        }
        .frame(width: 880, height: height, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Days with usage by hour, last 7 days")
        .accessibilityValue(hours.filter { r.days[$0] > 0 }.map { "\($0): \(r.days[$0])" }.joined(separator: ", "))
    }

    @ViewBuilder private var facts: some View {
        HStack(spacing: 28) {
            if let longest = r.longest, let tip = r.longestTip {
                fact("Longest stretch", longest, tip)
                fact("Late at night", r.late, RhythmPageReport.lateTip)
            }
            if let limit = r.limitText { Text(limit).fontWeight(.semibold).foregroundStyle(Style.warning) }
        }
        .font(.system(size: 15))
    }

    private func fact(_ name: String, _ value: String, _ tip: Tip) -> some View {
        HStack(spacing: 8) {
            Text(name).foregroundStyle(Style.soft)
            Text(value).bold()
        }
        .tip(tip)
        .accessibilityElement(children: .combine)
    }

    private func spoken(_ d: Int) -> String {
        let used = hours.filter { r.map[d][$0] > 0 }
        return used.isEmpty ? "no usage" : "used in hours " + used.map(String.init).joined(separator: ", ") + ", average \(r.average(d))"
    }
}
