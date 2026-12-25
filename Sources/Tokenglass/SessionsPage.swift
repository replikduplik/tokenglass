import SwiftUI
import TokenglassCore

struct SessionsPage: View {
    let r: WhyPageReport
    var resume: ResumeReport?
    @Binding var selected: String?
    /// Claude Code's only; nil while Codex alone is selected.
    let addons: AddonsReport?
    /// Which tool a row belongs to, while both are counted.
    var icons = false
    @Binding var view: SessionsView
    var interactive = true

    private var toolColors: [Color] { Style.tools }
    private var kinds: [(String, Color)] { Array(zip(["Cache read", "Input", "Output"], Style.kinds)) }

    /// The most expensive ones if the selected view has no data.
    private var shown: SessionsView {
        switch view {
        case .resume where resume == nil, .addons where addons == nil: .expensive
        default: view
        }
    }

    private var current: WhyPageReport.Session? { r.sessions.first { $0.id == selected } ?? r.sessions.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if shown == .addons, let addons {
                AddonsView(r: addons, interactive: interactive).padding(.top, 16)
            } else if shown == .resume, let resume {
                ResumeView(r: resume, interactive: interactive).padding(.top, 16)
            } else if let s = current {
                HStack(alignment: .top, spacing: 28) {
                    VStack(spacing: 8) { ForEach(r.sessions) { row($0, on: $0.id == s.id) } }.frame(width: 290)
                    detail(s)
                }
                .padding(.top, 16)
                if let t = r.topTurn { turn(t).padding(.top, 16) }
            }
        }
    }

    /// The chips are on the lower line, so the headline keeps its full width and doesn't shrink.
    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                switch shown {
                case .expensive: PageTitle(text: r.headline)
                case .resume:
                    PageTitle(text: "Where you left off")
                    if let resume { InfoMark(tip: ResumeView.info(resume), size: 17, wide: true) }
                case .addons:
                    PageTitle(text: addons?.headline ?? "")
                    if let addons, !addons.isEmpty { InfoMark(tip: Tip("How add-ons are counted", AddonsReport.info), size: 17, wide: true) }
                }
            }
            HStack(spacing: 20) {
                switch shown {
                case .expensive:
                    PageSubtitle(text: current == nil ? "Sessions show up here with the first step that has a known price." : subtitle)
                case .resume: PageSubtitle(text: resume.map(ResumeView.subtitle) ?? "")
                case .addons: PageSubtitle(text: addons.map { $0.isEmpty ? "MCP servers, plugins and skills show up here once a session loads them." : $0.subtitle } ?? "")
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    // A single choice needs no button.
                    if resume != nil || addons != nil { ChoiceChip(name: "Most expensive", color: Style.accent, on: shown == .expensive) { view = .expensive } }
                    if resume != nil { ChoiceChip(name: "Resume", color: Style.accent, on: shown == .resume) { view = .resume } }
                    if addons != nil { ChoiceChip(name: "Add-ons", color: Style.accent, on: shown == .addons) { view = .addons } }
                }
                .fixedSize()
            }
            .frame(minHeight: 44) // the same place without chips: the page doesn't jump when the tool changes
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var subtitle: String {
        var s = "\(Format.dollars(r.topCost)) of \(Format.dollars(r.total)). Pick a session to see what used the tokens."
        if r.unpricedMessages > 0 { s += " \(Format.count(r.unpricedMessages, "step")) unpriced." }
        return s
    }

    private func row(_ s: WhyPageReport.Session, on: Bool) -> some View {
        Button { selected = s.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(s.title ?? "Untitled session").font(.system(size: 15, weight: .semibold)).lineLimit(2)
                        .multilineTextAlignment(.leading).foregroundStyle(s.title == nil ? Style.soft : Style.text)
                    Spacer(minLength: 0)
                    Text(Format.dollars(s.costs.total)).font(.system(size: 18, weight: .bold)).fixedSize()
                }
                HStack(spacing: 0) {
                    if icons {
                        SourceIcon(source: UsageSource(chat: s.id)).frame(width: 14, height: 14).padding(.trailing, 5)
                            .accessibilityLabel(UsageSource(chat: s.id).name)
                    }
                    Text(s.project).lineLimit(1).truncationMode(.middle)
                    Text(" · \(when(s.start)) · \(Format.count(s.steps, "step"))").fixedSize()
                }
                .font(.system(size: 13)).foregroundStyle(Style.soft)
            }
            .padding(.horizontal, 14)
            .frame(height: 78)
            .background(on ? Style.selected : Style.card, in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(s.title ?? "")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// If the turn is in a listed chat, a click selects that chat.
    private func turn(_ t: WhyPageReport.Turn) -> some View {
        let listed = r.sessions.contains { $0.id == t.chatID }
        return HStack(spacing: 6) {
            // Codex doesn't record where prompts are; while both are counted the line is about Claude alone.
            Text(icons ? "Most expensive Claude turn" : "Most expensive turn").foregroundStyle(Style.soft)
            Text(Format.dollars(t.cost)).bold()
            Text("in").foregroundStyle(Style.soft)
            Text(t.title ?? "an untitled session").bold().lineLimit(1).truncationMode(.middle)
            Text("· " + t.detail).foregroundStyle(Style.soft).fixedSize()
        }
        .font(.system(size: 15))
        .accessibilityElement(children: .combine)
        .tip(t.tip)
        .onTapGesture { if listed { selected = t.chatID } }
        .accessibilityAddTraits(listed ? .isButton : [])
    }

    private func when(_ d: Date) -> String {
        "\(dayNames[(Calendar.current.component(.weekday, from: d) + 5) % 7]) \(Format.clock(d))"
    }

    private func detail(_ s: WhyPageReport.Session) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(s.why).font(.system(size: 20, weight: .bold)).lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
            curve(s)
            HStack(spacing: 10) {
                let costs = [s.costs.remembered, s.costs.read, s.costs.wrote]
                ForEach(0..<3, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Circle().fill(kinds[i].1).frame(width: 10, height: 10)
                            Text(kinds[i].0).font(.system(size: 14)).foregroundStyle(Style.soft).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        Text(Format.dollars(costs[i])).font(.system(size: 18, weight: .bold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Style.card, in: .rect(cornerRadius: 12))
                    .accessibilityElement(children: .combine)
                    .tip(WhyPageReport.tip(forKind: i))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            // Codex doesn't record tool output separately.
            if UsageSource(chat: s.id) == .claude { tools(s) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// Five chats on one scale, so the curves can be compared.
    private var top: Int { max(r.sessions.map(\.peak).max() ?? 0, 1) }

    private func curve(_ s: WhyPageReport.Session) -> some View {
        let w = 562.0, left = 44.0, bottom = 160.0, height = 136.0, n = s.context.count
        func x(_ i: Int) -> Double { n < 2 ? left : left + (w - left - 4) * Double(i) / Double(n - 1) }
        func y(_ v: Int) -> Double { bottom - height * Double(v) / Double(top) }
        let pts = s.context.enumerated().map { CGPoint(x: x($0), y: y($1)) }
        let at = s.context.firstIndex(of: s.peak) ?? 0
        return ZStack(alignment: .topLeading) {
            ForEach(RaceReport.ticks(upTo: top), id: \.self) { v in
                Path { $0.move(to: CGPoint(x: left, y: y(v))); $0.addLine(to: CGPoint(x: w, y: y(v))) }
                    .stroke(Style.grid, lineWidth: 1)
                Text(Format.tokens(v)).font(.system(size: 13)).foregroundStyle(Style.soft)
                    .fixedSize().frame(width: 38, height: 16, alignment: .trailing).offset(y: y(v) - 8)
            }
            Path { p in
                guard let a = pts.first, let z = pts.last else { return }
                p.addLines([CGPoint(x: a.x, y: bottom)] + pts + [CGPoint(x: z.x, y: bottom)])
            }
            .fill(Style.area)
            Path { $0.addLines(pts) }.stroke(Style.line, style: StrokeStyle(lineWidth: 4, lineJoin: .round))
            if n > 0 {
                Circle().fill(Style.line).frame(width: 10, height: 10).offset(x: x(at) - 5, y: y(s.peak) - 5)
                Text("peak \(Format.tokens(s.peak))").font(.system(size: 13)).foregroundStyle(Style.text)
                    .frame(width: 90, height: 16).offset(x: min(max(x(at) - 45, left), w - 90), y: y(s.peak) - 24)
            }
            // A narrow band per step; in a long chat the steps are thinned out.
            let marks = s.marks(), band = (w - left - 4) / Double(max(marks.count - 1, 1))
            ForEach(marks, id: \.self) { i in
                Color.clear.frame(width: band, height: height).tip(s.tip(step: i)).offset(x: x(i) - band / 2, y: bottom - height)
            }
            HStack {
                Text("first step \(Format.tokens(s.context.first ?? 0))")
                Spacer()
                Text("last step \(Format.tokens(s.context.last ?? 0))")
            }
            .font(.system(size: 13)).foregroundStyle(Style.soft)
            .frame(width: w - left, height: 16).offset(x: left, y: 170)
        }
        .frame(width: w, height: 188, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Context size per step: first \(Format.tokens(s.context.first ?? 0)), peak \(Format.tokens(s.peak)), last \(Format.tokens(s.context.last ?? 0))")
    }

    private func tools(_ s: WhyPageReport.Session) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("What tools put into context").fontWeight(.bold)
                Spacer()
                Text(toolNote(s)).foregroundStyle(Style.soft)
            }
            .font(.system(size: 14))
            .infoMark(WhyPageReport.toolsTip)
            if s.toolTokens > 0 {
                GeometryReader { g in
                    HStack(spacing: 2) {
                        ForEach(s.tools.indices, id: \.self) { i in
                            toolColors[color(s, i)]
                                .frame(width: max(1, (g.size.width - 2 * Double(s.tools.count - 1)) * Double(s.tools[i].tokens) / Double(s.toolTokens)))
                                .tip(s.tip(for: s.tools[i]))
                        }
                    }
                }
                .frame(height: 12)
                .clipShape(.rect(cornerRadius: 4))
                .accessibilityHidden(true)
                HStack(spacing: 18) {
                    ForEach(s.tools.indices, id: \.self) { i in
                        HStack(spacing: 6) {
                            Circle().fill(toolColors[color(s, i)]).frame(width: 9, height: 9)
                            Text("\(s.tools[i].name) ~\(Format.tokens(s.tools[i].tokens))").lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                        .tip(s.tip(for: s.tools[i]))
                    }
                }
                .font(.system(size: 13)).foregroundStyle(Style.soft)
            }
        }
    }

    /// "Other" is always gray.
    private func color(_ s: WhyPageReport.Session, _ i: Int) -> Int { s.tools[i].name == "Other" ? 3 : i }

    private func toolNote(_ s: WhyPageReport.Session) -> String {
        let images = s.images > 0 ? " + \(Format.count(s.images, "image")) not counted" : ""
        return s.toolTokens > 0 ? "est., ~\(Format.tokens(s.toolTokens))\(images)" : "no text results\(images)"
    }
}
