import Foundation
import Testing
@testable import TokenglassCore

private func codexStep(_ id: String, t: String = "10:00:00.000Z", limit: Int? = nil) -> String {
    let limits = limit.map { #""rate_limits":{"primary":{"used_percent":\#($0),"window_minutes":300,"resets_at":\#(Int(Date().timeIntervalSince1970) + 3600)}}"# }
    return #"{"timestamp":"2026-11-10T\#(t)","type":"token_usage_record","payload":{"thread_id":"t1","session_id":"t1","response_id":"\#(id)","model":"gpt-6.3-astra","usage":{"input_tokens":100,"output_tokens":5}}}"# + "\n"
        + (limits.map { #"{"timestamp":"2026-11-10T\#(t)","type":"event_msg","payload":{"type":"token_count",\#($0)}}"# + "\n" } ?? "")
}

/// The other computer is a folder here: the real script runs in a local `sh` whose home it is.
/// One at a time: each test waits for a process, and too many of those would hold every thread.
@Suite(.serialized) struct RemoteTests {
    let home = Sandbox()
    var store: Store { home.store }

    private func shell(_ before: String = "") -> RemoteShell {
        RemoteShell(executable: "/bin/sh", arguments: ["-c", before + "sh"],
                    environment: ["HOME": home.root.path(percentEncoded: false), "PATH": "/usr/bin:/bin"])
    }

    @discardableResult
    private func scan(_ shell: RemoteShell? = nil, host: String = "me@box", name: String = "PC", chunk: Int = 1 << 20) throws -> ScanResult {
        try RemoteScanner(machine: OtherMachine(host: host, name: name), store: store, shell: shell ?? self.shell(), chunkSize: chunk).scan()
    }

    @Test func bothToolsAreReadAndLabelled() throws {
        try home.write(".claude/projects/-home-me-p/c1.jsonl", msg("a") + msg("b"))
        try home.write(".claude/projects/-home-me-p/c1/subagents/agent-1.jsonl", msg("c"))
        try home.write(".codex/sessions/2026/11/10/rollout-t1.jsonl", codexStep("r1"))
        try home.write(".codex/session_index.jsonl", #"{"id":"t1","thread_name":"Fix it"}"# + "\n")
        let r = try scan()
        #expect(r.files == 4 && r.changedFiles == 4 && r.newMessages == 4)
        let all = try store.messages()
        #expect(all.count == 4 && all.allSatisfy { $0.machine == "PC" })
        #expect(Set(all.map(\.chatID)) == ["c1", "codex:t1"] && all.count { $0.isSubagent } == 1)
        #expect(try store.titles()["codex:t1"] == "Fix it")
    }

    @Test(arguments: [1, 50, 1 << 20]) func onlyNewLinesAreReadNextTime(chunk: Int) throws {
        let file = ".claude/projects/p/c1.jsonl", late = msg("b")
        try home.write(file, msg("a", cwd: "/home/me/çğ ş") + late.prefix(60))
        #expect(try scan(chunk: chunk).newMessages == 1)
        try home.append(file, String(late.dropFirst(60)))
        let r = try scan(chunk: chunk)
        #expect(r.newMessages == 1 && r.bytes == UInt64(late.utf8.count))
        #expect(try scan(chunk: chunk).changedFiles == 0)
        #expect(try store.messages().map(\.project) == ["/home/me/çğ ş", "/home/me/çğ ş"])
    }

    /// Names come from the other computer; the script must not run them.
    @Test func strangeNamesAreOnlyRead() throws {
        for (i, name) in ["a b", "$(touch hit)", "`touch hit`", "x'; touch hit; '", "back\\slash", "çğ"].enumerated() {
            try home.write(".claude/projects/p/\(name).jsonl", msg("m\(i)"))
        }
        #expect(try scan(shell("cd; ")).newMessages == 6)
        #expect(!FileManager.default.fileExists(atPath: home.root.appending(path: "hit").path(percentEncoded: false)))
    }

    @Test func anEmptyComputerHasNoLogs() throws {
        #expect(try scan() == ScanResult())
        #expect(try RemoteScanner.check(shell(), OtherMachine(host: "box", name: "box")).files == 0)
    }

    @Test func checkCountsWithoutReading() throws {
        try home.write(".claude/projects/p/c1.jsonl", msg("a"))
        let c = try RemoteScanner.check(shell(), OtherMachine(host: "box", name: "box"))
        #expect(c.files == 1 && c.bytes == UInt64(msg("a").utf8.count))
        #expect(try store.isEmpty())
    }

    /// The desktop app keeps a copy of its SSH sessions here; the original is on the other computer.
    @Test func desktopCopyIsCountedOnce() throws {
        let mac = home.root.appending(path: "mac")
        try home.write("mac/ssh-c1/c1.jsonl", msg("a") + msg("b"))
        try LogScanner(root: mac, store: store, sessions: nil).scan()
        try home.write(".claude/projects/p/c1.jsonl", msg("a") + msg("b") + msg("c"))
        #expect(try scan().newMessages == 1)
        #expect(try store.messages().map(\.machine) == ["PC", "PC", "PC"])
    }

    @Test func aLabelAlreadyGivenStays() throws {
        try store.label(chats: ["c1": "Desk"])
        try home.write(".claude/projects/p/c1.jsonl", msg("a"))
        try scan()
        #expect(try store.messages().map(\.machine) == ["Desk"])
    }

    /// `~/.claude` copied to the other computer: that history happened here.
    @Test func chatsCopiedFromThisMacStayHere() throws {
        try home.write("mac/p/c1.jsonl", msg("a"))
        try LogScanner(root: home.root.appending(path: "mac"), store: store, sessions: nil).scan()
        try home.write(".claude/projects/p/c1.jsonl", msg("a"))
        try home.write(".claude/projects/p/c2.jsonl", msg("b", t: "2026-11-10T11:00:00.000Z"))
        try scan()
        #expect(try store.messages().map(\.machine) == ["", "PC"])
    }

    /// Another Mac's copy of a session that ran on a third computer isn't that Mac's usage.
    @Test func theirDesktopCopiesAreSkipped() throws {
        try home.write(".claude/projects/ssh-c9/c9.jsonl", msg("a"))
        #expect(try scan().files == 0)
    }

    @Test func twoComputersKeepTheirOwnPositions() throws {
        try home.write(".claude/projects/p/c1.jsonl", msg("a"))
        try scan(host: "one")
        #expect(try scan(host: "two", name: "Two").changedFiles == 1)
        #expect(try store.messages().map(\.machine) == ["PC"])
    }

    @Test func loginScriptOutputIsIgnored() throws {
        try home.write(".claude/projects/p/c1.jsonl", msg("a"))
        #expect(try scan(shell("echo Welcome; echo hint >&2; ")).newMessages == 1)
    }

    @Test func customFoldersAreUsed() throws {
        try home.write("other/projects/p/c1.jsonl", msg("a"))
        #expect(try scan(shell("export CLAUDE_CONFIG_DIR=$HOME/other; ")).newMessages == 1)
    }

    /// What was read before the connection broke stays, the rest comes next time.
    @Test func aLostConnectionContinuesLater() throws {
        try home.write(".claude/projects/p/c1.jsonl", (0..<50).map { msg("m\($0)") }.joined(), birth: 1000)
        try home.write(".claude/projects/p/c2.jsonl", msg("z"), birth: 2000)
        // The first call lists the logs; the second one ends in the middle of them.
        let flag = home.root.appending(path: "listed").path(percentEncoded: false)
        let broken = RemoteShell(executable: "/bin/sh", arguments: ["-c", "if [ -e '\(flag)' ]; then sh | head -c 5000; else touch '\(flag)'; sh; fi"],
                                 environment: ["HOME": home.root.path(percentEncoded: false), "PATH": "/usr/bin:/bin"])
        #expect(throws: RemoteFailure.interrupted) { try scan(broken, chunk: 500) }
        let first = try store.messages().count
        #expect(first > 0 && first < 50)
        #expect(try scan().newMessages == 51 - first)
    }

    @Test func sshErrorsAreExplained() {
        func failure(_ message: String) -> RemoteFailure? {
            #expect(throws: RemoteFailure.self) { try scan(shell("echo '\(message)' >&2; exit 255; ")) }
        }
        #expect(failure("Host key verification failed.") == .untrusted)
        #expect(failure("me@box: Permission denied (publickey).") == .noKey)
        #expect(failure("ssh: Could not resolve hostname box: nodename nor servname provided") == .unknownHost)
        #expect(failure("ssh: connect to host box port 22: Operation timed out") == .unreachable)
        #expect(failure("first\nsomething else") == .other("something else"))
    }

    /// ssh that quits before it reads the script must not end the app with SIGPIPE.
    @Test func aScriptNobodyReads() {
        let sh = RemoteShell(executable: "/usr/bin/false", arguments: [])
        #expect(throws: RemoteFailure.other("ssh failed")) { try sh.run(String(repeating: "x", count: 1 << 20), timeout: 5) { _ in } }
    }

    @Test func aHangingScriptIsStopped() {
        let sh = RemoteShell(executable: "/bin/sleep", arguments: ["30"])
        #expect(throws: RemoteFailure.timedOut) { try sh.run("", timeout: 0.2) { _ in } }
    }

    /// The output can end long before ssh does; the deadline still counts.
    @Test func aScriptThatHangsAfterItsOutputIsStopped() {
        let sh = RemoteShell(executable: "/bin/sh", arguments: ["-c", "exec >&-; exec sleep 3"])
        #expect(throws: RemoteFailure.timedOut) { try sh.run("", timeout: 0.3) { _ in } }
    }

    @Test func aFloodOfErrorsAfterTheOutputIsRead() {
        let sh = RemoteShell(executable: "/bin/sh", arguments: ["-c", "exec >&-; head -c 300000 /dev/zero >&2; echo >&2; echo the end >&2; exit 1"])
        #expect(throws: RemoteFailure.other("the end")) { try sh.run("", timeout: 5) { _ in } }
    }

    /// Removing a computer ends its read, however long that would take.
    @Test func aStoppedScriptEnds() {
        var sh = RemoteShell(executable: "/bin/sleep", arguments: ["30"])
        let stop = StopFlag()
        sh.stop = stop
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { stop.set() }
        #expect(throws: CancellationError.self) { try sh.run("", timeout: 5) { _ in } }
    }

    /// An empty log and one behind a link would otherwise look new at every check.
    @Test func unchangedLogsAreNotReadAgain() throws {
        try home.write(".claude/projects/p/empty.jsonl", "")
        try home.write("dotfiles/index.jsonl", String(repeating: #"{"id":"t1","thread_name":"Fix it"}"# + "\n", count: 50))
        try home.write(".codex/sessions/rollout-t1.jsonl", codexStep("r1"))
        try FileManager.default.createSymbolicLink(at: home.root.appending(path: ".codex/session_index.jsonl"),
                                                   withDestinationURL: home.root.appending(path: "dotfiles/index.jsonl"))
        let counted = shell("echo >> $HOME/calls; ")
        func calls() throws -> Int { try Data(contentsOf: home.root.appending(path: "calls")).count }
        #expect(try scan(counted).changedFiles == 2)
        #expect(try calls() == 2)
        #expect(try scan(counted).changedFiles == 0)
        #expect(try calls() == 3)
    }

    /// A newer line without a usable limit doesn't hide the last good one.
    @Test func aLineWithoutALimitIsSkipped() throws {
        let other = #"{"timestamp":"2026-11-10T11:00:00.000Z","payload":{"rate_limits":{"primary":{"used_percent":90,"window_minutes":1,"resets_at":1}}}}"# + "\n"
        try home.write(".codex/sessions/rollout-t1.jsonl", codexStep("r1", limit: 20) + other)
        #expect(try scan().codexLimit?.short?.used == 20)
    }

    @Test func newestCodexLimitWins() throws {
        try home.write(".codex/sessions/rollout-t1.jsonl", codexStep("r1", t: "10:00:00.000Z", limit: 20) + codexStep("r2", t: "11:00:00.000Z", limit: 40), birth: 1000)
        try home.write(".codex/sessions/rollout-t2.jsonl", codexStep("r3", t: "10:30:00.000Z", limit: 30) + codexStep("r4", t: "12:00:00.000Z"), birth: 2000)
        let theirs = try #require(try scan().codexLimit)
        #expect(theirs.short?.used == 40)
        var ours = theirs
        ours.at -= 60
        ours.short?.used = 10
        #expect(CodexLimit.newest([ours, theirs], now: Date()) == theirs)
        #expect(CodexLimit.newest([ours, theirs], now: Date() + 7200) == nil)
        #expect(try scan().codexLimit == nil)
    }
}

@Suite struct OtherMachineTests {
    @Test func addressIsTakenFromWhatIsTyped() {
        #expect(OtherMachine.host(from: " ssh me@box.lan ") == "me@box.lan")
        #expect(OtherMachine.host(from: "ssh://me@box:2222") == "ssh://me@box:2222")
        for bad in ["", "  ", "-oProxyCommand=x", "ssh -p 22 box", "box; ls", "$(ls)"] { #expect(OtherMachine.host(from: bad) == nil) }
    }

    @Test func nameFollowsTheDesktopApp() {
        let apps = [(name: "PC", host: "me@box"), (name: "", host: "me@none")]
        let target: (String) -> String? = { ["box": "me box 22", "me@box": "me box 22", "me@none": "me none 22"][$0] }
        #expect(OtherMachine.name(for: "me@box", connections: apps, target: target) == "PC")
        #expect(OtherMachine.name(for: "box", connections: apps, target: target) == "PC")
        #expect(OtherMachine.name(for: "me@none", connections: apps, target: target) == "none")
        #expect(OtherMachine.name(for: "ssh://me@lab", connections: apps, target: { _ in nil }) == "lab")
    }

    @Test func settingsRoundTrip() throws {
        let d = try #require(UserDefaults(suiteName: "tokenglass-\(UUID())"))
        #expect(OtherMachine.load(from: d).isEmpty)
        var m = OtherMachine(host: "me@box", name: "PC")
        m.wasRead = true
        OtherMachine.save([m], to: d)
        #expect(OtherMachine.load(from: d) == [m])
    }
}
