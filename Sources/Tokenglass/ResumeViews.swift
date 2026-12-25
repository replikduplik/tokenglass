import SwiftUI
import TokenglassCore

/// In Today's project rows, under the bar: the project's session from the last 24 hours.
struct HeatLine: View {
    let heats: [SessionHeat]
    let now: Date

    private var h: SessionHeat { heats[0] }
    private var loud: Bool { h.isWarm(at: now) && h.isBig }

    var body: some View {
        HStack(spacing: 4) {
            Self.mark(h, now)
            Text(verbatim: Self.describe(h, now))
            if heats.count > 1 { Text(verbatim: "· " + rest).foregroundStyle(Style.muted) }
        }
        .font(.system(size: 12, weight: loud ? Font.Weight.semibold : Font.Weight.regular))
        .foregroundStyle(h.isWarm(at: now) ? (h.isBig ? Style.warning : Style.soft) : Style.muted)
        .lineLimit(1)
        .padding(.top, 1)
    }

    /// The other sessions: "2 cold", "1 live, 2 cold".
    private var rest: String {
        let others = heats.dropFirst(), live = others.filter { $0.isWarm(at: now) }.count, cold = others.count - live
        return [live > 0 ? "\(live) live" : nil, cold > 0 ? "\(cold) cold" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    static func describe(_ h: SessionHeat, _ now: Date) -> String {
        let k = Format.tokens(h.context)
        guard h.isWarm(at: now) else {
            return h.resumeCost.map { "Cold · \(k) · resume ≈ \(Format.dollars($0))" } ?? "Cold · \(k) · resume rewrites it"
        }
        if h.isBig { return h.stepCost.map { "Live · \(k) · rereads ≈ \(Format.dollars($0))" } ?? "Live · \(k) context" }
        let m = h.minutesLeft(at: now)
        return m <= 5 ? "Live · \(k) · cools in \(m) min" : "Live · \(k) · warm \(m) min"
    }

    /// A second sign beside the color, for those who can't tell the colors apart. The word ("Live", "Cold") carries the meaning.
    @ViewBuilder static func mark(_ h: SessionHeat, _ now: Date) -> some View {
        if h.isWarm(at: now) && h.isBig {
            WarningMark()
        } else if h.isWarm(at: now) {
            Circle().fill(Style.accent).frame(width: 6, height: 6).accessibilityHidden(true)
        } else {
            Image(systemName: "snowflake").foregroundStyle(Style.muted).font(.system(size: 11)).accessibilityHidden(true)
        }
    }

    /// Added to the row's own tip; tips don't open inside tips.
    static func tip(_ base: Tip, _ heats: [SessionHeat]?, _ now: Date) -> Tip {
        guard let heats, let h = heats.first else { return base }
        var lines = heats.prefix(3).map { "\($0.title ?? "Untitled session")\($0.machine.isEmpty ? "" : " on \($0.machine)"): \(describe($0, now)), last step \(Format.clock($0.last))" }
        if heats.count > 3 { lines.append("+\(heats.count - 3) more") }
        let advice = h.isWarm(at: now)
            ? (h.isBig ? "Every step rereads the whole context. /compact trims it." : "The context stays in the cache while you keep working.")
            : "Writing to it again rewrites the whole context. Need only a little of it? A new session with a short summary costs less."
        return Tip(base.title, base.text + "\n\n" + lines.joined(separator: "\n") + "\n" + advice)
    }
}

struct WarningMark: View {
    var body: some View {
        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Style.warning).font(.system(size: 12))
            .accessibilityLabel("Warning")
    }
}

/// Above Today's project list: opens the Resume view in the big window.
struct ResumeLine: View {
    let r: ResumeReport
    let open: () -> Void

    private var parts: [String] {
        [r.live.isEmpty ? nil : "\(r.live.count) live", r.cold.isEmpty ? nil : "\(r.cold.count) cold",
         r.earlier.isEmpty ? nil : "\(r.earlier.count) earlier"].compactMap { $0 }
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                if r.live.contains(where: \.isBig) { WarningMark() }
                Text(verbatim: parts.joined(separator: " · "))
                Spacer(minLength: 8)
                Text("Resume").fontWeight(.semibold).foregroundStyle(Style.text)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Style.text)
            }
            .font(.system(size: 13))
            .foregroundStyle(Style.link)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Style.tile, in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sessions: " + parts.joined(separator: ", "))
        .accessibilityHint("Opens the sessions you can resume")
    }
}

