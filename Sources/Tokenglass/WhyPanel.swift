import SwiftUI
import TokenglassCore

struct WhyPanel: View {
    let r: WhyReport
    @State private var open: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var remembered: Color { Style.panelKinds[0] }
    private var read: Color { Style.panelKinds[1] }
    private var wrote: Color { Style.panelKinds[2] }

    var body: some View {
        if r.costs.total <= 0 {
            Text("No priced usage yet this week")
                .font(.system(size: 20, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text(headline).foregroundStyle(Style.hero).font(.system(size: 20, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                bar
                VStack(spacing: 0) {
                    let p = r.costs.percents
                    row("Cache read", "Context reused from the cache", "\(p[0])%", remembered,
                        "The conversation so far is read again with every step. The longer the session, the bigger this share.")
                    row("Input", "Context not read from cache", "\(p[1])%", read, "New files, command output and instructions, plus older context written to the cache again after it expired, usually after a long break.")
                    row("Output", "New text from the model", "\(p[2])%", wrote, "Code, replies and thinking that the model produced.")
                    if r.longShare != nil || r.coldRestarts > 0 || r.top3Share != nil || r.openingLoad != nil {
                        Text("Same spend, other angles").font(.system(size: 12)).foregroundStyle(Style.soft)
                            .accessibilityAddTraits(.isHeader)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(EdgeInsets(top: 14, leading: 8, bottom: 2, trailing: 8))
                    }
                    if let s = r.longShare {
                        row("Long context", nil, percent(s), .clear, longText)
                    }
                    if let s = r.top3Share {
                        row(r.chats.count > 3 ? "Top 3 sessions" : "Sessions", nil, percent(s), .clear, nil)
                    }
                    if r.coldRestarts > 0 {
                        row("Cold restarts", nil, "\(r.coldRestarts) · \(Format.dollars(r.coldRestartCost))", .clear,
                            "Times you came back to a session after its cache expired, usually after an hour away. Claude wrote the whole context again. Stepping away? /compact first, or /clear if you're done.")
                    }
                    if let load = r.openingLoad {
                        row("Startup context", nil, "\(Format.tokens(load)) tokens", .clear,
                            "Context in the first step of a typical session started this week. Most of it may be tool definitions and instructions.")
                    }
                }
                .padding(.horizontal, -8)
                if r.unpricedMessages > 0 {
                    Text(Format.unpriced(r.unpricedMessages))
                        .font(.system(size: 12)).foregroundStyle(Style.soft)
                }
            }
        }
    }

    private var headline: String {
        let tenth = Int((r.costs.remembered / r.costs.total * 10).rounded())
        return tenth < 1 ? "This week, less than $1 of every $10 went to cache reads"
            : "This week, about $\(tenth) of every $10 went to cache reads"
    }

    private var bar: some View {
        let parts = [(r.costs.remembered, remembered), (r.costs.read, read), (r.costs.wrote, wrote)]
        return GeometryReader { g in
            HStack(spacing: 2) {
                ForEach(parts.indices, id: \.self) { i in
                    parts[i].1.frame(width: max(0, (g.size.width - 4) * parts[i].0 / r.costs.total))
                        .tip(r.tip(forKind: i))
                }
            }
        }
        .frame(height: 18)
        .clipShape(.rect(cornerRadius: 5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cache read \(r.costs.percents[0]) percent, input \(r.costs.percents[1]) percent, output \(r.costs.percents[2]) percent")
    }

    private var longText: String {
        let s = "Share of cost from steps with more than \(WhyReport.longContext / 1000)k of context."
        return r.lastLongShare.map { s + " Last week \(percent($0))." } ?? s
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

    /// If `text` is nil, the most expensive chats are listed as the details.
    private func row(_ name: String, _ note: String?, _ value: String, _ color: Color, _ text: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { open = open == name ? nil : name } label: {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(name)
                        if let note { Text(note).font(.system(size: 12)).foregroundStyle(Style.soft) }
                    }
                    Spacer()
                    Text(value).fontWeight(.semibold)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium)).foregroundStyle(Style.soft)
                        .rotationEffect(.degrees(open == name ? 90 : 0))
                        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: open)
                        .geometryGroup()
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 40)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(open == name ? "expanded" : "collapsed")
            if open == name {
                Group {
                    if let text {
                        Text(text).fixedSize(horizontal: false, vertical: true)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            if r.chats.count > 3 { Text("Out of \(r.chats.count) sessions this week:") }
                            ForEach(r.top3) { chat($0) }
                        }
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(Style.soft)
                .padding(EdgeInsets(top: 2, leading: 28, bottom: 10, trailing: 8))
            }
        }
    }

    private func chat(_ c: WhyReport.Chat) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 0) {
                Text(c.title ?? "Untitled session").foregroundStyle(Style.text).lineLimit(1).truncationMode(.tail)
                Text(c.project).font(.system(size: 12)).lineLimit(1)
            }
            .tip(Tip(c.title ?? "Untitled session", "\(c.project) · \(Format.dollars(c.cost))"))
            Spacer(minLength: 12)
            Text(Format.dollars(c.cost)).foregroundStyle(Style.text).fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}
