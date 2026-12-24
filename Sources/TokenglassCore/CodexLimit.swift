import Foundation

/// Codex'in her adımda log'a yazdığı kendi limit yüzdesi; Claude'daki gibi tahmin gerekmez.
public struct CodexLimit: Codable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        public var used: Int
        public var reset: Date
    }

    /// 5 saatlik ve haftalık pencere; sıfırlanma anı geçtiyse nil.
    public var short, week: Window?
    /// When Codex wrote it.
    public var at: Date

    /// Pencerelerden biri dolmak üzere.
    public var isLow: Bool { max(short?.used ?? 0, week?.used ?? 0) >= 90 }

    /// "Codex limit: 17% used, resets 14:20 · weekly 8%"; yalnız haftalık varsa "Codex weekly limit: 8% used, resets Mon"
    public func text(now: Date, calendar: Calendar = .current) -> String {
        if let short {
            return "Codex limit: \(short.used)% used, resets \(Format.clock(short.reset, calendar: calendar))" + (week.map { " · weekly \($0.used)%" } ?? "")
        }
        guard let week else { return "" }
        let day = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated)
        let reset = calendar.isDate(week.reset, inSameDayAs: now) ? Format.clock(week.reset, calendar: calendar) : week.reset.formatted(day)
        return "Codex weekly limit: \(week.used)% used, resets \(reset)"
    }

    /// Tek satırdan; limit yazmıyorsa ya da bütün pencereler kapandıysa nil.
    init?(line: Data, now: Date) {
        guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let at = (o["timestamp"] as? String).flatMap(LogParser.date), at <= now,
              let r = (o["payload"] as? [String: Any])?["rate_limits"] as? [String: Any] else { return nil }
        self.at = at
        for k in ["primary", "secondary"] {
            guard let w = r[k] as? [String: Any], let used = w["used_percent"] as? NSNumber,
                  let reset = w["resets_at"] as? NSNumber, reset.doubleValue > now.timeIntervalSince1970 else { continue }
            let window = Window(used: Int(used.doubleValue.rounded()), reset: Date(timeIntervalSince1970: reset.doubleValue))
            // Hangi pencere olduğunu yeri değil uzunluğu söyler.
            switch (w["window_minutes"] as? NSNumber)?.intValue {
            case 300: short = window
            case 10080: week = window
            default: continue
            }
        }
        if short == nil, week == nil { return nil }
    }

    /// The newest of what several computers saw, without the windows that have reset since.
    public static func newest(_ all: [CodexLimit], now: Date) -> CodexLimit? {
        all.compactMap { l in
            var l = l
            if let s = l.short, s.reset <= now { l.short = nil }
            if let w = l.week, w.reset <= now { l.week = nil }
            return l.short == nil && l.week == nil ? nil : l
        }
        .max { $0.at < $1.at }
    }

    /// En son yazılan oturumların sonuna bakar; depoda saklanmaz.
    // shortcut: son 5 dosyanın son 256 KB'ı; aynı anda daha çok alt ajan çalışır ve satır görünmezse sayıyı artır.
    public static func read(root: URL = LogScanner.codexRoot, now: Date) -> CodexLimit? {
        let dir = root.appending(path: "sessions")
        guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        var files: [(url: URL, at: Date)] = []
        while let u = e.nextObject() as? URL {
            guard u.pathExtension == "jsonl",
                  let at = try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { continue }
            files.append((u, at))
        }
        let key = Data("\"rate_limits\"".utf8)
        for f in files.sorted(by: { $0.at > $1.at }).prefix(5) {
            guard let h = try? FileHandle(forReadingFrom: f.url) else { continue }
            defer { try? h.close() }
            guard let size = try? h.seekToEnd(), (try? h.seek(toOffset: size - min(size, 256 << 10))) != nil,
                  let tail = try? h.readToEnd() else { continue }
            for line in tail.split(separator: 10).reversed() where line.range(of: key) != nil {
                if let l = CodexLimit(line: line, now: now) { return l }
            }
        }
        return nil
    }
}
