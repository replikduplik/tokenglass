import SwiftUI
import TokenglassCore

/// Büyük sayfaların manşeti.
struct PageTitle: View {
    /// Tekerlekli sayfalarda manşet küçüktür.
    static let underWheel = 34.0
    let text: String
    var size = 38.0

    var body: some View {
        Text(text).foregroundStyle(Style.hero).font(.system(size: size, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
    }
}

struct PageSubtitle: View {
    let text: String

    var body: some View {
        Text(text).font(.system(size: 16)).foregroundStyle(Style.soft).lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// Manşet ve altındaki satır. Week ikisini ayrı koyar: manşeti tekerlekle birlikte akar.
struct PageHeader: View {
    let title: String
    let subtitle: String
    var size = 38.0
    var info: Tip?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                PageTitle(text: title, size: size)
                if let info { InfoMark(tip: info, size: 17, wide: true) }
            }
            PageSubtitle(text: subtitle)
        }
        // Dar yerde yazı küçülmesin diye boyu pazarlıksız.
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Renk noktalı seçim düğmesi: Today'de proje, Week'te gün.
struct ChoiceChip: View {
    let name: String
    let color: Color
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle().fill(color).overlay { Circle().strokeBorder(Style.ring) }.frame(width: 10, height: 10)
                Text(name).font(.system(size: 14)).lineLimit(1).truncationMode(.middle)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(on ? Style.selected : Style.card, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
