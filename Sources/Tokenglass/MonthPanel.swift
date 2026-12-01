import SwiftUI
import TokenglassCore

struct MonthPanel: View {
    let r: MonthReport
    /// Seçili ayın başı; nil = bu ay. Konum değil tarih: ay dönünce seçim kaymaz.
    @Binding var selected: Date?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
    private var index: Int { r.months.firstIndex { $0.start == selected } ?? r.months.count - 1 }

    var body: some View {
        let m = r.months[index]
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 0) {
                Text(m.name).font(.system(size: 14, weight: .semibold))
                Spacer()
                arrow("chevron.left", "Previous month", index - 1)
                arrow("chevron.right", "Next month", index + 1)
            }
            .padding(.trailing, -9)
            .padding(.vertical, -4)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Text(Format.tokens(m.total.tokens.total)).font(.system(size: 42, weight: .semibold)))\(Text(" tokens").font(.system(size: 18, weight: .semibold)))")
                        .foregroundStyle(Style.hero)
                    Spacer(minLength: 12)
                    Text("≈ " + Format.dollars(m.total.cost)).font(.system(size: 24, weight: .semibold)).foregroundStyle(Style.soft)
                }
                .infoMark(.cost)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
                Text(m.answer).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 4) {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(dayNames, id: \.self) { Text($0).font(.system(size: 12)).foregroundStyle(Style.soft) }
                }
                .accessibilityHidden(true)
                LazyVGrid(columns: columns, spacing: 4) {
                    // Eksi kimlikler: gün numaralarıyla çakışmasın.
                    ForEach(Array(-m.blanks..<0), id: \.self) { _ in Color.clear.frame(height: 34).accessibilityHidden(true) }
                    ForEach(m.days) { cell($0, m) }
                }
            }
            if !m.projects.isEmpty { ProjectList(projects: m.projects, tip: m.tip(for:)).id(m.start) }
            if let s = footer(m) {
                Text(s).font(.system(size: 13)).foregroundStyle(Style.soft).fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(.smooth, value: r)
    }

    private func arrow(_ symbol: String, _ label: String, _ to: Int) -> some View {
        let on = r.months.indices.contains(to)
        return Button { selected = to == r.months.count - 1 ? nil : r.months[to].start } label: {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 28, height: 26).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(on ? Style.link : Style.muted)
        .disabled(!on)
        .accessibilityLabel(label)
    }

    private func cell(_ d: MonthReport.Day, _ m: MonthReport.Month) -> some View {
        let t = m.level(d), known = d.state == .past || d.state == .today
        return Text("\(d.id)").font(.system(size: 12))
            .foregroundStyle(!known ? Style.muted : Style.darkText(on: t) ? .black : .white)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background {
                RoundedRectangle(cornerRadius: 6).fill(known ? Style.cell : Style.future)
                if t > 0 { RoundedRectangle(cornerRadius: 6).fill(Style.accent.opacity(t)) }
            }
            .overlay { if d.state == .today { RoundedRectangle(cornerRadius: 6).strokeBorder(Style.outline, lineWidth: 1.5) } }
            .tip(m.tip(for: d))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(m.tip(for: d).title)
    }

    private func footer(_ m: MonthReport.Month) -> String? {
        var lines: [String] = []
        if let s = m.modelLine { lines.append(s) }
        if m.total.unpricedMessages > 0 { lines.append(Format.unpriced(m.total.unpricedMessages)) }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
