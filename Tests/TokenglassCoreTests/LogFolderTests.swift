import Foundation
import Testing
@testable import TokenglassCore

struct LogFolderTests {
    private func make(_ files: [String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "logfolder-\(UUID().uuidString)")
        for f in files {
            let u = dir.appending(path: f)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: u)
        }
        return dir
    }

    @Test(arguments: [("cfg/projects/-a/s.jsonl", "cfg"), ("cfg/projects/-a/s.jsonl", "cfg/projects"),
                      (".claude/projects/-a/s.jsonl", "")])
    func finds(file: String, chosen: String) throws {
        let dir = try make([file])
        defer { try? FileManager.default.removeItem(at: dir) }
        let root = LogFolder.root(in: chosen.isEmpty ? dir : dir.appending(path: chosen))
        #expect(root?.lastPathComponent == "projects")
        #expect(FileManager.default.fileExists(atPath: root!.appending(path: "-a/s.jsonl").path(percentEncoded: false)))
    }

    /// A code folder isn't a log root, even if it is called "Projects".
    @Test func rejectsCodeFolder() throws {
        let dir = try make(["Projects/app/main.swift"])
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(LogFolder.root(in: dir) == nil)
        #expect(LogFolder.root(in: dir.appending(path: "Projects")) == nil)
    }
}
