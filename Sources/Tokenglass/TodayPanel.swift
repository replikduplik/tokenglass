import SwiftUI
import TokenglassCore

struct TodayPanel: View {
    let r: TodayReport

    private var soft: Color { Style.soft }
    private let shownProjects = 3
    @State private var expanded = false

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
            if !r.projects.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    let top = r.projects.prefix(shownProjects)
                    ForEach(top) { project($0, largest: top[0].summary.tokens.total) }
                    if r.projects.count > shownProjects { more(Array(r.projects.dropFirst(shownProjects))) }
                }
            }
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

    /// Kalan projeler: kapalıyken tek satır, açılınca yerinde kaydırılan liste.
    private func more(_ list: [TodayReport.Project]) -> some View {
        VStack(spacing: 0) {
            Button { expanded.toggle() } label: {
                HStack {
                    Text(expanded ? "Show fewer" : "+" + Format.count(list.count, "project"))
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(Style.link)
                .frame(height: 32)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "expanded" : "collapsed")
            if expanded {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(list) { p in
                            HStack {
                                Text(p.name).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 12)
                                Text("\(Format.tokens(p.summary.tokens.total)) · \(Format.dollars(p.summary.cost))").fixedSize()
                            }
                            .frame(height: 28)
                            .accessibilityElement(children: .combine)
                            .tip(r.tip(for: p))
                        }
                    }
                }
                // Yarım görünen son satır devamı olduğunu belli eder.
                .frame(height: min(28 * Double(list.count), 154))
            }
        }
        .padding(.vertical, -6)
    }

    private func project(_ p: TodayReport.Project, largest: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(p.name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
                Text("\(Format.tokens(p.summary.tokens.total)) · \(Format.dollars(p.summary.cost))").fixedSize()
            }
            GeometryReader { g in
                UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3)
                    .fill(Style.bar)
                    .frame(width: max(2, g.size.width * Double(p.summary.tokens.total) / Double(max(1, largest))))
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .tip(r.tip(for: p))
    }

    private func footer(_ r: TodayReport) -> String {
        var s = Format.count(r.chatCount, "session")
        if r.today.unpricedMessages > 0 { s += "\n" + Format.unpriced(r.today.unpricedMessages) }
        return s
    }
}
