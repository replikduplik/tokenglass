import Foundation

/// Data of the Today tab. "Yesterday" always means yesterday until this hour.
public struct TodayReport: Equatable, Sendable {
    public enum Pace: Equatable, Sendable { case calm, usual, busy }

    public struct Project: Equatable, Sendable, Identifiable {
        public var name: String
        public var summary: Summary
        /// Sessions with usage today; Month leaves it at 0.
        public var chats = 0
        public var id: String { name }
    }

    public var now: Date
    public var today = Summary()
    public var yesterday = Summary()
    public var costs = CostParts()
    /// By tokens, largest first, all of them.
    public var projects: [Project] = []
    /// Sessions of the last 24 hours by project name; `PanelModel` fills it in (the titles are there).
    public var heat: [String: [SessionHeat]] = [:]
    public var resume: ResumeReport?
    public var chatCount = 0
    /// Today's shares per computer; empty if there is only one.
    public var machines: [MachinePart] = []
    /// Median tokens of the previous 7 days until this hour (empty days included); nil if the record is too short.
    public var usual: Int?
    private var hour: Int

    public static let usualDays = 7
    /// No verdict before this hour: in the morning no basis predicts the end of the day.
    public static let verdictHour = 15

    /// `messages` at least from the start of the day 7 days ago; the rest is filtered out. `first`: time of the first recorded message.
    public init(messages: [Message], first: Date?, now: Date, calendar: Calendar = .current, prices: PriceTable = .builtin) {
        self.now = now
        hour = calendar.component(.hour, from: now)
        let start = calendar.startOfDay(for: now)
        // The calendar instead of subtracting 24 hours: the same time on the clock even when the clocks change.
        let yesterdayNow = calendar.adding(days: -1, to: now)
        let yesterdayStart = calendar.startOfDay(for: yesterdayNow)
        var byProject: [String: Summary] = [:]
        var chats = Set<String>()
        var projectChats: [String: Set<String>] = [:]
        for m in messages {
            if m.time >= start, m.time <= now {
                today.add(m, prices)
                chats.insert(m.chatID)
                byProject[ProjectName.display(m.project), default: Summary()].add(m, prices)
                projectChats[ProjectName.display(m.project), default: []].insert(m.chatID)
                costs.add(m, prices)
            } else if m.time >= yesterdayStart, m.time <= yesterdayNow {
                yesterday.add(m, prices)
            }
        }
        chatCount = chats.count
        machines = messages.filter { $0.time >= start && $0.time <= now }.machineParts(prices)
        let days = (1...Self.usualDays).map { back -> (from: Date, to: Date) in
            let t = calendar.adding(days: -back, to: now)
            return (calendar.startOfDay(for: t), t)
        }
        // The first recorded day is partial; all seven days must come after it.
        if let first, calendar.startOfDay(for: first) < days.last!.from {
            var totals = [Int](repeating: 0, count: days.count)
            for m in messages where m.time >= days.last!.from && m.time < start {
                if let i = days.firstIndex(where: { $0.from <= m.time && m.time <= $0.to }) { totals[i] += m.tokens.total }
            }
            usual = totals.sorted()[days.count / 2]
        }
        projects = byProject.map { Project(name: $0.key, summary: $0.value, chats: projectChats[$0.key]?.count ?? 0) }
            .sorted { ($1.summary.tokens.total, $0.name) < ($0.summary.tokens.total, $1.name) }
    }

    /// Within ±25% of the median of the last 7 days is "the same pace". No verdict if the history is too short or it is too early in the day.
    public var pace: Pace? {
        guard let usual, usual > 0, hour >= Self.verdictHour, today.tokens.total > 0 else { return nil }
        let r = Double(today.tokens.total) / Double(usual)
        return r < 0.75 ? .calm : r > 1.25 ? .busy : .usual
    }
}

extension TodayReport {
    /// The pill under the total and the words beside it: "↑ 43% above usual" + "for this time of day". Before `verdictHour` only the usual, no verdict.
    public var headline: (pill: String, note: String?) {
        let t = today.tokens.total
        if t == 0 { return ("No usage yet today", nil) }
        guard let usual else {
            let y = yesterday.tokens.total
            return y > 0 ? (Self.shift(t, y, "yesterday"), "by this time") : ("No usage", "by this time yesterday")
        }
        if usual == 0 || hour < Self.verdictHour { return ("Usually \(usual > 0 ? Format.tokens(usual) : "none")", "by this time of day") }
        return (Self.shift(t, usual, "usual"), "for this time of day")
    }

    static func shift(_ t: Int, _ base: Int, _ name: String) -> String {
        let c = Format.change(t, from: base) ?? ""
        if c == "same" { return "Same as \(name)" }
        if c.hasSuffix("×") { return "\(c) \(name)" }
        return "\(c) \(c.hasPrefix("↓") ? "below" : "above") \(name)"
    }

