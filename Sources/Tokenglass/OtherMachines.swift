import AppKit
import Observation
import TokenglassCore

/// The computers read over SSH: their list, and a loop apart from the local scan, so a slow or sleeping one holds nothing up.
@MainActor @Observable
final class OtherMachines {
    enum State: Equatable {
        case reading
        case done(Date)
        case failed(RemoteFailure)
    }

    private(set) var list = OtherMachine.load(from: .standard)
    private var states: [String: State] = [:]
    /// Reads in progress. One that is no longer here was stopped, and its result doesn't count.
    private var running: [String: StopFlag] = [:]
    /// Last time all of a computer's new lines were read.
    private var lastRead: [String: Date] = [:]
    /// Failures in a row and the last try: an unreachable computer is tried less often.
    private var tries: [String: (failures: Int, at: Date)] = [:]
    private var loop: Task<Void, Never>?
    private let reader: Reader
    /// New usage arrived; true if it's a computer's whole history.
    @ObservationIgnored var arrived: (_ first: Bool) async -> Void = { _ in }

    init(reader: Reader) { self.reader = reader }

    static let interval: TimeInterval = 60

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.readDue()
                try? await Task.sleep(for: .seconds(Self.interval), tolerance: .seconds(10))
            }
        }
    }

    private func readDue() {
        for m in list {
            // 1, 2, 4 and then every 8 minutes.
            let t = tries[m.host], wait = Self.interval * Double(1 << min(t?.failures ?? 0, 3))
            if let t, t.failures > 0, Date.now.timeIntervalSince(t.at) < wait - 15 { continue }
            read(m)
        }
    }

    func read(_ m: OtherMachine) {
        guard running[m.host] == nil else { return }
        let stop = StopFlag()
        running[m.host] = stop
        states[m.host] = .reading
        Task {
            var state: State
            do {
                let store = try await reader.store()
                let r = try await background { try RemoteScanner(machine: m, store: store, stop: stop).scan() }
                guard running[m.host] === stop else { return }
                state = .done(.now)
                await finished(m, r)
            } catch {
                state = .failed(error as? RemoteFailure ?? .other(error.localizedDescription))
            }
            guard running[m.host] === stop else { return }
            running[m.host] = nil
            states[m.host] = state
            if case .done(let at) = state {
                lastRead[m.host] = at
                tries[m.host] = nil
            } else {
                tries[m.host] = ((tries[m.host]?.failures ?? 0) + 1, .now)
            }
        }
    }

    private func finished(_ m: OtherMachine, _ r: ScanResult) async {
        guard let i = list.firstIndex(where: { $0.host == m.host }) else { return }
        let first = !list[i].wasRead
        if first || r.codexLimit != nil {
            list[i].wasRead = true
            // A session moved to Codex's archive is read again and can bring an older one.
            list[i].codexLimit = CodexLimit.newest([list[i].codexLimit, r.codexLimit].compactMap { $0 }, now: .now)
            save()
        }
        if first || r.changedFiles > 0 { await arrived(first) }
    }

    /// Checks the address first. Nil if the computer is on the list already.
    func add(_ host: String) async throws -> (machine: OtherMachine, files: Int, bytes: UInt64)? {
        let known = list
        let found = try await background { () -> (OtherMachine, Int, UInt64)? in
            let target = RemoteShell.target(of: host)
            if known.contains(where: { $0.host == host || (target != nil && RemoteShell.target(of: $0.host) == target) }) { return nil }
            let m = OtherMachine(host: host, name: OtherMachine.name(for: host, connections: SSHSessions.standard.connections() ?? [],
                                                                   target: RemoteShell.target))
            let c = try RemoteScanner.check(m)
            return (m, c.files, c.bytes)
        }
        guard let (m, files, bytes) = found, !list.contains(where: { $0.host == m.host }) else { return nil }
        if files > 0 {
            list.append(m)
            save()
            read(m)
        }
        return (m, files, bytes)
    }

    /// Usage already read stays.
    func remove(_ host: String) {
        list.removeAll { $0.host == host }
        running.removeValue(forKey: host)?.set()
        (states[host], lastRead[host], tries[host]) = (nil, nil, nil)
        save()
    }

    private func save() { OtherMachine.save(list, to: .standard) }

    /// The menu's second line.
    func status(_ m: OtherMachine) -> String {
        switch states[m.host] {
        case .reading where !m.wasRead: "Reading its logs for the first time…"
        case .failed(let f): f.text + (lastRead[m.host].map { " · last read \(Format.clock($0))" } ?? "")
        case .done(let at): "Last read \(Format.clock(at))"
        case .reading, nil: lastRead[m.host].map { "Last read \(Format.clock($0))" } ?? "Connecting…"
        }
    }

    /// Addresses the desktop app connects to that aren't on the list.
    func suggestions() -> [String] {
        (SSHSessions.standard.connections() ?? []).filter { c in !list.contains { $0.host == c.host || $0.name == c.name } }.map(\.host)
    }

    /// `ssh` blocks its thread; not one of Swift's few.
    private func background<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in
            DispatchQueue.global(qos: .utility).async { c.resume(with: Result(catching: work)) }
        }
    }
}

