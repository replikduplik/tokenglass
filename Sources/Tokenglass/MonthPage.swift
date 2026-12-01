import SwiftUI
import TokenglassCore

/// Geniş Month sayfasının seçimi. nil = kendiliğinden: bu ay, ayın varsayılan günü.
@MainActor @Observable
final class MonthState {
    private(set) var month: Date?
    var day: Int?
    /// Sayfadaki ayların başları; klavye adımı için.
    @ObservationIgnored private var starts: [Date] = []

    func sync(_ s: [Date]) { starts = s }

    func show(_ m: Date?) {
        month = m
        day = nil
    }

    func step(_ n: Int) {
        let i = (starts.firstIndex { $0 == month } ?? starts.count - 1) + n
        // Son ay nil tutulur: ay dönünce sayfa yeni aya geçer.
        if starts.indices.contains(i) { show(i == starts.count - 1 ? nil : starts[i]) }
    }
}

struct MonthPage: View {
    let r: MonthReport
    let state: MonthState

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
    private let side = 332.0, shown = 3
    private var index: Int { r.months.firstIndex { $0.start == state.month } ?? r.months.count - 1 }

    var body: some View {
        let m = r.months[index]
        let d = m.days[min(max(1, state.day ?? m.defaultDay), m.days.count) - 1]
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(m.headline).foregroundStyle(Style.hero).font(.system(size: 38, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 12)
                arrow("chevron.left", "Previous month", -1)
                arrow("chevron.right", "Next month", 1)
            }
            .padding(.trailing, -12)
            Text(subtitle(m)).font(.system(size: 16)).foregroundStyle(Style.soft).lineLimit(1).padding(.top, 8)
            HStack(alignment: .top, spacing: 28) {
                VStack(spacing: 6) {
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(dayNames, id: \.self) { Text($0).font(.system(size: 13)).foregroundStyle(Style.soft) }
                    }
                    .accessibilityHidden(true)
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(Array(-m.blanks..<0), id: \.self) { _ in Color.clear.frame(height: 62).accessibilityHidden(true) }
                        ForEach(m.days) { cell($0, m, on: $0.id == d.id) }
                    }
                }
                .frame(width: 520)
                detail(d, m)
            }
            .padding(.top, 20)
        }
        .onAppear { state.sync(r.months.map(\.start)) }
        .onChange(of: r.months.map(\.start)) { state.sync($1) }
    }

    private func subtitle(_ m: MonthReport.Month) -> String {
        var s = "≈ \(Format.dollars(m.total.cost)). \(m.answer). Pick a day to see what you worked on."
        if m.total.unpricedMessages > 0 { s += " \(Format.count(m.total.unpricedMessages, "step")) unpriced." }
        return s
    }

    private func arrow(_ symbol: String, _ label: String, _ n: Int) -> some View {
        let on = r.months.indices.contains(index + n)
        return Button { state.step(n) } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(width: 36, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(on ? Style.link : Style.muted)
        .disabled(!on)
        .accessibilityLabel(label)
    }

    private func cell(_ d: MonthReport.Day, _ m: MonthReport.Month, on: Bool) -> some View {
        let t = m.level(d), known = d.state == .past || d.state == .today
        return Button { if known { state.day = d.id == m.defaultDay ? nil : d.id } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(d.id)").font(.system(size: 13))
                Spacer(minLength: 0)
                if d.summary.tokens.total > 0 {
                    Text(Format.tokens(d.summary.tokens.total)).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .foregroundStyle(!known ? Style.muted : Style.darkText(on: t) ? .black : .white)
            .padding(7)
            .frame(maxWidth: .infinity, minHeight: 62, maxHeight: 62, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: 10).fill(known ? Style.cell : Style.future)
                if t > 0 { RoundedRectangle(cornerRadius: 10).fill(Style.accent.opacity(t)) }
            }
            .overlay { if d.state == .today { RoundedRectangle(cornerRadius: 10).strokeBorder(Style.outline, lineWidth: 1.5) } }
            .overlay { if on { RoundedRectangle(cornerRadius: 12).strokeBorder(Style.text, lineWidth: 2).padding(-3) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(known) // `disabled` soluk rakamı bir kez daha karartıyor
        .accessibilityLabel(m.tip(for: d).title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func detail(_ d: MonthReport.Day, _ m: MonthReport.Month) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(m.title(of: d)).font(.system(size: 20, weight: .bold))
                Text(line(d)).font(.system(size: 15)).foregroundStyle(Style.soft)
            }
            if !d.projects.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(d.projects.prefix(shown)) { project($0, largest: d.projects[0].summary.tokens.total, d) }
                    if d.projects.count > shown {
                        Text("+" + Format.count(d.projects.count - shown, "project")).font(.system(size: 13)).foregroundStyle(Style.soft)
                    }
                }
                Text(d.chats.count > shown ? "Top \(shown) of \(d.chats.count) sessions" : Format.count(d.chats.count, "session"))
                    .font(.system(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .infoMark(MonthReport.Chat.tip)
                VStack(spacing: 8) { ForEach(d.chats.prefix(shown)) { chat($0) } }
            }
        }
        .frame(width: side, alignment: .topLeading)
    }

    private func line(_ d: MonthReport.Day) -> String {
        let s = d.summary
        if s.tokens.total == 0 { return "No usage" }
        var t = "\(Format.tokens(s.tokens.total)) · \(Format.dollars(s.cost)) · \(Format.count(s.messages, "step"))"
        if s.unpricedMessages > 0 { t += " (\(s.unpricedMessages) unpriced)" }
        return t
    }

    private func project(_ p: TodayReport.Project, largest: Int, _ d: MonthReport.Day) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(p.name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
                Text("\(Format.tokens(p.summary.tokens.total)) · \(Format.dollars(p.summary.cost))").fixedSize()
            }
            .font(.system(size: 14))
            UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3).fill(Style.bar)
                .frame(width: max(2, side * Double(p.summary.tokens.total) / Double(max(1, largest))), height: 6)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func chat(_ c: MonthReport.Chat) -> some View {
        let title = r.titles[c.id]
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(title ?? "Untitled session").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    .foregroundStyle(title == nil ? Style.soft : Style.text)
                Spacer(minLength: 8)
                Text(Format.dollars(c.summary.cost)).font(.system(size: 15, weight: .bold)).fixedSize()
            }
            HStack(spacing: 0) {
                Text(c.project).lineLimit(1).truncationMode(.middle)
                Text(" · \(Format.clock(c.start)) · \(Format.count(c.summary.messages, "step"))").fixedSize()
            }
            .font(.system(size: 13)).foregroundStyle(Style.soft)
        }
        .padding(.horizontal, 12)
        .frame(height: 56)
        .background(Style.card, in: .rect(cornerRadius: 12))
        .help(title ?? "")
        .accessibilityElement(children: .combine)
    }
}
