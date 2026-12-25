import SwiftUI
import TokenglassCore

/// Selection on the wide Month page: the month on the wheel, and a day picked by hand together with its month.
@MainActor @Observable
final class MonthState {
    let wheel = WheelState()
    private var picked: (month: Date, day: Int)?
    @ObservationIgnored private var starts: [Date] = []
    /// The month asked for before the months were read.
    @ObservationIgnored private var wanted: Date?

    func sync(_ s: [Date]) {
        starts = s
        wheel.sync(s)
        if let w = wanted, let i = s.firstIndex(of: w) { wheel.jump(to: Double(i)) }
        wanted = nil
    }

    /// nil = this month.
    func show(_ m: Date?) {
        picked = nil
        wanted = nil
        guard let m else { wheel.reset(); return }
        if let i = starts.firstIndex(of: m) { wheel.jump(to: Double(i)) } else { wanted = m }
    }

    /// When the month changes, back to that month's own day.
    func day(in m: Date) -> Int? { picked.flatMap { $0.month == m ? $0.day : nil } }

    func pick(_ day: Int?, in m: Date) { picked = day.map { (m, $0) } }
}

/// The wheel of months, the calendar of the selected month and the details of the selected day.
struct MonthPage: View {
    let r: MonthReport
    let state: MonthState
    /// Which tool a row belongs to, while both are counted.
    var icons = false
    /// No AppKit view is placed when drawing an image.
    var interactive = true

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
    private let side = 332.0, shown = 3
    private var index: Int { min(state.wheel.nearest, r.months.count - 1) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            WeekWheel(names: r.wheelNames, wheel: state.wheel, label: "Month", interactive: interactive).offset(y: -15)
            // The calendar can't roll with the wheel; it fades over when a month reaches the middle.
            ZStack(alignment: .topLeading) {
                content(r.months[index]).id(r.months[index].start).transition(.opacity)
            }
            .animation(.easeInOut(duration: 0.15), value: index)
            .offset(y: 40)
        }
        .frame(width: 880, height: 564, alignment: .topLeading)
        .onAppear { state.sync(r.months.map(\.start)) }
        .onChange(of: r.months.map(\.start)) { state.sync($1) }
    }

    private func content(_ m: MonthReport.Month) -> some View {
        let d = m.days[min(max(1, state.day(in: m.start) ?? m.defaultDay), m.days.count) - 1]
        return VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: m.headline, subtitle: subtitle(m), size: PageTitle.underWheel)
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
        .frame(height: 524, alignment: .top) // page 564, content 40 lower: the session list has to know the height that is left
    }

    private func subtitle(_ m: MonthReport.Month) -> String {
        let plan = r.plan?.share(of: m.total.cost).map { ", " + $0 } ?? ""
        var s = "≈ \(Format.dollars(m.total.cost))\(plan). \(m.answer). Pick a day to see what you worked on."
        if m.total.unpricedMessages > 0 { s += " \(Format.count(m.total.unpricedMessages, "step")) unpriced." }
        return s
    }

    private func cell(_ d: MonthReport.Day, _ m: MonthReport.Month, on: Bool) -> some View {
        let t = m.level(d), known = d.state == .past || d.state == .today
        return Button { if known { state.pick(d.id == m.defaultDay ? nil : d.id, in: m.start) } } label: {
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
        .allowsHitTesting(known) // `disabled` dims the faint digit once more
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
                Text(Format.count(d.chats.count, "session"))
                    .font(.system(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .infoMark(MonthReport.Chat.tip)
                let list = VStack(spacing: 0) {
                    ForEach(d.chats) { c in
                        Rectangle().fill(Style.grid).frame(height: 1)
                        chat(c)
                    }
                }
                // The bottom edge fades to show that the list scrolls.
                let fade = LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                                          startPoint: .top, endPoint: .bottom)
                Group { if interactive { ScrollView { list } } else { Color.clear.overlay(alignment: .top) { list }.clipped() } }
                    .mask { Rectangle().fill(d.chats.count > shown ? AnyShapeStyle(fade) : AnyShapeStyle(.black)) }
            }
        }
        .frame(width: side, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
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
                if icons {
                    SourceIcon(source: UsageSource(chat: c.id)).frame(width: 14, height: 14).padding(.trailing, 5)
                        .accessibilityLabel(UsageSource(chat: c.id).name)
                }
                Text(c.project).lineLimit(1).truncationMode(.middle)
                Text(" · \(Format.clock(c.start)) · \(Format.count(c.summary.messages, "step"))").fixedSize()
            }
            .font(.system(size: 13)).foregroundStyle(Style.soft)
        }
        .frame(height: 56)
        .help(title ?? "")
        .accessibilityElement(children: .combine)
    }
}
