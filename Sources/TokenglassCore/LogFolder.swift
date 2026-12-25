import Foundation

/// Finds the log root from the folder the user chose.
public enum LogFolder {
    /// The config folder, a folder that contains it or `projects` itself can be chosen. nil if there are no logs.
    /// The name alone isn't enough: code folders are called "Projects" too.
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
