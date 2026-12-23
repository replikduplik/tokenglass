import SwiftUI
import TokenglassCore

@main
enum Main {
    /// `--snapshot dosya.png [ISO an] [sekme] [--pencere] [--hafta konum] [--ay kaç ay geri] [--gun ayın günü] [--guncelleme sürüm] [--yenilik sürüm] [--tema neonCoast] [--devam | --eklenti] [--tum-gun] [--kaynak claude|codex] [--limit invite | low:3 | %1 doları]`: paneli gerçek veriyle görüntüye çizip çıkar (geliştirme kontrolü).
    /// `main` senkron kalmalı: async olursa ana kuyruk NSApplication.run() boyunca kilitli kalır.
    @MainActor static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let at = i + 2 < args.count ? try? Date(args[i + 2], strategy: .iso8601) : nil
            let tab = i + 3 < args.count ? PanelTab(rawValue: args[i + 3]) : nil
            Task { await snapshot(to: args[i + 1], at: at, tab: tab ?? .today) }
            NSApplication.shared.setActivationPolicy(.prohibited)
            NSApplication.shared.run() // dispatchMain SwiftUI çizimini kilitler
        }
        let delegate = StatusController()
        NSApplication.shared.delegate = delegate // zayıf tutulur; run() dönene kadar burada yaşar
        NSApplication.shared.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }

    @MainActor private static func snapshot(to path: String, at: Date?, tab: PanelTab) async {
        // Görüntü, kayıtlı seçimden bağımsız: aksi istenmedikçe varsayılan tema.
        let flag = CommandLine.arguments.firstIndex(of: "--tema").map { CommandLine.arguments.dropFirst($0 + 1).first ?? "" }
        ThemeState.shared.theme = flag.flatMap(AppTheme.init) ?? .standard
        // --kaynak claude | codex; yoksa ikisi.
        let source = CommandLine.arguments.firstIndex(of: "--kaynak").flatMap { CommandLine.arguments.dropFirst($0 + 1).first }.flatMap(UsageSource.init)
        let model = PanelModel(picked: source.map { [$0] } ?? Set(UsageSource.allCases))
        await model.refresh(at: at)
        let big = CommandLine.arguments.contains("--pencere")
        let state = BigWindowState()
        state.page = tab
        state.wholeDay = CommandLine.arguments.contains("--tum-gun")
        state.sessionsView = CommandLine.arguments.contains("--devam") ? .resume : CommandLine.arguments.contains("--eklenti") ? .addons : .expensive
        let args = CommandLine.arguments
        if let race = model.data?.race {
            state.wheel.sync(race.weeks.map(\.start))
            // 0 = ilk kayıtlı hafta; kesirli konum geçişin ara hâlini çizer.
            if let i = args.firstIndex(of: "--hafta"), i + 1 < args.count, let p = Double(args[i + 1]) { state.wheel.jump(to: p) }
        }
        let back = args.firstIndex(of: "--ay").flatMap { $0 + 1 < args.count ? Int(args[$0 + 1]) : nil } ?? 0
        let month = model.data.flatMap { $0.month.months.dropLast(max(0, back)).last?.start }
        if let months = model.data?.month.months { state.month.sync(months.map(\.start)) }
        state.month.show(month)
        if let i = args.firstIndex(of: "--gun"), i + 1 < args.count, let month { state.month.pick(Int(args[i + 1]), in: month) }
        let update = args.firstIndex(of: "--guncelleme").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        let news = args.firstIndex(of: "--yenilik").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }.flatMap {
            WhatsNew(version: $0, seen: nil, hadStore: true)
        }
        // --limit invite | low:3 | 0.375 (%1'in doları; uyarı gerçek veriden)
        let limit: LimitCard? = args.firstIndex(of: "--limit").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }.flatMap { v in
            if v == "invite" { return .invite }
            if v.hasPrefix("low:") { return Int(v.dropFirst(4)).map(LimitCard.low) }
            guard let f = model.data?.limit, let per = Double(v), let c = LimitCalibration(percent: 50, windowCost: per * 50, at: f.now) else { return nil }
            return f.warning(c).map(LimitCard.warning)
        }
        let renderer = ImageRenderer(content: big ? AnyView(BigWindowView(data: model.data, error: model.error, animated: false, state: state, keys: model.keys)) : AnyView(Panel(data: model.data, error: model.error, update: update, news: news, limit: limit, tab: tab, month: month, keys: model.keys)
            .background(Color(red: 0.114, green: 0.2, blue: 0.278))))
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
              (try? png.write(to: URL(filePath: path))) != nil
        else { exit(1) }
        print(model.menuTitle)
        exit(0)
    }
}
