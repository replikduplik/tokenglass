import SwiftUI
import TokenglassCore

struct TodayPanel: View {
    let r: TodayReport

    private var soft: Color { Style.soft }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    (Text(Format.tokens(r.today.tokens.total)).font(.system(size: 42, weight: .semibold))
                        + Text(" tokens").font(.system(size: 18, weight: .semibold)))
                        .foregroundStyle(Style.hero)
                    Spacer(minLength: 12)
                    Text("≈ " + Format.dollars(r.today.cost)).font(.system(size: 24, weight: .semibold)).foregroundStyle(soft)
                }
                .infoMark(.cost)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
                Text(r.answer).font(.system(size: 20, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .infoMark(r.usualTip)
                if r.yesterday.tokens.total > 0 {
                    Text("\(Format.tokens(r.yesterday.tokens.total)) · \(Format.dollars(r.yesterday.cost)) by this time yesterday")
                        .font(.system(size: 13)).foregroundStyle(soft)
                }
            }
            HStack(spacing: 8) {
                kind("Input", r.today.tokens.read, r.costs.read, r.yesterday.tokens.read, r.inputTip)
                kind("Output", r.today.tokens.wrote, r.costs.wrote, r.yesterday.tokens.wrote, r.outputTip)
                kind("Cache read", r.today.tokens.remembered, r.costs.remembered, r.yesterday.tokens.remembered, r.cacheTip)
            }
            if !r.machines.isEmpty { MachineRows(parts: r.machines) }
            if !r.projects.isEmpty { ProjectList(projects: r.projects, tip: r.tip(for:)) }
            Text(footer(r)).font(.system(size: 13)).foregroundStyle(soft).fixedSize(horizontal: false, vertical: true)
        }
        .animation(.smooth, value: r)
    }

    private func kind(_ name: String, _ tokens: Int, _ cost: Double, _ before: Int, _ tip: Tip) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 12)).foregroundStyle(soft)
            Text(Format.tokens(tokens)).font(.system(size: 18, weight: .semibold))
            Text(Format.dollars(cost)).font(.system(size: 13))
            Text("yest. \(Format.tokens(before))").font(.system(size: 12)).foregroundStyle(soft)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Style.tile, in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .tip(tip)
    }

    private func footer(_ r: TodayReport) -> String {
        var s = Format.count(r.chatCount, "session")
        if r.today.unpricedMessages > 0 { s += "\n" + Format.unpriced(r.today.unpricedMessages) }
        return s
    }
}
