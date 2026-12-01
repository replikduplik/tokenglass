import SwiftUI
import TokenglassCore

/// Makine payları: birden çok makinede kullanım varsa Bugün ve Hafta sekmelerinde.
struct MachineRows: View {
    let parts: [MachinePart]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(parts) { p in
                HStack(spacing: 8) {
                    Image(systemName: p.tag.isEmpty ? "laptopcomputer" : "desktopcomputer")
                        .font(.system(size: 12)).foregroundStyle(Style.soft).frame(width: 18)
                    Text(p.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 12)
                    Text("\(Format.tokens(p.summary.tokens.total)) · \(Format.dollars(p.summary.cost))").fixedSize()
                }
                .font(.system(size: 13))
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Style.tile, in: .rect(cornerRadius: 10))
    }
}