/// Second view of the Sessions page in the big window: live, cold, earlier.
struct ResumeView: View {
    let r: ResumeReport
    /// A scroll area isn't drawn into images (ImageRenderer): the first four cards and "+n more".
    var interactive = true

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            column("Live", "Cache still warm", r.live, empty: "Nothing live right now.") { liveLine($0) }
            column("Cold", "Last 24 hours, cache expired", r.cold, empty: "No big sessions went cold in the last 24 hours.") { coldLine($0) }
            column("Earlier", r.newStart.map { "Not today · a new session starts ≈ \(Format.tokens($0))" } ?? "Not touched today",
                   r.earlier, empty: "No other projects in your recent history.") { earlierLine($0) }
        }
    }

    /// The window has room for four cards; the rest scrolls, and a card cut in half shows it. A card is 74 pt (measured).
    static let columnHeight: CGFloat = 4 * 74 + 4 * 8 + 37

    static func subtitle(_ r: ResumeReport) -> String {
        r.cold.isEmpty ? "Which sessions are still warm, and what the others cost to resume."
            : "Resuming all \(r.cold.count) cold ones would rewrite about \(Format.dollars(r.coldCost)) of context."
    }

    static func info(_ r: ResumeReport) -> Tip {
        var s = "Claude keeps a session's context in a cache for up to an hour after the last step. After that, writing to the session again rewrites the whole context: that is the resume price."
        if let n = r.newStart { s += " A new session starts at about \(Format.tokens(n)) instead, this week's typical start." }
        return Tip("Live, cold, resume", s)
    }

    private func column(_ name: String, _ sub: String, _ list: [SessionHeat], empty: String,
                        line: @escaping (SessionHeat) -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(name).font(.system(size: 18, weight: .bold))
                    Text("\(list.count)").font(.system(size: 15)).foregroundStyle(Style.soft)
                }
                Text(sub).font(.system(size: 13)).foregroundStyle(Style.soft).lineLimit(1).minimumScaleFactor(0.85)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, 4)
            if list.isEmpty {
                Text(empty).font(.system(size: 13)).foregroundStyle(Style.soft)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Style.card.opacity(0.5), in: .rect(cornerRadius: 12))
            } else if interactive {
                // The window has room for four cards; the rest scrolls, and a card cut in half shows it.
                ScrollView {
                    VStack(spacing: 8) { ForEach(list) { card($0, line: line($0)) } }
                }
                .frame(maxHeight: Self.columnHeight)
            } else {
                ForEach(list.prefix(4)) { card($0, line: line($0)) }
                if list.count > 4 {
                    Text("+\(list.count - 4) more").font(.system(size: 13)).foregroundStyle(Style.soft).padding(.leading, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func card(_ h: SessionHeat, line: some View) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(h.title ?? "Untitled session").font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(h.title == nil ? Style.soft : Style.text)
            Text(verbatim: "\(h.project)\(h.machine.isEmpty ? "" : " on \(h.machine)") · \(when(h.last))").font(.system(size: 13)).foregroundStyle(Style.soft)
                .lineLimit(1).truncationMode(.middle)
            line.font(.system(size: 13)).lineLimit(1).padding(.top, 2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Style.card, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .help(h.title ?? "")
    }

    private func liveLine(_ h: SessionHeat) -> some View {
        HStack(spacing: 5) {
            HeatLine.mark(h, r.now)
            if h.isBig {
                Text(verbatim: "\(Format.tokens(h.context)) · " + (h.stepCost.map { "rereads ≈ \(Format.dollars($0)) a step" } ?? "context"))
                    .fontWeight(.semibold)
            } else {
                let m = h.minutesLeft(at: r.now)
                Text(verbatim: "\(Format.tokens(h.context)) · " + (m <= 5 ? "cools in \(m) min" : "warm \(m) min"))
            }
        }
        .foregroundStyle(h.isBig ? Style.warning : Style.text)
    }

    private func coldLine(_ h: SessionHeat) -> some View {
        HStack(spacing: 5) {
            HeatLine.mark(h, r.now)
            Text(verbatim: "\(Format.tokens(h.context)) · " + (h.resumeCost.map { "resume ≈ \(Format.dollars($0))" } ?? "resume rewrites it"))
        }
        .foregroundStyle(Style.soft)
    }

    private func earlierLine(_ h: SessionHeat) -> some View {
        Text(verbatim: Format.tokens(h.context) + (h.resumeCost.map { " · resume ≈ \(Format.dollars($0))" } ?? ""))
            .foregroundStyle(Style.soft)
    }

    /// Today and yesterday in words, this week by day name, older ones "n days ago".
    private func when(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: r.now) { return "today \(Format.clock(d))" }
        if let y = cal.date(byAdding: .day, value: -1, to: r.now), cal.isDate(d, inSameDayAs: y) { return "yesterday \(Format.clock(d))" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: r.now)).day ?? 0
        return days < 7 ? "\(dayNames[(cal.component(.weekday, from: d) + 5) % 7]) \(Format.clock(d))" : "\(days) days ago"
    }
}
