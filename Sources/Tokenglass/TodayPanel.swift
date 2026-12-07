import SwiftUI
import TokenglassCore

struct TodayPanel: View {
    let r: TodayReport
    var openResume: () -> Void = {}

    private var soft: Color { Style.soft }
    private var total: Int { r.today.tokens.total }
    private var before: Int { r.yesterday.tokens.total }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                PanelTotal(summary: r.today)
                verdict
                if r.usual != nil || before > 0 { pace }
            }
            if total > 0 { kinds }
            if !r.machines.isEmpty { MachineRows(parts: r.machines) }
            if !r.projects.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Divider().padding(.bottom, 6)
                    caption("Projects")
                    ProjectList(projects: r.projects, tip: r.tip(for:), heat: r.heat, now: r.now, detailed: true)
                }
            }
            if let resume = r.resume, !resume.isEmpty { ResumeLine(r: resume, open: openResume) }
            if r.today.unpricedMessages > 0 {
                Text(Format.unpriced(r.today.unpricedMessages))
                    .font(.system(size: 13)).foregroundStyle(soft).fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(.smooth, value: r)
    }

    private func caption(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 11)).tracking(0.6).foregroundStyle(soft)
    }

    /// "↑ 43% above usual" in a pill, "for this time of day" beside it.
    @ViewBuilder private var verdict: some View {
        let h = r.headline
        let line = HStack(spacing: 8) {
            Text(h.pill).fontWeight(.semibold).foregroundStyle(Style.accent)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(Style.accent.opacity(0.18), in: .capsule)
            if let note = h.note { Text(note).foregroundStyle(soft) }
        }
        .font(.system(size: 13)).lineLimit(1)
        .accessibilityElement(children: .combine)
        if let tip = r.usualTip { line.tip(tip) } else { line }
    }

    /// Today against the usual day and yesterday, all up to this time, on one scale.
    private var pace: some View {
        let largest = max(total, r.usual ?? 0, before, 1)
        return VStack(spacing: 8) {
            paceRow("Today", total, Format.tokens(total), largest, strong: true)
            if let usual = r.usual {
                let row = paceRow("Usual", usual, Format.tokens(usual), largest)
                if let tip = r.usualTip { row.tip(tip) } else { row }
            }
            if before > 0 {
                paceRow("Yesterday", before, "\(Format.tokens(before)) · \(Format.dollars(r.yesterday.cost))", largest)
            }
        }
    }

    private func paceRow(_ name: String, _ value: Int, _ text: String, _ largest: Int, strong: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(name).frame(width: 68, alignment: .leading)
            GeometryReader { g in
                Capsule().fill(Style.tile)
                Capsule().fill(strong ? Style.bar : AnyShapeStyle(Style.muted))
                    .frame(width: value > 0 ? max(4, g.size.width * Double(value) / Double(largest)) : 0)
            }
            .frame(height: 6)
            .accessibilityHidden(true)
            Text(text).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).frame(width: 96, alignment: .trailing)
        }
        .font(.system(size: 12))
        .foregroundStyle(strong ? Style.text : soft)
        .accessibilityElement(children: .combine)
    }

    /// Input, output and cache read: a bar of cost shares, then one row each.
    private var kinds: some View {
        let colors = Style.panelKinds
        let rows: [(name: String, color: Color, tokens: Int, cost: Double, before: Int, tip: Tip)] = [
            ("Input", colors[1], r.today.tokens.read, r.costs.read, r.yesterday.tokens.read, r.inputTip),
            ("Output", colors[2], r.today.tokens.wrote, r.costs.wrote, r.yesterday.tokens.wrote, r.outputTip),
            ("Cache read", colors[0], r.today.tokens.remembered, r.costs.remembered, r.yesterday.tokens.remembered, r.cacheTip),
        ]
        return VStack(alignment: .leading, spacing: 10) {
            if r.costs.total > 0 {
                caption("Where the \(Format.dollars(r.costs.total)) went")
                GeometryReader { g in
                    HStack(spacing: 2) {
                        ForEach(rows, id: \.name) { row in
                            Rectangle().fill(row.color)
                                .frame(width: max(0, (g.size.width - 4) * row.cost / r.costs.total))
                        }
                    }
                }
                .frame(height: 8)
                .clipShape(.rect(cornerRadius: 4))
                .accessibilityHidden(true)
            }
            VStack(spacing: 8) {
                ForEach(rows, id: \.name) { row in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2).fill(row.color).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(row.name)
                        Spacer(minLength: 8)
                        Text(Format.tokens(row.tokens)).foregroundStyle(soft).frame(width: 52, alignment: .trailing)
                        Text(Format.dollars(row.cost)).fontWeight(.semibold).fixedSize().frame(minWidth: 56, alignment: .trailing)
                        if before > 0 {
                            Text(Format.change(row.tokens, from: row.before) ?? "new")
                                .font(.system(size: 12)).foregroundStyle(soft).frame(width: 56, alignment: .trailing)
                        }
                    }
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                    .tip(row.tip)
                }
            }
            if before > 0 {
                Text("last column: tokens against yesterday")
                    .font(.system(size: 11)).foregroundStyle(soft)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}
