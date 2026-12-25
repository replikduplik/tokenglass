import Foundation

/// Turns one log's bytes into stored events, continuing where the last scan stopped.
/// The bytes come in pieces from a file or from an SSH connection.
struct LineReader {
    let file: LogFile
    /// End of the last complete line that was stored.
    private(set) var offset: UInt64
    private(set) var new = 0
    /// The newest Codex limit in another computer's log. On this Mac `CodexLimit.read` finds it.
    private(set) var codexLimit: CodexLimit?
    private let start: UInt64
    private let store: Store
    private let source: UsageSource
    private let chunk: Int
    private var cwd, last: String?
    private var buffer = Data()
    /// Start of `buffer` known to hold no line end.
    private var searched = 0

    private static let limit = Data("\"used_percent\"".utf8)

    /// Bytes stored by this reader.
    var read: UInt64 { offset - start }

    /// Nil if the log is empty or hasn't changed since it was last read.
    init?(_ file: LogFile, store: Store, source: UsageSource, chunk: Int) throws {
        guard file.size > 0 else { return nil }
        let saved = try store.position(of: file.path)
        // From the start if the file was replaced or got shorter; safe, because records are deduplicated.
        let kept = saved.flatMap { $0.complete && $0.inode == file.inode && $0.offset <= file.size ? $0 : nil }
        if let kept, kept.offset == file.size { return nil }
        self.file = file
        self.store = store
        self.source = source
        self.chunk = chunk
        start = kept?.offset ?? 0
        offset = start
        cwd = kept?.cwd
        last = kept?.last
    }

    mutating func add(_ piece: Data) throws {
        buffer.append(piece)
        if buffer.count - searched >= chunk { try flush() }
    }

    /// A last line still being written is left for the next scan.
    mutating func finish() throws { try flush() }

    private mutating func flush() throws {
        let from = buffer.startIndex + searched
        searched = buffer.count
        guard let end = buffer[from...].lastIndex(of: 10) else { return }
        var events: [LogEvent] = []
        for line in buffer[buffer.startIndex...end].split(separator: 10) {
            autoreleasepool {
                let time = LogParser.timestamp(line)
                if let time, time > last ?? "" { last = time }
                if file.machine != nil, source == .codex, line.range(of: Self.limit) != nil,
                   let l = CodexLimit(line: line, now: Date()), l.at >= codexLimit?.at ?? .distantPast {
                    codexLimit = l
                }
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
        // Position and records in one transaction: an interrupted scan misses nothing.
        new += try store.ingest(events, file: file, cwd: cwd, offset: offset, last: last)
        buffer = Data(buffer.dropFirst(used))
        searched = buffer.count
    }
}
