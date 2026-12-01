import AppKit
import ServiceManagement
import TokenglassCore

/// Panelin altındaki dişlinin menüsü ve klasör seçimi.
@MainActor
enum SettingsMenu {
    static func make(updater: Updater?, display: MenuDisplay) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let login = NSMenuItem(title: "Open at Login", action: #selector(StatusController.toggleLogin), keyEquivalent: "")
        login.state = switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .mixed
        default: .off
        }
        menu.addItem(login)
        let theme = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        theme.submenu = NSMenu()
        for t in AppTheme.allCases {
            let choice = NSMenuItem(title: t.title, action: #selector(StatusController.selectTheme(_:)), keyEquivalent: "")
            choice.representedObject = t.rawValue
            choice.state = t == ThemeState.shared.theme ? .on : .off
            theme.submenu?.addItem(choice)
        }
        menu.addItem(theme)
        let bar = NSMenuItem(title: "Menu Bar", action: nil, keyEquivalent: "")
        bar.submenu = NSMenu()
        for option in MenuDisplay.allCases {
            let choice = NSMenuItem(title: option.title, action: #selector(StatusController.selectMenuDisplay(_:)), keyEquivalent: "")
            choice.representedObject = option.rawValue
            choice.state = option == display ? .on : .off
            bar.submenu?.addItem(choice)
        }
        menu.addItem(bar)
        menu.addItem(.separator())
        if let updater {
            let check = NSMenuItem(title: "Check for Updates…", action: #selector(StatusController.checkForUpdates), keyEquivalent: "")
            check.isEnabled = updater.canCheck
            menu.addItem(check)
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let about = NSMenuItem(title: "Version \(version)", action: nil, keyEquivalent: "")
        about.isEnabled = false
        menu.addItem(about)
        return menu
    }

    static func alert(_ title: String, _ detail: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }

    /// Vazgeçilirse ya da klasörde log yoksa nil.
    static func chooseRoot() -> URL? {
        NSApp.activate()
        let open = NSOpenPanel()
        open.canChooseDirectories = true
        open.canChooseFiles = false
        open.showsHiddenFiles = true
        open.message = "Choose the folder Claude Code keeps its logs in."
        guard open.runModal() == .OK, let url = open.url else { return nil }
        if let root = LogFolder.root(in: url) { return root }
        alert("No Claude Code logs in this folder", "Choose the folder set as CLAUDE_CONFIG_DIR. It contains a “projects” folder.")
        return nil
    }
}

extension StatusController {
    func showSettings() {
        let menu = SettingsMenu.make(updater: updater, display: model.menuDisplay)
        for item in menu.items + menu.items.flatMap({ $0.submenu?.items ?? [] }) where item.action != nil { item.target = self }
        guard let view = panel.contentView else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 13, y: 8), in: view)
    }

    /// Panel her pencerenin üstünde durur; açık kalırsa güncelleme penceresini örter.
    @objc func checkForUpdates() {
        close()
        updater?.check()
    }

    @objc func selectTheme(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let theme = AppTheme(rawValue: raw) else { return }
        ThemeState.shared.select(theme)
    }

    @objc func selectMenuDisplay(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let display = MenuDisplay(rawValue: raw) else { return }
        model.menuDisplay = display
    }

    @objc func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            close()
            SettingsMenu.alert("Couldn't change Open at Login", error.localizedDescription)
        }
    }

    func chooseFolder() {
        close()
        guard let root = SettingsMenu.chooseRoot() else { return }
        Task {
            await model.use(extraRoot: root)
            if !panel.isVisible { open() }
        }
    }
}
