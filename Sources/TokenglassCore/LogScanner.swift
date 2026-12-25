import Foundation

public struct LogFile: Equatable, Sendable {
    public var path: String
    public var inode: UInt64
    public var birth: Date
    public var size: UInt64
    /// The chat's id comes from the file path; the sessionId in the lines can't be trusted.
    public var chatID: String
    public var isSubagent: Bool
    /// The session id, if this is the desktop app's copy of an SSH session (`ssh-<id>/`).
    public var sshSession: String?
    /// Name of the other computer the log was read from; nil for logs on this Mac.
    public var machine: String?
}

public struct ScanResult: Equatable, Sendable {
    public var files = 0
    public var changedFiles = 0
    public var bytes: UInt64 = 0
    public var newMessages = 0
    /// Files that couldn't be read; the scan doesn't stop for them.
    public var failed: [String] = []
    /// Newest limit Codex wrote on the other computer (`RemoteScanner`); nil if this scan saw none.
    public var codexLimit: CodexLimit?

    public init() {}

    mutating func add(_ r: LineReader) {
        if r.read > 0 { changedFiles += 1 }
        bytes += r.read
        newMessages += r.new
    }
}

/// Reads below `~/.claude/projects`, or Codex's sessions, incrementally: the position of the last complete line is kept per file.
public struct LogScanner: Sendable {
    public let root: URL
    let store: Store
    let chunk: Int
    let sessions: SSHSessions?
    let source: UsageSource

    public init(root: URL = LogScanner.defaultRoot, store: Store, sessions: SSHSessions? = .standard,
                source: UsageSource = .claude, chunkSize: Int = 1 << 20) {
        self.root = root
        self.store = store
        self.sessions = sessions
        self.source = source
        chunk = chunkSize
    }

    public static var defaultRoot: URL {
        let base = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].map { URL(filePath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude")
        return base.appending(path: "projects")
    }

    public static var codexRoot: URL {
        ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(filePath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex")
    }

    @discardableResult
    public func scan() throws -> ScanResult {
        var result = ScanResult()
        let list = files()
        try labelMachines(list)
        for file in list {
            result.files += 1
            do {
                guard var reader = try LineReader(file, store: store, source: source, chunk: chunk) else { continue }
                try read(file, into: &reader)
                result.add(reader)
            } catch {
                result.failed.append("\(file.path): \(error)")
            }
        }
        // A chat's files (subagents) are read one by one; the difference is computed after all of them.
        try store.updateUnlogged()
        return result
    }

    func files() -> [LogFile] { source == .codex ? codexFiles() : claudeFiles() }

    /// Only the sessions and the title list; it doesn't go into the worktrees and keys under `.codex`.
    private func codexFiles() -> [LogFile] {
        var paths = [root.appending(path: "session_index.jsonl").path(percentEncoded: false)]
        for folder in ["sessions", "archived_sessions"] {
            let dir = root.appending(path: folder)
            guard let e = FileManager.default.enumerator(atPath: dir.path(percentEncoded: false)) else { continue }
            while let rel = e.nextObject() as? String {
                if rel.hasSuffix(".jsonl") { paths.append(dir.appending(path: rel).path(percentEncoded: false)) }
            }
        }
        return paths.compactMap { path in
            Self.info(path).map { Self.codexFile(path: path, inode: $0.inode, birth: $0.birth, size: $0.size) }
        }
        .sorted { ($0.birth, $0.path) < ($1.birth, $1.path) }
    }

    /// nil if it isn't a regular file. attributesOfItem also looks up the names of the owner and the group; expensive for every file on every scan.
    private static func info(_ path: String) -> (inode: UInt64, birth: Date, size: UInt64)? {
        var s = stat()
        guard lstat(path, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { return nil }
        let t = s.st_birthtimespec
        // Exactly Foundation's arithmetic: it is compared for equality with ownerBirth in the store.
        return (s.st_ino, Date(timeIntervalSinceReferenceDate: Double(t.tv_sec) - Date.timeIntervalBetween1970AndReferenceDate
                               + Double(t.tv_nsec) * 1e-9), UInt64(s.st_size))
    }

    private func claudeFiles() -> [LogFile] {
        // Enumeration by path: with URLs, resolving /var ↔ /private/var would break the relative path.
        guard let e = FileManager.default.enumerator(atPath: root.path(percentEncoded: false)) else { return [] }
        var list: [LogFile] = []
        while let rel = e.nextObject() as? String {
            guard rel.hasSuffix(".jsonl") else { continue }
            let path = root.appending(path: rel).path(percentEncoded: false)
            guard let info = Self.info(path),
                  let file = Self.claudeFile(rel, path: path, inode: info.inode, birth: info.birth, size: info.size) else { continue }
            list.append(file)
        }
        // Oldest to newest: on the first scan a message goes straight to its real owner.
        return list.sorted { ($0.birth, $0.path) < ($1.birth, $1.path) }
    }

    /// `rel`: path under `projects`. Nil if it isn't a session log.
    static func claudeFile(_ rel: String, path: String, inode: UInt64, birth: Date, size: UInt64) -> LogFile? {
        let parts = rel.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        let chat = parts[1].hasSuffix(".jsonl") ? String(parts[1].dropLast(6)) : parts[1]
        return LogFile(path: path, inode: inode, birth: birth, size: size, chatID: chat, isSubagent: parts.contains("subagents"),
                       sshSession: parts[0].hasPrefix("ssh-") ? String(parts[0].dropFirst(4)) : nil)
    }

    /// The chat of the usage comes from the line (`LogEvent.chat`).
    static func codexFile(path: String, inode: UInt64, birth: Date, size: UInt64) -> LogFile {
        LogFile(path: path, inode: inode, birth: birth, size: size,
                chatID: UsageSource.codexPrefix + URL(filePath: path).lastPathComponent, isSubagent: false)
    }

    /// Writes the computer's name to the chats of copied SSH sessions. The label belongs to the chat,
    /// so history that was read before gets it too, without being read again.
    private func labelMachines(_ list: [LogFile]) throws {
        guard let sessions else { return }
        let known = try store.labelledChats()
        let need = list.filter { $0.sshSession != nil && !known.contains($0.chatID) }
        guard !need.isEmpty else { return }
        let names = sessions.machines(for: Set(need.compactMap(\.sshSession)))
        var chats: [String: String] = [:]
        for f in need { if let n = names[f.sshSession!] { chats[f.chatID] = n } }
        try store.label(chats: chats)
    }

    private func read(_ file: LogFile, into reader: inout LineReader) throws {
        let h = try FileHandle(forReadingFrom: URL(filePath: file.path))
        defer { try? h.close() }
        try h.seek(toOffset: reader.offset)
        while let piece = try autoreleasepool(invoking: { try h.read(upToCount: chunk) }), !piece.isEmpty { try reader.add(piece) }
        try reader.finish()
    }
}