    /// What the verdict rests on; shown when there is a verdict or a comparison.
    public var basis: String? {
        usual.map { "Usual = median of your last \(Self.usualDays) days up to this time: \(Format.tokens($0)) tokens" }
    }

    static func comparison(_ t: Int, _ base: Int, _ name: String) -> String {
        let ratio = Double(t) / Double(base)
        // Never "100% below" while there is usage.
        let p = min(99, Int((abs(1 - ratio) * 100).rounded()))
        if ratio >= 1.995 { return (ratio < 10 ? String(format: "%.1f", ratio) : "\(Int(ratio.rounded()))") + "× \(name)" }
        return p == 0 ? "same as \(name)" : "\(p)% \(ratio < 1 ? "below" : "above") \(name)"
    }

    static func capitalized(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}

public enum ProjectName {
    /// Lowercase; the comparison ignores case.
    private static let containers: Set<String> = [
        "documents", "desktop", "downloads", "developer", "development", "projects", "code", "coding", "dev", "src", "source",
        "repos", "repositories", "git", "github", "gitlab", "work", "workspace", "workspaces", "sites",
    ]

    public static let temp = "Temp sessions"

    /// The display name from the working folder.
    public static func display(_ path: String?) -> String {
        guard let path, !path.isEmpty else { return "Unknown folder" }
        if path.hasPrefix("/private/tmp") || path.hasPrefix("/tmp") || path.hasPrefix("/private/var/folders") {
            return temp
        }
        var parts = path.split(separator: "/").map(String.init)
        if parts.contains(where: { $0.hasPrefix("scratch-") }) { return temp }
        // Worktrees count toward the main project.
        if let i = parts.firstIndex(of: ".claude"), i > 0 { parts = Array(parts[..<i]) }
        // Codex keeps its own elsewhere: ~/.codex/worktrees/<name>/<project>.
        if let i = parts.firstIndex(of: ".codex"), parts.count > i + 3, parts[i + 1] == "worktrees" { parts.removeSubrange(i...(i + 2)) }
        // On an external disk the disk's name is in the user name's place.
        // On Linux the home folder is under /home.
        guard let top = parts.first, top == "Users" || top == "Volumes" || top == "home", parts.count >= 2 else { return parts.last ?? path }
        if parts.count == 2 { return top == "Volumes" ? parts[1] : "Home folder" }
        // iCloud Drive: its folders are read as if they were in the home folder.
        let cloud = ["Library", "Mobile Documents", "com~apple~CloudDocs"]
        if parts.count > 5, Array(parts[2..<5]) == cloud { parts.removeSubrange(2..<5) }
        // The project is the first folder below the container folders; its subfolders are the same project.
        let inside = parts.dropFirst(2)
        return inside.first { !containers.contains($0.lowercased()) } ?? inside.last!
    }
}

public enum Format {
    /// 950 · 59k · 490k · 6.9M · 221M · 1.2B
    public static func tokens(_ n: Int) -> String {
        let v = Double(n)
        // Thresholds apply after rounding: 999,600 → "1.0M", not "1000k".
        if n < 1000 { return "\(n)" }
        if v < 999_500 { return "\(Int((v / 1e3).rounded()))k" }
        if v < 99_950_000 { return decimal(v / 1e6, 1) + "M" }
        if v < 999_500_000 { return "\(Int((v / 1e6).rounded()))M" }
        return decimal(v / 1e9, 1) + "B"
    }

    /// Local time, 24-hour: 09:05
    public static func clock(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour!, c.minute!)
    }

    public static func dollars(_ v: Double) -> String { "$" + decimal(v, 2) }

    /// 1 session · 2 sessions
    public static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }

    /// Change against an earlier value: ↑ 39% · ↓ 43% · same · 2.3×. Nil when there is nothing to compare with.
    public static func change(_ now: Int, from before: Int) -> String? {
        guard before > 0 else { return nil }
        let ratio = Double(now) / Double(before)
        if ratio >= 1.995 { return (ratio < 10 ? String(format: "%.1f", ratio) : "\(Int(ratio.rounded()))") + "×" }
        // Never "100%" down while there is usage.
        let p = min(now > 0 ? 99 : 100, Int((abs(1 - ratio) * 100).rounded()))
        return p == 0 ? "same" : "\(ratio < 1 ? "↓" : "↑") \(p)%"
    }

    public static func unpriced(_ n: Int) -> String { count(n, "step") + " with unknown price, not included in $" }

    private static func decimal(_ v: Double, _ digits: Int) -> String {
        v.formatted(.number.precision(.fractionLength(digits)).grouping(.never).locale(Locale(identifier: "en_US")))
    }
}
