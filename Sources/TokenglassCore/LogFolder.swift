import Foundation

/// Kullanıcının seçtiği klasörden log kökünü bulur.
public enum LogFolder {
    /// Yapılandırma klasörü, onu içeren klasör ya da doğrudan `projects` seçilebilir. Log yoksa nil.
    /// Yalnız ada bakılmaz: kod klasörleri de "Projects" adını taşır.
    public static func root(in chosen: URL) -> URL? {
        [chosen.appending(path: "projects"), chosen.appending(path: ".claude/projects"), chosen].first(where: hasLogs)
    }

    private static func hasLogs(_ root: URL) -> Bool {
        let fm = FileManager.default
        let path = root.path(percentEncoded: false)
        return (try? fm.contentsOfDirectory(atPath: path))?.contains { sub in
            (try? fm.contentsOfDirectory(atPath: path + "/" + sub))?.contains { $0.hasSuffix(".jsonl") } ?? false
        } ?? false
    }
}
