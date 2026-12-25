import Foundation

public struct AddonLoad: Equatable, Sendable {
    public var chat: String
    /// `mcp:<server>`, `plugin:<name>`, `skill:<name>`.
    public var name: String
    public var tokens: Int
    public var items: Int

    public init(chat: String, name: String, tokens: Int, items: Int) {
        self.chat = chat
        self.name = name
        self.tokens = tokens
        self.items = items
    }
}

public enum Addon {
    /// `design:review` → `plugin:design`; a skill without a prefix keeps its own name.
    public static func skillKey(_ skill: String) -> String {
        if let i = skill.firstIndex(of: ":"), i > skill.startIndex { return "plugin:" + skill[..<i] }
        return "skill:" + skill
    }
}

/// What the user installed; everything else comes from the Claude app or the account.
public struct AddonConfig: Sendable {
    public struct Plugin: Sendable, Equatable {
        /// Empty = all projects (user scope).
        public var projects: Set<String>
        /// What works without leaving a trace of calls: "hook", "LSP".
        public var background: String?
        public init(projects: Set<String> = [], background: String? = nil) {
            self.projects = projects
            self.background = background
        }
    }

    public var userMCPs: Set<String> = []
    /// The project entries in `~/.claude.json`: their own servers and the approved ones from `.mcp.json`.
    public var projectMCPs: [String: Set<String>] = [:]
    public var userSkills: Set<String> = []
    /// Name (without `@marketplace`) → installation.
    public var plugins: [String: Plugin] = [:]

    public init(userMCPs: Set<String> = [], projectMCPs: [String: Set<String>] = [:], userSkills: Set<String> = [],
                plugins: [String: Plugin] = [:]) {
        self.userMCPs = userMCPs
        self.projectMCPs = projectMCPs
        self.userSkills = userSkills
        self.plugins = plugins
    }

    /// Only reads, and only `~/.claude.json` and `~/.claude`: it stays out of project folders (Desktop, Documents),
    /// so that macOS doesn't ask for permission. If a file is missing or its format changed, that part stays empty.
    // shortcut: a project's own `.claude/skills` and unapproved (enableAllProjectMcpServers) `.mcp.json` servers count as the app's.
    public static func read(projects: Set<String>, home custom: URL? = nil) -> AddonConfig {
        let fm = FileManager.default
        let home = custom ?? fm.homeDirectoryForCurrentUser
        // A given home is read as is: the variable points at the user's real folder.
        let moved = custom == nil ? ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] : nil
        let claude = moved.map { URL(filePath: $0) } ?? home.appending(path: ".claude")
        func json(_ url: URL) -> [String: Any]? {
            (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        }
        func dirs(_ url: URL) -> Set<String> { Set((try? fm.contentsOfDirectory(atPath: url.path(percentEncoded: false))) ?? []) }
        var c = AddonConfig()
        let main = json(home.appending(path: ".claude.json"))
        func servers(_ o: [String: Any]?) -> Set<String> { Set((o?["mcpServers"] as? [String: Any] ?? [:]).keys) }
        c.userMCPs = servers(main)
        c.userSkills = dirs(claude.appending(path: "skills"))
        let known = main?["projects"] as? [String: [String: Any]] ?? [:]
        for p in projects {
            c.projectMCPs[p] = servers(known[p]).union(known[p]?["enabledMcpjsonServers"] as? [String] ?? [])
        }
        let installed = json(claude.appending(path: "plugins/installed_plugins.json"))?["plugins"] as? [String: [[String: Any]]] ?? [:]
        for (id, entries) in installed {
            let name = String(id.split(separator: "@").first ?? "")
            guard !name.isEmpty else { continue }
            var plugin = c.plugins[name] ?? Plugin()
            var user = false
            for e in entries {
                if e["scope"] as? String == "user" { user = true } else if let p = e["projectPath"] as? String { plugin.projects.insert(p) }
                guard plugin.background == nil, let dir = e["installPath"] as? String else { continue }
                let root = URL(filePath: dir)
                if fm.fileExists(atPath: root.appending(path: "hooks").path(percentEncoded: false)) { plugin.background = "hook" }
                else if json(root.appending(path: ".claude-plugin/plugin.json"))?["lspServers"] != nil { plugin.background = "LSP" }
            }
            if user { plugin.projects = [] }
            c.plugins[name] = plugin
        }
        return c
    }
}

