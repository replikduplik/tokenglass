import AppKit
import SwiftUI
import TokenglassCore

/// The open page. The window opens on the page of the panel's tab.
@MainActor @Observable
final class BigWindowState {
    var page: PanelTab = .today
    let wheel = WheelState()
    let month = MonthState()
    /// Choices made on the pages; a page's view goes away when you leave it, its choice stays here.
    var project: String?
    var day: (week: Date, day: Int)?
    var session: String?
    /// View of the Sessions page.
    var sessionsView: SessionsView = .expensive
    /// The Today page shows all of yesterday.
    var wholeDay = false
}

enum SessionsView { case expensive, resume, addons }

extension PanelTab {
    /// Title of the panel's button that opens the big page.
    var openLabel: String {
        switch self {
        case .today: "See the difference"
        case .week: "See the race"
        case .month: "See the days"
        case .rhythm: "See the hours"
        case .why: "See the sessions"
        }
    }
}

/// Shell of the big window.
struct BigWindowView: View {
    var data: PanelData?
    var error: String?
    var animated = true
    @Bindable var state: BigWindowState
    var keys: Set<UsageSource>?
    var toggle: (UsageSource) -> Void = { _ in }
    var backToPanel: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let data {
                    switch state.page {
                    case .week: RacePage(r: data.race, wheel: state.wheel, interactive: animated, selected: $state.day)
                    case .month: MonthPage(r: data.month, state: state.month, icons: data.sources.count > 1, interactive: animated)
                    case .rhythm: RhythmPage(r: data.rhythmPage)
                    case .why: SessionsPage(r: data.whyPage, resume: data.today.resume, selected: $state.session, addons: data.hasClaude ? data.addons : nil, icons: data.sources.count > 1, view: $state.sessionsView, interactive: animated)
                    case .today: GlassPage(r: state.wholeDay ? data.glassWhole : data.glass, wholeDay: $state.wholeDay, selected: $state.project, animated: animated)
                    }
                } else {
                    Text(error ?? "Reading logs…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: 880, height: 564, alignment: .topLeading)
            .padding(.top, 36)
            HStack(spacing: 16) {
                if let keys { SourceKeys(on: keys, bar: true, toggle: toggle).fixedSize() }
                HStack(spacing: 6) {
                    ForEach(PanelTab.allCases) { p in
                        Button { state.page = p } label: {
                            Text(p.rawValue).font(.system(size: 15)).padding(.horizontal, 20).frame(height: 44)
                                .background(p == state.page ? Style.selected : Style.card, in: .capsule)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(p == state.page ? .isSelected : [])
                    }
                }
                if let error, data != nil { Text(error).foregroundStyle(Style.warning) }
                Spacer()
                Text("$ = est. API cost").foregroundStyle(Style.soft)
                Button("Back to panel", action: backToPanel)
                    .buttonStyle(.plain).font(.system(size: 15)).foregroundStyle(Style.link)
                    .frame(height: 44).contentShape(.rect)
            }
            .font(.system(size: 13))
            .frame(width: 880, height: 80)
        }
        .frame(width: BigWindow.size.width, height: BigWindow.size.height)
        .monospacedDigit()
        .foregroundStyle(Style.text)
        .background {
            switch ThemeState.shared.theme {
            case .standard: Style.window
            case .neonCoast: NeonScene.window
            }
        }
        .tipLayer()
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }
}

private struct BigRoot: View {
    let model: PanelModel
    let surface: Surface
    let state: BigWindowState
    let backToPanel: () -> Void
    var body: some View {
        let now = surface.current(model)
        BigWindowView(data: now.data, error: now.error, state: state, keys: model.keys, toggle: model.toggle, backToPanel: backToPanel)
    }
}

final class BigWindow: NSWindow {
    private let state: BigWindowState
    private let surface = Surface()
    static let size = CGSize(width: 960, height: 680)

    init(model: PanelModel, state: BigWindowState, backToPanel: @escaping () -> Void) {
        self.state = state
        super.init(contentRect: NSRect(origin: .zero, size: Self.size),
                   styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        title = "Tokenglass"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        appearance = NSAppearance(named: .darkAqua)
        followTheme()
        let host = NSHostingView(rootView: BigRoot(model: model, surface: surface, state: state, backToPanel: backToPanel))
        host.sizingOptions = []
        contentView = host
        center()
        NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged), name: NSWindow.didChangeOcclusionStateNotification, object: self)
    }

    /// Current data is drawn before the window appears.
    func open() {
        surface.show()
        contentView?.layoutSubtreeIfNeeded()
        makeKeyAndOrderFront(nil)
    }

    override func close() {
        super.close()
        surface.hide()
    }

    /// Minimized, on another desktop or fully covered.
    @objc private func occlusionChanged() {
        if occlusionState.contains(.visible) { surface.show() } else { surface.hide() }
    }

    private func followTheme() {
        withObservationTracking {
            backgroundColor = NSColor(Style.window)
        } onChange: { [weak self] in
            Task { @MainActor in self?.followTheme() }
        }
    }

    /// The app has no menu bar; the usual shortcuts are handled here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            switch event.charactersIgnoringModifiers {
            case "w": close(); return true
            case "m": miniaturize(nil); return true
            case "q": NSApp.terminate(nil); return true
            default: break
            }
        }
        if state.page == .week || state.page == .month, event.type == .keyDown,
           event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            switch event.specialKey {
            case .leftArrow: step(-1); return true
            case .rightArrow: step(1); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    private func step(_ n: Int) {
        (state.page == .week ? state.wheel : state.month.wheel).step(n)
    }
}
