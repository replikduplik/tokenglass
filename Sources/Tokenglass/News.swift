import SwiftUI
import TokenglassCore

/// At the top of the panel when a new version is found; no window opens by itself.
struct UpdateStrip: View {
    let version: String
    let install: () -> Void

    var body: some View {
        Button(action: install) {
            HStack(spacing: 8) {
                Circle().fill(Style.accent).frame(width: 8, height: 8)
                Text("Tokenglass \(version) is available").font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer(minLength: 8)
                Text("Update").font(.system(size: 13, weight: .semibold)).foregroundStyle(Style.link)
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(Style.card, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// After an update, until it is closed.
struct WhatsNewStrip: View {
    let news: WhatsNew
    let close: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Text("Updated to \(news.version)").font(.system(size: 13, weight: .medium)).lineLimit(1)
            Spacer(minLength: 8)
            Button { NSWorkspace.shared.open(news.url) } label: {
                Text("Release notes").font(.system(size: 13)).frame(height: 40).contentShape(.rect)
            }
            .foregroundStyle(Style.link)
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 36, height: 40).contentShape(.rect)
            }
            .foregroundStyle(Style.soft)
            .accessibilityLabel("Dismiss")
        }
        .buttonStyle(.plain)
        .padding(.leading, 14)
        .background(Style.card, in: .rect(cornerRadius: 12))
    }
}
