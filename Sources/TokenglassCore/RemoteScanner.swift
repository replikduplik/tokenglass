import Foundation

/// Reads the Claude Code and Codex logs of another computer over SSH, like `LogScanner` does here: only new bytes,
/// straight into the store. Nothing is installed or changed there, and no log is copied to this Mac.
public struct RemoteScanner: Sendable {
    public let machine: OtherMachine
    let store: Store
    let shell: RemoteShell
    let chunk: Int

    /// Setting `stop` ends the scan; what was read until then stays.
    public init(machine: OtherMachine, store: Store, stop: StopFlag? = nil) {
        var shell = RemoteShell(host: machine.host)
        shell.stop = stop
        self.init(machine: machine, store: store, shell: shell)
    }

    init(machine: OtherMachine, store: Store, shell: RemoteShell, chunkSize: Int = 1 << 20) {
        self.machine = machine
        self.store = store
        self.shell = shell
        chunk = chunkSize
    }

    /// Number and size of the logs there. Reads none of them.
    public static func check(_ machine: OtherMachine) throws -> (files: Int, bytes: UInt64) {
        try check(RemoteShell(host: machine.host), machine)
    }

    static func check(_ shell: RemoteShell, _ machine: OtherMachine) throws -> (files: Int, bytes: UInt64) {
        let all = try list(shell, machine)
        return (all.count, all.reduce(0) { $0 + $1.size })
    }

    @discardableResult
    public func scan() throws -> ScanResult {
        var result = ScanResult()
        let files = try Self.list(shell, machine)
        result.files = files.count
        let changed = try files.compactMap { try LineReader($0, store: store, source: UsageSource(chat: $0.chatID), chunk: chunk) }
        guard !changed.isEmpty else { return result }

        var next = changed.makeIterator(), current = next.next()
        try Self.run(shell, Self.fetch(changed.map { ($0.offset, Self.remotePath($0.file, machine)) }), parts: changed.count, timeout: 3600) { piece in
            try current?.add(piece)
        } end: {
            try current?.finish()
            if let current {
                result.add(current)
                result.codexLimit = CodexLimit.newest([result.codexLimit, current.codexLimit].compactMap { $0 }, now: Date())
            }
            current = next.next()
        }
        try store.updateUnlogged()
        return result
    }

    // MARK: Scripts

    /// Paths in the store: `ssh://box/home/me/.claude/projects/…`. The host keeps two computers' files apart.
    private static func prefix(_ m: OtherMachine) -> String { m.host.hasPrefix("ssh://") ? m.host : "ssh://" + m.host }
    private static func remotePath(_ f: LogFile, _ m: OtherMachine) -> String { String(f.path.dropFirst(prefix(m).count)) }

    /// One part per tool: its folder, then a line per log. Linux and macOS spell `stat` differently;
    /// `-L` because `find -H` follows a linked `session_index.jsonl`.
    private static let listing = """
        unset CDPATH
        if stat -c %s / >/dev/null 2>&1; then o=-Lc f='%i %W %Y %s %n'; else o=-Lf f='%i %B %m %z %N'; fi
        logs() { find -H "$@" -type f -name '*.jsonl' -exec stat "$o" "$f" {} + 2>/dev/null; }
        (cd "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects" 2>/dev/null && pwd && logs .)
        mark
        (cd "${CODEX_HOME:-$HOME/.codex}" 2>/dev/null && pwd && logs session_index.jsonl sessions archived_sessions)
        mark
        """

    /// One part per log: its bytes from `offset` on. The paths are read from the script, never run.
    private static func fetch(_ files: [(offset: UInt64, path: String)]) -> String {
        """
        while read -r from path; do
        tail -c "+$from" "$path" 2>/dev/null </dev/null
        mark
        done <<'TOKENGLASS'
        \(files.map { "\($0.offset + 1) \($0.path)" }.joined(separator: "\n"))
        TOKENGLASS
        """
    }

    static func list(_ shell: RemoteShell, _ machine: OtherMachine) throws -> [LogFile] {
        var parts = [Data()]
        try run(shell, listing, parts: 2, timeout: 60) { parts[parts.count - 1].append($0) } end: { parts.append(Data()) }
        var files: [LogFile] = []
        for (source, part) in zip(UsageSource.allCases, parts) {
            let lines = String(decoding: part, as: UTF8.self).split(separator: "\n")
            guard let root = lines.first, root.hasPrefix("/") else { continue }
            for line in lines.dropFirst() {
                let f = line.split(separator: " ", maxSplits: 4)
                guard f.count == 5, let inode = UInt64(f[0]), let modified = Double(f[2]), let size = UInt64(f[3]) else { continue }
                let rel = f[4].hasPrefix("./") ? String(f[4].dropFirst(2)) : String(f[4])
                let path = "\(prefix(machine))\(root)/\(rel)"
                // Some file systems don't know when a file was created.
                let birth = Date(timeIntervalSince1970: Double(f[1]).flatMap { $0 > 0 ? $0 : nil } ?? modified)
                guard var file = source == .codex ? LogScanner.codexFile(path: path, inode: inode, birth: birth, size: size)
                        : LogScanner.claudeFile(rel, path: path, inode: inode, birth: birth, size: size),
                      // A copy the desktop app there keeps of a session on yet another computer.
                      file.sshSession == nil else { continue }
                file.machine = machine.name
                files.append(file)
            }
        }
        return files.sorted { ($0.birth, $0.path) < ($1.birth, $1.path) }
    }

    /// Runs a script that ends every part with `mark`, a line no log can contain because it's new each time.
    /// What a login script prints before the first one is dropped.
    private static func run(_ shell: RemoteShell, _ script: String, parts: Int, timeout: TimeInterval,
                            part: (Data) throws -> Void, end: () throws -> Void) throws {
        let id = UUID().uuidString, mark = Data("\n\(id)\n".utf8)
        var held = Data(), seen = -1
        try shell.run("mark() { printf '\\n%s\\n' '\(id)'; }\nmain() {\nmark\n\(script)\n}\nmain\n", timeout: timeout) { piece in
            held.append(piece)
            while let r = held.range(of: mark) {
                if seen >= 0 {
                    try part(held[held.startIndex..<r.lowerBound])
                    try end()
                }
                seen += 1
                held = Data(held[r.upperBound...])
            }
            // The rest could hold the start of a mark.
            let ready = held.count - mark.count + 1
            guard ready > 0 else { return }
            if seen >= 0 { try part(held.prefix(ready)) }
            held = Data(held.dropFirst(ready))
        }
        guard seen == parts else { throw RemoteFailure.interrupted }
    }
}
