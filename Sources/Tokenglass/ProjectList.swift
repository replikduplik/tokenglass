import SwiftUI
import TokenglassCore

/// İlk üç proje çubuklarıyla, kalanı açılır listede; Today ve Month ortak kullanır.
struct ProjectList: View {
    let projects: [TodayReport.Project]
    let tip: (TodayReport.Project) -> Tip
    /// Yalnız Today verir; Month'ta boş.
    var heat: [String: [SessionHeat]] = [:]
    var now = Date()

    private let shown = 3
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let top = projects.prefix(shown)
            ForEach(top) { project($0, largest: top[0].summary.tokens.total) }
            if projects.count > shown { more(Array(projects.dropFirst(shown))) }
        }
    }

    /// Kalan projeler: kapalıyken tek satır, açılınca yerinde kaydırılan liste.
    private func more(_ list: [TodayReport.Project]) -> some View {
        VStack(spacing: 0) {
            Button { expanded.toggle() } label: {
                HStack {
                    Text(expanded ? "Show fewer" : "+" + Format.count(list.count, "project"))
                    // Gizli projede büyük ve sıcak oturum: uyarı listenin içinde kalmasın.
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
            if let h = heat[p.name] { HeatLine(heats: h, now: now) }
        }
        .accessibilityElement(children: .combine)
        .tip(HeatLine.tip(tip(p), heat[p.name], now))
    }
}
