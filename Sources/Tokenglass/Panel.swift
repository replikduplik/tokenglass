import SwiftUI
import TokenglassCore

enum Style {
    static let text = Color(red: 0.953, green: 0.965, blue: 0.976)   // #f3f6f9
    static let soft = Color(red: 0.81, green: 0.847, blue: 0.882)    // #cfd8e1
    static let accent = Color(red: 0.427, green: 0.694, blue: 0.969) // #6db1f7
    static let muted = Color(red: 0.486, green: 0.529, blue: 0.576)  // #7c8793
    static let card = Color(hex: 0x1E3142)
    static let selected = Color(hex: 0x33658F)
    static let ground = Color(red: 0.086, green: 0.118, blue: 0.153) // #161e27
}

enum PanelTab: String, CaseIterable, Identifiable {
    case today = "Today", week = "Week", rhythm = "Rhythm", why = "Why"
    var id: Self { self }
}

struct Panel: View {
    var data: PanelData?
    var error: String?
    var update: String?
    @State var tab: PanelTab = .today
    var openWindow: (PanelTab) -> Void = { _ in }
    var openSettings: () -> Void = {}
    var chooseFolder: () -> Void = {}
    var installUpdate: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var direction: CGFloat = 0
    @Namespace private var pill

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if data?.firstRun == nil { tabs }
            Group {
                if let first = data?.firstRun {
                    FirstRunView(state: first)
                } else if let data {
                    Group {
                        switch tab {
                        case .today: TodayPanel(r: data.today)
                        case .week: WeekPanel(r: data.week, recap: data.recap, answer: data.race.weekAnswer)
                        case .rhythm: RhythmPanel(r: data.rhythm)
                        case .why: WhyPanel(r: data.why)
                        }
                    }
                    .modifier(SlideIn(from: direction, enabled: !reduceMotion))
                    .id(tab)
                } else if error == nil {
                    ProgressView("Reading your Claude Code logs…\nThe first time takes a few seconds.").multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 120)
                }
            }
            .padding(EdgeInsets(top: 18, leading: 8, bottom: 12, trailing: 8))
            if let error {
                Text(error).font(.system(size: 12)).foregroundStyle(.orange).padding([.horizontal, .bottom], 8)
            }
            Divider()
            // Yalnızca büyük sayfası hazır olan sekmede.
            if let label = tab.openLabel, data != nil, data?.firstRun == nil {
                wide(label) { openWindow(tab) }
                Divider()
            } else if data?.firstRun != nil {
                wide("Choose Folder…", action: chooseFolder)
                Divider()
            }
            HStack {
                Button(action: openSettings) {
                    Image(systemName: "gearshape").font(.system(size: 14)).frame(width: 28, height: 24).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Style.soft)
                .padding(.vertical, -4)
                .padding(.leading, -7)
                .accessibilityLabel("Settings")
                .help("Settings")
                if let update {
                    Button("Update to \(update)", action: installUpdate)
                        .buttonStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: 0xA9D0FB))
                        .lineLimit(1)
                        .padding(.leading, -3)
                }
                Spacer()
                Button("Quit Tokenglass") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Style.soft)
                    .keyboardShortcut("q")
            }
            .padding(EdgeInsets(top: 10, leading: 8, bottom: 0, trailing: 8))
        }
        .padding(12)
        .frame(width: 360)
        .font(.system(size: 14))
        .monospacedDigit()
        .foregroundStyle(Style.text)
        .background(Style.ground.opacity(0.86))
        .environment(\.colorScheme, .dark)
    }

    private func wide(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).foregroundStyle(Color(hex: 0xA9D0FB)).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(PanelTab.allCases) { t in
                Button { select(t) } label: {
                    Text(t.rawValue).font(.system(size: 13)).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .background {
                    if t == tab {
                        RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.2)).matchedGeometryEffect(id: "pill", in: pill)
                    }
                }
                .accessibilityAddTraits(t == tab ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(height: 44)
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 10))
        // Animasyon yalnızca hapta: boy da animasyonlanırsa pencereyle ayrışır ve başlıklar kayar.
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.2), value: tab)
        .geometryGroup()
    }

    private func select(_ t: PanelTab) {
        let all = PanelTab.allCases
        direction = all.firstIndex(of: t)! < all.firstIndex(of: tab)! ? -28 : 28
        tab = t
    }
}

extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Sekme içeriğinin girişi. Yalnızca saydamlık ve kayma; yerleşime dokunmaz.
private struct SlideIn: ViewModifier {
    let from: CGFloat
    let enabled: Bool
    @State private var shown: Bool

    init(from: CGFloat, enabled: Bool) {
        self.from = from
        self.enabled = enabled
        // İlk açılışta (from == 0) ve hareket azaltmada doğrudan görünür.
        _shown = State(initialValue: !enabled || from == 0)
    }

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(x: shown ? 0 : from)
            .onAppear { withAnimation(.smooth(duration: 0.3)) { shown = true } }
    }
}
