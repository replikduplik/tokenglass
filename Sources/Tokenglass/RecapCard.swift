import SwiftUI
import TokenglassCore

/// Week sekmesinin üstünde her gün duran satır. Pazartesi açık, diğer günler kapalı gelir.
struct RecapCard: View {
    let r: RecapReport
    /// "2026-11-30 open": seçim yalnız o gün geçerli. Sekme değişince görünüm yeniden kurulduğu için kalıcı.
    @AppStorage("recapChoice", store: .standard) private var choice = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let short = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    private var isOpen: Bool { choice.hasPrefix(r.dayKey) ? choice.hasSuffix("open") : r.isMonday }

    func toggle() { choice = "\(r.dayKey) \(isOpen ? "closed" : "open")" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    Text(isOpen ? "Last week, closed" : "Last week").fontWeight(.semibold)
                    Spacer(minLength: 8)
                    Text(isOpen ? r.range : "\(Format.tokens(r.last.tokens.total)) · ≈ \(Format.dollars(r.last.cost))")
                        .font(.system(size: isOpen ? 12 : 14)).foregroundStyle(Style.soft).lineLimit(1).fixedSize()
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium)).foregroundStyle(Style.soft)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: isOpen)
                        .geometryGroup()
                }
                .frame(minHeight: 40)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "expanded" : "collapsed")
            if isOpen { detail.padding(.bottom, 12) }
        }
        .padding(.horizontal, 14)
        .background(Style.card, in: .rect(cornerRadius: 12))
        // Boy animasyonlanırsa pencereyle ayrışır, sekmeler kayar.
        .transaction { $0.animation = nil }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Format.tokens(r.last.tokens.total) + " tokens").font(.system(size: 22, weight: .semibold))
                    Spacer(minLength: 8)
                    Text("≈ " + Format.dollars(r.last.cost)).font(.system(size: 16, weight: .semibold)).foregroundStyle(Style.soft)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
                Text(r.comparison).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) { ForEach(0..<7, id: \.self) { day($0) } }
            VStack(alignment: .leading, spacing: 4) {
                if let line = highlights { Text(line) }
                Text(r.activity)
                if r.last.unpricedMessages > 0 { Text(Format.unpriced(r.last.unpricedMessages)) }
            }
            .font(.system(size: 13)).foregroundStyle(Style.soft).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func day(_ i: Int) -> some View {
        let n = r.days[i], peak = max(1, r.days.max() ?? 1)
        return VStack(spacing: 4) {
            // Doluluk en yoğun güne göre; küçük ama var olan kullanım görünür kalır.
            Rectangle().fill(Color(hex: 0x5FABF5))
                .frame(height: n == 0 ? 0 : max(3, 34 * Double(n) / Double(peak)))
                .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .bottom)
                .background(Color(hex: 0x0F1A24))
                .clipShape(.rect(cornerRadius: 6))
            Text(short[i]).font(.system(size: 12)).foregroundStyle(Style.soft)
        }
        .help("\(short[i]): \(Format.tokens(n)) tokens")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(short[i]): \(Format.tokens(n)) tokens")
    }

    private var highlights: String? {
        var parts: [String] = []
        if let b = r.busiest { parts.append("Busiest: \(short[b]), \(Format.tokens(r.days[b]))") }
        if let p = r.topProject { parts.append("Most spent on: \(p), \(Format.dollars(r.topCost))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
