import SwiftUI
import TokenglassCore

/// Below the tabs, only when there is something to say.
struct LimitCardView: View {
    let card: LimitCard
    var calibrate: (Int, LimitEvent) -> Void = { _, _ in }
    var dismiss: () -> Void = {}

    var body: some View {
        switch card {
        case .warning(let w): LimitStrip(w: w)
        case .invite: CalibCard(low: nil, calibrate: calibrate, dismiss: dismiss)
        case .low(let p): CalibCard(low: p, calibrate: calibrate, dismiss: dismiss)
        }
    }
}

/// The time is when it fills up at this pace, not the reset: the sentence starts with the condition, the reset has its own line.
private struct LimitStrip: View {
    let w: LimitForecast.Warning

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(Style.warning).frame(width: 8, height: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            VStack(alignment: .leading, spacing: 3) {
                (Text("At this pace ").fontWeight(.semibold) + Text("you'll hit the limit at ")
                    + Text(Format.clock(w.full)).fontWeight(.semibold).foregroundColor(Style.warning))
                    .font(.system(size: 13))
                Text("\(w.gap) before it resets at \(Format.clock(w.reset)) · \(w.used)% used")
                    .font(.system(size: 12)).foregroundStyle(Style.soft)
            }
            Spacer(minLength: 0)
            InfoMark(tip: LimitForecast.Warning.info).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 14 }
        }
        .lineLimit(1)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Style.card, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .contain)
    }
}

/// In the warning's place while there is no ratio: asks once for the percentage and the reset time.
private struct CalibCard: View {
    let low: Int?
    let calibrate: (Int, LimitEvent) -> Void
    let dismiss: () -> Void
    @State private var percent = ""
    @State private var reset = ""
    @FocusState private var focus: Field?
    private enum Field { case percent, reset }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text(low.map { "Thanks, \($0)% noted." } ?? "Want limit warnings?").font(.system(size: 13, weight: .semibold))
                InfoMark(tip: LimitForecast.Warning.info)
                Spacer(minLength: 0)
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 20, height: 20).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Style.soft)
                .accessibilityLabel("Not now")
            }
            Text(low == nil ? "Copy both from Claude → Settings → Usage" : "Under 10% is rough: retry later.")
                .font(.system(size: 12)).foregroundStyle(Style.soft).padding(.top, -5)
            HStack(spacing: 8) {
                HStack(spacing: 3) {
                    TextField("", text: $percent)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 22)
                        .focused($focus, equals: .percent)
                        .onChange(of: percent) { _, new in percent = String(new.filter(\.isNumber).prefix(2)) }
                        .accessibilityLabel("Your 5-hour limit percent")
                    Text("%").foregroundStyle(Style.soft)
                }
                .modifier(FieldBox())
                Text("Resets at").font(.system(size: 12)).foregroundStyle(Style.soft)
                TextField("", text: $reset, prompt: Text("11:10 PM").foregroundStyle(Style.soft.opacity(0.45)))
                    .frame(width: 66)
                    .focused($focus, equals: .reset)
                    .onChange(of: reset) { _, new in reset = LimitEvent.formatReset(new) }
                    .accessibilityLabel("When your 5-hour limit resets")
                    .modifier(FieldBox())
            }
            .textFieldStyle(.plain)
            .font(.system(size: 13, weight: .semibold))
            .onSubmit(submit)
        }
        .lineLimit(1)
        .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 10)
        .background(Style.card, in: .rect(cornerRadius: 12))
    }

    /// Saves when both are valid; otherwise moves to the missing one.
    private func submit() {
        guard let p = Int(percent), (1...99).contains(p) else { focus = .percent; return }
        guard let e = LimitEvent(reset: reset, now: .now) else { focus = .reset; return }
        percent = ""
        reset = ""
        calibrate(p, e)
    }
}

private struct FieldBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 8).frame(height: 26)
            .background(.black.opacity(0.25), in: .rect(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Style.accent.opacity(0.6)))
    }
}
