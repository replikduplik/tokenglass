import SwiftUI
import TokenglassCore

/// Büyük pencerede Sessions sayfasının üçüncü görünümü: uygulamadan gelen, bütün projelerde ve projeye özel eklentiler.
struct AddonsView: View {
    let r: AddonsReport
    /// Görüntü alırken (ImageRenderer) kaydırma alanı çizilmez: sütun başına dört kart ve "+n more".
    var interactive = true

    private let cards = 4

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            column("From the Claude app", "Comes with the desktop app", count: r.app.count) {
                if r.app.isEmpty { empty("Nothing from the app this week.") } else { list(r.app) }
            }
            column("All projects", "Installed with --scope user", count: r.user.count) {
                if r.user.isEmpty { empty("Nothing installed for every project. Each project loads only what it needs.") } else { list(r.user) }
            }
            column("Per project", "Loaded only in that project", count: r.projects.reduce(0) { $0 + $1.items.count }) {
                if r.projects.isEmpty {
                    empty("No project-only add-ons this week.")
                } else if interactive {
                    scroll {
                        ForEach(r.projects) { p in
                            projectName(p.name)
                            ForEach(p.items) { card($0) }
                        }
                    }
                } else if let first = r.projects.first {
                    projectName(first.name)
                    list(first.items, cards - 1)
                    ForEach(r.projects.dropFirst().prefix(3)) { otherProject($0) }
                    if r.projects.count > 4 { more(r.projects.count - 4, "project") }
                }
            }
        }
    }

    private func column(_ name: String, _ sub: String, count: Int, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(name).font(.system(size: 18, weight: .bold))
                    Text("\(count)").font(.system(size: 15)).foregroundStyle(Style.soft)
                }
                Text(sub).font(.system(size: 13)).foregroundStyle(Style.soft).lineLimit(1).minimumScaleFactor(0.85)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, 4)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private func list(_ items: [AddonsReport.Item], _ limit: Int = 4) -> some View {
        if interactive {
            scroll { ForEach(items) { card($0) } }
        } else {
            ForEach(items.prefix(limit)) { card($0) }
            if items.count > limit { more(items.count - limit, nil) }
        }
    }

    /// Resume sütunlarıyla aynı boy: dört kart ve devamını belli eden yarım kart.
    private func scroll(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 8) { content() } }.frame(maxHeight: ResumeView.columnHeight)
    }

    private func projectName(_ name: String) -> some View {
        Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Style.soft).padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func more(_ n: Int, _ noun: String?) -> some View {
        Text(noun.map { "+" + Format.count(n, $0) } ?? "+\(n) more").font(.system(size: 13)).foregroundStyle(Style.soft).padding(.leading, 4)
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Style.soft).fixedSize(horizontal: false, vertical: true)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Style.card.opacity(0.5), in: .rect(cornerRadius: 12))
    }

    /// İlk projeden sonrakiler tek satır.
    private func otherProject(_ p: AddonsReport.Project) -> some View {
        let never = p.items.filter { if case .never = $0.status { true } else { false } }
        let all = !p.items.isEmpty && never.count == p.items.count
        return HStack(spacing: 5) {
            if never.contains(where: Self.loud) { WarningMark() }
            Text(verbatim: "\(p.name) · \(Format.count(p.items.count, "add-on"))" + (all ? ", never called" : never.isEmpty ? "" : ", \(never.count) never called"))
                .foregroundStyle(Style.soft)
        }
        .font(.system(size: 13)).lineLimit(1).padding(.leading, 4)
    }

    /// Hiç çağrılmayan ve oturum başına 1k'dan büyük: uyarı rengi.
    private static func loud(_ i: AddonsReport.Item) -> Bool {
        if case .never = i.status { return (i.tokens ?? 0) >= 1_000 }
        return false
    }

    private func card(_ i: AddonsReport.Item) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(i.name).font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 6)
                if let t = i.tokens { Text(Format.tokens(t)).font(.system(size: 13)).foregroundStyle(Style.soft).fixedSize() }
            }
            Text(verbatim: i.kind + (i.cost >= 0.005 ? " · \(Format.dollars(i.cost)) this week" : ""))
                .font(.system(size: 13)).foregroundStyle(Style.soft).lineLimit(1)
            status(i).font(.system(size: 13)).lineLimit(1).padding(.top, 2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Style.card, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .help(i.tokens.map { "About \(Format.tokens($0)) tokens in every step of each session that loads it." } ?? "")
    }

    @ViewBuilder private func status(_ i: AddonsReport.Item) -> some View {
        switch i.status {
        case let .used(n, of):
            Text(verbatim: "Used in \(n) of \(Format.count(of, "session"))").foregroundStyle(Style.text)
        case let .never(n):
            HStack(spacing: 5) {
                if Self.loud(i) { WarningMark() }
                Text(verbatim: n == 1 ? "Loaded in 1 session, never called" : "Never called in \(n) sessions")
            }
            .foregroundStyle(Self.loud(i) ? Style.warning : Style.soft)
        case .background:
            Text(verbatim: "Works in the background").foregroundStyle(Style.soft)
        }
    }
}
