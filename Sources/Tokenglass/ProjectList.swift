import SwiftUI
import TokenglassCore

/// The first three projects with their bars, the rest in a list that opens; shared by Today and Month.
struct ProjectList: View {
    let projects: [TodayReport.Project]
    let tip: (TodayReport.Project) -> Tip
    /// Only Today passes it; empty on Month.
    var heat: [String: [SessionHeat]] = [:]
    var now = Date()
    /// Today's rows: status dot, name over a status line, cost on the right. No bars.
    var detailed = false

    private let shown = 3
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: detailed ? 4 : 12) {
            let top = projects.prefix(shown)
            ForEach(top) { p in
                if detailed { row(p) } else { project(p, largest: top[0].summary.tokens.total) }
            }
            if projects.count > shown { more(Array(projects.dropFirst(shown))) }
        }
    }

    /// The remaining projects: one line while closed, a list that scrolls in place when open.
    private func more(_ list: [TodayReport.Project]) -> some View {
        VStack(spacing: 0) {
            Button { expanded.toggle() } label: {
                HStack {
                    Text(expanded ? "Show fewer" : "+" + Format.count(list.count, "project"))
                    // A big warm session in a hidden project: the warning must not stay inside the list.
                    if !expanded, list.contains(where: { heat[$0.name]?.first.map { $0.isWarm(at: now) && $0.isBig } ?? false }) {
                        WarningMark()
                    }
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
                                if let h = heat[p.name]?.first { HeatLine.mark(h, now) }
                                Spacer(minLength: 12)
                                Text("\(Format.tokens(p.summary.tokens.total)) · \(Format.dollars(p.summary.cost))").fixedSize()
                            }
                            .frame(height: 28)
                            .accessibilityElement(children: .combine)
                            .tip(HeatLine.tip(tip(p), heat[p.name], now))
                        }
                    }
                }
                // A last row cut in half shows that there is more.
                .frame(height: min(28 * Double(list.count), 154))
            }
        }
        .padding(.vertical, -6)
    }

    private func row(_ p: TodayReport.Project) -> some View {
        let h = heat[p.name]?.first
        let warm = h?.isWarm(at: now) ?? false, loud = warm && (h?.isBig ?? false)
        let status = h.map { HeatLine.describe($0, now) } ?? "\(Format.tokens(p.summary.tokens.total)) tokens"
        return HStack(spacing: 10) {
            Group {
                if loud {
                    WarningMark()
                } else if warm {
                    Circle().fill(Style.accent).frame(width: 8, height: 8)
                        .background { Circle().fill(Style.accent.opacity(0.2)).frame(width: 16, height: 16) }
                } else if h != nil {
                    Image(systemName: "snowflake").font(.system(size: 10)).foregroundStyle(Style.muted)
                } else {
                    Circle().fill(Style.muted).frame(width: 8, height: 8)
                }
            }
            .frame(width: 10)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(verbatim: status + (p.chats > 0 ? " · " + Format.count(p.chats, "session") : ""))
                    .font(.system(size: 12, weight: loud ? .semibold : .regular))
                    .foregroundStyle(loud ? Style.warning : Style.soft)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 8)
            Text(Format.dollars(p.summary.cost)).font(.system(size: 13)).monospacedDigit().foregroundStyle(Style.soft).fixedSize()
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .tip(HeatLine.tip(tip(p), heat[p.name], now))
    }

    private func project(_ p: TodayReport.Project, largest: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(p.name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
                Text("\(Format.tokens(p.summary.tokens.total)) · \(Format.dollars(p.summary.cost))").fixedSize()
            }
            // A single project always fills the bar: it says nothing.
            if projects.count > 1 {
                GeometryReader { g in
                    UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3)
                        .fill(Style.bar)
                        .frame(width: max(2, g.size.width * Double(p.summary.tokens.total) / Double(max(1, largest))))
                }
                .frame(height: 6)
                .accessibilityHidden(true)
            }
            if let h = heat[p.name] { HeatLine(heats: h, now: now) }
        }
        .accessibilityElement(children: .combine)
        .tip(HeatLine.tip(tip(p), heat[p.name], now))
    }
}