/// The Add-ons view of the Sessions page in the big window: fixed extras sent with every step, this week.
public struct AddonsReport: Sendable {
    public enum Status: Equatable, Sendable { case used(Int, of: Int), never(Int), background }

    public struct Item: Identifiable, Equatable, Sendable {
        public var name: String
        public var kind: String
        /// Average per session that loaded it; nil for an add-on that leaves no trace.
        public var tokens: Int?
        public var status: Status
        /// Estimated cost of carrying it: its size × the model's cache-read price at every main step.
        public var cost: Double
        public var id: String { name }
    }

    public struct Project: Identifiable, Equatable, Sendable {
        public var name: String
        public var items: [Item]
        public var id: String { name }
    }

    public var app: [Item] = []
    public var user: [Item] = []
    public var projects: [Project] = []

    public var total: Double { (app + user + projects.flatMap(\.items)).reduce(0) { $0 + $1.cost } }
    public var neverCalled: Int {
        (app + user + projects.flatMap(\.items)).count { if case .never = $0.status { true } else { false } }
    }
    public var isEmpty: Bool { app.isEmpty && user.isEmpty && projects.isEmpty }

    public var headline: String {
        isEmpty ? "No add-ons loaded this week" : "Add-ons cost \(Format.dollars(total)) this week just by being loaded"
    }

    public var subtitle: String {
        let n = neverCalled
        return "Every step rereads their tool lists." + (n == 0 ? "" : n == 1 ? " One was never called." : " \(n) were never called.")
    }

    public static let info = """
        Tool definitions, skill lists and MCP instructions go with every step. Their size comes from the logs (about 4 characters a token), and the cost is that size at each step's cache-read price, this week. Claude Code's own tools and text added by hooks are not counted.
        """

    private enum Group: Hashable { case app, user, project(String) }
    private struct Acc { var chats: [String: Int] = [:], items = 0, used: Set<String> = [], cost = 0.0 }

