import Foundation

public struct LogFile: Equatable, Sendable {
    public var path: String
    public var inode: UInt64
    public var birth: Date
    public var size: UInt64
    /// Sohbet kimliği dosya yolundan gelir; satırlardaki sessionId güvenilmez.
    public var chatID: String
    public var isSubagent: Bool
    /// Masaüstü uygulamasının SSH oturumu kopyasıysa (`ssh-<id>/`) oturum kimliği.
    public var sshSession: String?
}

public struct ScanResult: Equatable, Sendable {
    public var files = 0
    public var changedFiles = 0
    public var bytes: UInt64 = 0
    public var newMessages = 0
    /// Okunamayan dosyalar; tarama bunlar yüzünden durmaz.
    public var failed: [String] = []

    public init() {}
}

/// `~/.claude/projects` altını ya da Codex'in oturumlarını artımlı okur: dosya başına son tam satırın konumu saklanır.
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
                let saved = try store.position(of: file.path)
                // Dosya değiştirildiyse ya da kısaldıysa baştan; kayıtlar tekilleştiği için güvenli.
                let fresh = saved.map { !$0.complete || $0.inode != file.inode || $0.offset > file.size } ?? true
                let start = fresh ? 0 : saved!.offset
                if !fresh, start == file.size { continue }
                let out = try read(file, from: start, cwd: fresh ? nil : saved!.cwd, last: fresh ? nil : saved!.last)
                if out.bytes > 0 { result.changedFiles += 1 }
                result.bytes += out.bytes
                result.newMessages += out.new
            } catch {
                result.failed.append("\(file.path): \(error)")
            }
        }
        // Sohbetin dosyaları (alt ajanlar) ayrı ayrı okunur; fark hepsi okunduktan sonra hesaplanır.
        try store.updateUnlogged()
        return result
    }

    func files() -> [LogFile] { source == .codex ? codexFiles() : claudeFiles() }

    /// Yalnız oturumlar ve başlık listesi; `.codex` altındaki çalışma kopyalarına ve anahtarlara girilmez.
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
            Self.info(path).map {
                // Kullanımın sohbeti satırdan gelir (`LogEvent.chat`).
                LogFile(path: path, inode: $0.inode, birth: $0.birth, size: $0.size,
                        chatID: UsageSource.codexPrefix + URL(filePath: path).lastPathComponent, isSubagent: false)
            }
        }
        .sorted { ($0.birth, $0.path) < ($1.birth, $1.path) }
    }

    /// Normal dosya değilse nil. attributesOfItem sahip ve grup adlarını da sorar; her taramada her dosya için pahalı.
    private static func info(_ path: String) -> (inode: UInt64, birth: Date, size: UInt64)? {
        var s = stat()
        guard lstat(path, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { return nil }
        let t = s.st_birthtimespec
        // Foundation'ın hesabıyla birebir: depodaki ownerBirth ile eşitlik aranır.
        return (s.st_ino, Date(timeIntervalSinceReferenceDate: Double(t.tv_sec) - Date.timeIntervalBetween1970AndReferenceDate
                               + Double(t.tv_nsec) * 1e-9), UInt64(s.st_size))
    }

    private func claudeFiles() -> [LogFile] {
        // Yol tabanlı numaralandırma: URL'lerin /var ↔ /private/var çözümü göreli yolu bozmasın.
        guard let e = FileManager.default.enumerator(atPath: root.path(percentEncoded: false)) else { return [] }
        var list: [LogFile] = []
        while let rel = e.nextObject() as? String {
            guard rel.hasSuffix(".jsonl") else { continue }
            let parts = rel.split(separator: "/").map(String.init)
            let path = root.appending(path: rel).path(percentEncoded: false)
            guard parts.count >= 2, let info = Self.info(path) else { continue }
            let chat = parts[1].hasSuffix(".jsonl") ? String(parts[1].dropLast(6)) : parts[1]
            list.append(LogFile(path: path, inode: info.inode, birth: info.birth, size: info.size,
                                chatID: chat, isSubagent: parts.contains("subagents"),
                                sshSession: parts[0].hasPrefix("ssh-") ? String(parts[0].dropFirst(4)) : nil))
        }
        // Eskiden yeniye: ilk taramada mesaj doğrudan gerçek sahibine yazılır.
        return list.sorted { ($0.birth, $0.path) < ($1.birth, $1.path) }
    }

    /// SSH oturumu kopyalarının sohbetlerine makine adı yazılır. Etiket sohbete bağlı olduğu için
    /// daha önce okunmuş geçmiş de yeniden okunmadan etiketlenir.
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

    private func read(_ file: LogFile, from start: UInt64, cwd: String?, last: String?) throws -> (bytes: UInt64, new: Int) {
        let h = try FileHandle(forReadingFrom: URL(filePath: file.path))
        defer { try? h.close() }
        try h.seek(toOffset: start)
        var offset = start, cwd = cwd, last = last, new = 0
        var buffer = Data()
        while let piece = try autoreleasepool(invoking: { try h.read(upToCount: chunk) }), !piece.isEmpty {
            let searchFrom = buffer.count
            buffer.append(piece)
            // Yazılmakta olan son satır bir sonraki taramaya kalır.
            guard let end = buffer[(buffer.startIndex + searchFrom)...].lastIndex(of: 10) else { continue }
            var events: [LogEvent] = []
            for line in buffer[buffer.startIndex...end].split(separator: 10) {
                autoreleasepool {
                    if let t = LogParser.timestamp(line), t > last ?? "" { last = t }
                    for ev in source == .codex ? CodexParser.parse(line: line, needsCwd: cwd == nil) : LogParser.parse(line: line, needsCwd: cwd == nil) {
                        switch ev {
                        case .cwd(let c): cwd = c
                        case .costState(_, let totals): events.append(.costState(at: last.flatMap(LogParser.date), totals: totals))
                        default: events.append(ev)
                        }
                    }
                }
            }
            let used = buffer.distance(from: buffer.startIndex, to: end) + 1
            offset += UInt64(used)
            // Konum ve kayıtlar tek işlemde: yarıda kesilen tarama veri kaçırmaz.
            new += try store.ingest(events, file: file, cwd: cwd, offset: offset, last: last)
            buffer = Data(buffer.dropFirst(used))
        }
        return (offset - start, new)
    }
}
