import SwiftUI
import TokenglassCore

enum PanelTab: String, CaseIterable, Identifiable {
    case today = "Today", week = "Week", month = "Month", rhythm = "Rhythm", why = "Why"
    var id: Self { self }
}

struct Panel: View {
    var data: PanelData?
    var error: String?
    var update: String?
    var news: WhatsNew?
    var limit: LimitCard?
    @State var tab: PanelTab = .today
    /// The month selected on Month; the wide page opens on the same one.
    @State var month: Date?
    /// The pressed tools; nil means no buttons.
    var keys: Set<UsageSource>?
    var toggle: (UsageSource) -> Void = { _ in }
    var openWindow: (PanelTab, Date?) -> Void = { _, _ in }
    var openResume: () -> Void = {}
    var openSettings: () -> Void = {}
    var chooseFolder: () -> Void = {}
    var installUpdate: () -> Void = {}
    var closeNews: () -> Void = {}
    var calibrate: (Int, LimitEvent) -> Void = { _, _ in }
    var dismissLimit: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var direction: CGFloat = 0
    @Namespace private var pill

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let keys { SourceKeys(on: keys, toggle: toggle).padding(EdgeInsets(top: 0, leading: 3, bottom: 10, trailing: 3)) }
            if data?.firstRun == nil { tabs }
            if let limit { LimitCardView(card: limit, calibrate: calibrate, dismiss: dismissLimit).padding(.top, 12) }
            // Never both at once: while there is a new version, news about the old one waits.
            if let update {
                UpdateStrip(version: update, install: installUpdate).padding(.top, data?.firstRun == nil ? 12 : 0)
            } else if let news, data?.firstRun == nil {
                WhatsNewStrip(news: news, close: closeNews).padding(.top, 12)
            }
            Group {
                if let first = data?.firstRun {
                    FirstRunView(state: first)
                } else if let data {
                    Group {
                        switch tab {
                        case .today: TodayPanel(r: data.today, openResume: openResume)
                        case .week: WeekPanel(r: data.week, recap: data.recap, answer: data.race.weekAnswer)
                        case .month: MonthPanel(r: data.month, selected: $month)
                        case .rhythm: RhythmPanel(r: data.rhythm, windows: data.hasClaude, codex: data.codexLimit)
                        case .why: WhyPanel(r: data.why)
                        }
                    }
                    .modifier(SlideIn(from: direction, enabled: !reduceMotion))
                    .id(tab)
                } else if error == nil {
                    ProgressView("Reading your logs…\nThe first time takes a few seconds.").multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 120)
                }
            }
            .padding(EdgeInsets(top: 18, leading: 8, bottom: 12, trailing: 8))
            if let error {
                Text(error).font(.system(size: 12)).foregroundStyle(Style.warning).padding([.horizontal, .bottom], 8)
            }
            Divider()
            if data != nil, data?.firstRun == nil {
                let label = tab.openLabel
                let profile = tab == .rhythm ? data?.rhythmPage.profile : nil
                wide(profile.map { "Your profile: \($0.rawValue)" } ?? label) { openWindow(tab, month) }
                    .accessibilityLabel(profile.map { "Your profile: \($0.rawValue), \(label.lowercased())" } ?? label)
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
                .foregroundStyle(Style.gear)
                .padding(.vertical, -4)
                .padding(.leading, -7)
                .accessibilityLabel("Settings")
                .help("Settings")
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
        .background {
            switch ThemeState.shared.theme {
            case .standard: Style.ground.opacity(0.86)
            case .neonCoast: NeonScene.panel
            }
        }
        .overlay {
            if let neon = Style.neon {
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(neon.opacity(0.45)).allowsHitTesting(false)
            }
        }
        .tipLayer()
        .environment(\.colorScheme, .dark)
    }

    private func wide(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).foregroundStyle(Style.link).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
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
                        RoundedRectangle(cornerRadius: 8).fill(Style.pill).matchedGeometryEffect(id: "pill", in: pill)
                    }
                }
                .accessibilityAddTraits(t == tab ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(height: 44)
        .background(Style.tile, in: .rect(cornerRadius: 10))
        // Only the pill is animated: an animated height would drift from the window's and the titles would slide.
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.2), value: tab)
        .geometryGroup()
    }

    private func select(_ t: PanelTab) {
        let all = PanelTab.allCases
        direction = all.firstIndex(of: t)! < all.firstIndex(of: tab)! ? -28 : 28
        tab = t
    }
}

/// How a tab's content comes in. Only opacity and offset; the layout isn't touched.
private struct SlideIn: ViewModifier {
    let from: CGFloat
    let enabled: Bool
    @State private var shown: Bool

    init(from: CGFloat, enabled: Bool) {
        self.from = from
        self.enabled = enabled
        // Shown at once on first open (from == 0) and with reduced motion.
        _shown = State(initialValue: !enabled || from == 0)
    }

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(x: shown ? 0 : from)
            .onAppear { withAnimation(.smooth(duration: 0.3)) { shown = true } }
    }
}

/// Tokens and cost at the top of the Today, Week and Month panels.
struct PanelTotal: View {
    let summary: Summary

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("\(Text(Format.tokens(summary.tokens.total)).font(.system(size: 42, weight: .semibold)))\(Text(" tokens").font(.system(size: 18, weight: .semibold)))")
                .foregroundStyle(Style.hero)
            Spacer(minLength: 12)
            Text("≈ " + Format.dollars(summary.cost)).font(.system(size: 24, weight: .semibold)).foregroundStyle(Style.soft)
        }
        .infoMark(.cost)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .contentTransition(.numericText())
    }
}