    public init(messages: [Message], loads: [AddonLoad], uses: [String: Set<String>], tools: [ToolCall], config: AddonConfig,
                now: Date, calendar: Calendar = .current, prices: PriceTable = .builtin) {
        let start = calendar.adding(days: 7, to: WeekReport.start(for: now, calendar: calendar))
        var project: [String: String] = [:], read: [String: Double] = [:]
        for m in messages where m.time >= start && m.time <= now && !m.isSubagent && !m.isExtra {
            if project[m.chatID] == nil, let p = m.project { project[m.chatID] = p }
            read[m.chatID, default: 0] += (prices.price(for: m)?.cacheRead ?? 0) / 1e6
        }
        var used = uses.filter { read[$0.key] != nil }
        for t in tools where read[t.chatID] != nil {
            if let s = ToolName.server(t.name) { used[t.chatID, default: []].insert("mcp:" + s) }
        }

        // The app's skills as one item: they can't be removed one by one.
        let skillList = "Skill list"
        var acc: [Group: [String: Acc]] = [:]
        for l in loads {
            guard let rate = read[l.chat] else { continue }
            let p = project[l.chat] ?? ""
            let (group, name) = Self.place(l.name, project: p, config: config)
            var a = acc[group, default: [:]][name] ?? Acc()
            a.chats[l.chat, default: 0] += l.tokens
            if name != skillList { a.items = max(a.items, l.items) }
            if used[l.chat]?.contains(l.name) == true { a.used.insert(l.chat) }
            a.cost += Double(l.tokens) * rate
            acc[group, default: [:]][name] = a
        }
        // The skill list's count: the largest number of skills in a session.
        var listCount: [String: Int] = [:]
        for l in loads where read[l.chat] != nil && Self.place(l.name, project: project[l.chat] ?? "", config: config).1 == skillList {
            listCount[l.chat, default: 0] += l.items
        }
        if acc[.app]?[skillList] != nil { acc[.app]![skillList]!.items = listCount.values.max() ?? 0 }

        // Installed but without a trace in the logs (LSP): if that project had a session this week.
        for (name, plugin) in config.plugins where plugin.background != nil {
            for p in plugin.projects {
                let chats = project.filter { $0.value == p }.map(\.key)
                guard !chats.isEmpty, acc[.project(p)]?["plugin:" + name] == nil else { continue }
                acc[.project(p), default: [:]]["plugin:" + name] = Acc(chats: Dictionary(uniqueKeysWithValues: chats.map { ($0, 0) }))
            }
        }

        func items(_ g: Group) -> [Item] {
            (acc[g] ?? [:]).map { key, a in
                let plugin = key.hasPrefix("plugin:") ? config.plugins[String(key.dropFirst(7))] : nil
                let total = a.chats.values.reduce(0, +)
                let status: Status = !a.used.isEmpty ? .used(a.used.count, of: a.chats.count)
                    : plugin?.background != nil ? .background : .never(a.chats.count)
                return Item(name: Self.display(key), kind: Self.kind(key, items: a.items, plugin: plugin),
                            tokens: total > 0 ? total / a.chats.count : nil, status: status, cost: a.cost)
            }
            .sorted { ($1.cost, $1.tokens ?? 0, $0.name) < ($0.cost, $0.tokens ?? 0, $1.name) }
        }
        app = items(.app)
        user = items(.user)
        let chatsIn = Dictionary(grouping: project.keys) { project[$0]! }
        projects = acc.keys.compactMap { if case .project(let p) = $0 { p } else { nil } }
            .sorted { (chatsIn[$1]?.count ?? 0, $0) < (chatsIn[$0]?.count ?? 0, $1) }
            .map { Project(name: ProjectName.display($0), items: items(.project($0))) }
    }

    private static func place(_ key: String, project: String, config: AddonConfig) -> (Group, String) {
        let name = key.drop(while: { $0 != ":" }).dropFirst()
        switch key.prefix(while: { $0 != ":" }) {
        case "mcp":
            // If it isn't in the settings, the app or the account brought it (computer-use, plugin tools).
            let s = String(name)
            if config.userMCPs.contains(s) { return (.user, key) }
            if config.projectMCPs[project]?.contains(s) == true { return (.project(project), key) }
            if let p = config.plugins[s] { return (p.projects.isEmpty ? .user : .project(project), key) }
            return (.app, key)
        case "plugin":
            guard let p = config.plugins[String(name)] else { return (.app, "Skill list") }
            return (p.projects.isEmpty ? .user : .project(project), key)
        default:
            return config.userSkills.contains(String(name)) ? (.user, key) : (.app, "Skill list")
        }
    }

    private static func display(_ key: String) -> String {
        guard let i = key.firstIndex(of: ":") else { return key }
        let name = String(key[key.index(after: i)...])
        return UUID(uuidString: name) == nil ? name : "Connector"
    }

    private static func kind(_ key: String, items: Int, plugin: AddonConfig.Plugin?) -> String {
        if key == "Skill list" { return Format.count(items, "skill") }
        if key.hasPrefix("mcp:") { return "MCP" }
        if key.hasPrefix("skill:") { return "Skill" }
        if let b = plugin?.background { return "Plugin · \(b)" }
        return items > 0 ? "Plugin · \(Format.count(items, "skill"))" : "Plugin"
    }
}
