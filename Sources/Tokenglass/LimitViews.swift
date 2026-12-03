import SwiftUI
import TokenglassCore

/// Sekmelerin altında, yalnız söyleyecek bir şey varken.
struct LimitCardView: View {
    let card: LimitCard
    var calibrate: (Int) -> Void = { _ in }
    var dismiss: () -> Void = {}

    var body: some View {
        switch card {
        case .warning(let w): LimitStrip(w: w)
        case .invite: CalibCard(low: nil, calibrate: calibrate, dismiss: dismiss)
        case .low(let p): CalibCard(low: p, calibrate: calibrate, dismiss: dismiss)
        }
    }
}

/// Saat sıfırlanma değil, bu hızla dolacağı an: cümle koşulla başlar, sıfırlanma ayrı satırda.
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

/// Oran yokken uyarının yerinde: yüzdeyi bir kez sorar.
private struct CalibCard: View {
    let low: Int?
    let calibrate: (Int) -> Void
    let dismiss: () -> Void
    @State private var text = ""

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                if let low {
                    HStack(spacing: 5) {
                        Text("Thanks, \(low)% noted.").font(.system(size: 13, weight: .semibold))
                        InfoMark(tip: LimitForecast.Warning.info)
                    }
                    Text("Under 10% is rough: retry later.").font(.system(size: 12)).foregroundStyle(Style.soft)
                } else {
                    HStack(spacing: 5) {
                        Text("Want limit warnings?").font(.system(size: 13, weight: .semibold))
                        InfoMark(tip: LimitForecast.Warning.info)
                    }
                    Text("Your 5-hour % in Settings → Usage").font(.system(size: 12)).foregroundStyle(Style.soft)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 22)
                    .onChange(of: text) { _, new in text = String(new.filter(\.isNumber).prefix(2)) }
                    .onSubmit {
                        guard let p = Int(text), (1...99).contains(p) else { return }
                        text = ""
                        calibrate(p)
                    }
                    .accessibilityLabel("Your 5-hour limit percent")
                Text("%").foregroundStyle(Style.soft)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 8).frame(height: 26)
            .background(.black.opacity(0.25), in: .rect(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Style.accent.opacity(0.6)))
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 20, height: 26).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Style.soft)
            .accessibilityLabel("Not now")
        }
        .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 10)
        .background(Style.card, in: .rect(cornerRadius: 12))
    }
}