extension SettingsMenu {
    static func machines(_ others: OtherMachines) -> NSMenuItem {
        let item = NSMenuItem(title: "Other Computers", action: nil, keyEquivalent: "")
        item.submenu = NSMenu()
        item.submenu?.autoenablesItems = false
        for m in others.list {
            let row = NSMenuItem(title: m.name, action: nil, keyEquivalent: "")
            row.subtitle = others.status(m)
            row.submenu = NSMenu()
            for (title, action) in [("Read Now", #selector(StatusController.readMachine(_:))), ("Remove…", #selector(StatusController.removeMachine(_:)))] {
                let choice = NSMenuItem(title: title, action: action, keyEquivalent: "")
                choice.representedObject = m.host
                row.submenu?.addItem(choice)
            }
            item.submenu?.addItem(row)
        }
        if !others.list.isEmpty { item.submenu?.addItem(.separator()) }
        item.submenu?.addItem(NSMenuItem(title: "Add Computer…", action: #selector(StatusController.addMachine), keyEquivalent: ""))
        return item
    }

    /// The address typed or picked; nil if cancelled.
    static func askHost(_ typed: String, suggestions: [String]) -> String? {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Add a computer"
        alert.informativeText = """
            Tokenglass connects to it over SSH, reads its Claude Code and Codex logs and adds their usage to yours. Nothing is installed or changed there.

            Enter the address you use with ssh. It has to work without a password, and the computer should use the same accounts as this Mac.
            """
        let field = NSComboBox(frame: NSRect(x: 0, y: 0, width: 260, height: 26))
        field.addItems(withObjectValues: suggestions)
        field.placeholderString = "user@host"
        field.stringValue = typed.isEmpty && suggestions.count == 1 ? suggestions[0] : typed
        field.setAccessibilityLabel("Address")
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    static func confirmRemove(_ name: String) -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Stop reading \(name)?"
        alert.informativeText = "Usage already read stays in your history. New usage there is no longer added."
        alert.addButton(withTitle: "Stop Reading")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
}

extension StatusController {
    @objc func addMachine() { askMachine("") }

    private func askMachine(_ typed: String) {
        close()
        let others = model.others
        guard let input = SettingsMenu.askHost(typed, suggestions: others.suggestions()) else { return }
        guard let host = OtherMachine.host(from: input) else {
            SettingsMenu.alert("This isn't an address", "Enter it like user@host, or use a name from ~/.ssh/config. For a port or other options, set them there.")
            return askMachine(input)
        }
        Task {
            do {
                guard let found = try await others.add(host) else {
                    return SettingsMenu.alert("Already on the list", "Tokenglass already reads this computer.")
                }
                if found.files == 0 {
                    SettingsMenu.alert("No Claude Code or Codex logs there", "Tokenglass looked in ~/.claude/projects and ~/.codex on \(host).")
                } else {
                    let size = Int64(found.bytes).formatted(.byteCount(style: .file).locale(Locale(identifier: "en_US")))
                    SettingsMenu.alert("\(found.machine.name) added", "It has \(Format.count(found.files, "log file")) (\(size)). Reading them the first time can take a few minutes, and your numbers go up while it runs.")
                }
            } catch {
                let failure = error as? RemoteFailure ?? .other(error.localizedDescription)
                SettingsMenu.alert("Couldn't read \(host)", failure.advice(host: host))
                askMachine(host)
            }
        }
    }

    @objc func readMachine(_ item: NSMenuItem) {
        guard let m = model.others.list.first(where: { $0.host == item.representedObject as? String }) else { return }
        model.others.read(m)
    }

    @objc func removeMachine(_ item: NSMenuItem) {
        close()
        guard let m = model.others.list.first(where: { $0.host == item.representedObject as? String }),
              SettingsMenu.confirmRemove(m.name) else { return }
        model.others.remove(m.host)
    }
}
