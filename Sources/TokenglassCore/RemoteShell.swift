import Foundation
import Synchronization

/// Why another computer couldn't be read.
public enum RemoteFailure: Error, Equatable, Sendable {
    case unreachable, unknownHost, untrusted, noKey, timedOut, interrupted
    case other(String)

    /// From what `ssh` said.
    init(_ message: String) {
        func has(_ s: String) -> Bool { message.localizedCaseInsensitiveContains(s) }
        self = if has("Host key verification failed") { .untrusted }
            else if has("Permission denied") || has("Too many authentication failures") { .noKey }
            else if has("Could not resolve") { .unknownHost }
            else if has("timed out") || has("No route to host") || has("Connection refused") || has("is down") || has("is unreachable") { .unreachable }
            else { .other(message.split(whereSeparator: \.isNewline).last.map { String($0.prefix(200)) } ?? "ssh failed") }
    }

    /// Short, for the menu.
    public var text: String {
        switch self {
        case .unreachable, .timedOut: "Not reachable"
        case .unknownHost: "Address not found"
        case .untrusted: "Not trusted by ssh yet"
        case .noKey: "ssh key not accepted"
        case .interrupted: "Connection lost"
        case .other(let s): s
        }
    }

    /// What to do about it.
    public func advice(host: String) -> String {
        switch self {
        case .unreachable, .timedOut:
            "\(host) didn't answer. Check that it's on and that Remote Login (SSH) is enabled. If it's on your local network, also check System Settings → Privacy & Security → Local Network."
        case .unknownHost: "There is no computer called \(host) on your network or in your ssh settings."
        case .untrusted: "Run “ssh \(host)” in Terminal once and accept its key, then try again."
        case .noKey: "Tokenglass can't ask for a password. Set up a key so that “ssh \(host)” works in Terminal without one, then try again."
        case .interrupted: "The connection to \(host) was lost. Try again."
        case .other(let s): s
        }
    }
}

/// Ends a running script from another thread.
public final class StopFlag: Sendable {
    private let value = Atomic(false)
    public init() {}
    public var isSet: Bool { value.load(ordering: .relaxed) }
    public func set() { value.store(true, ordering: .relaxed) }
}

/// Runs a script on another computer. `ssh` does the connecting, with the user's own settings and keys.
public struct RemoteShell: Sendable {
    let executable: String
    let arguments: [String]
    var environment: [String: String]?
    var stop: StopFlag?

    init(executable: String, arguments: [String], environment: [String: String]? = nil) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
    }

    /// Never asks anything, opens no tunnels and hands out no keys. The script goes to `sh`, whatever the login shell is.
    public init(host: String) {
        self.init(executable: "/usr/bin/ssh", arguments: [
            "-T", "-C", "-a", "-x", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10",
            "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=3",
            "-o", "ClearAllForwardings=yes", "-o", "ControlMaster=no", "-o", "RemoteCommand=none", "--", host, "sh"])
    }

    /// Where `ssh` would connect for this address, without connecting.
    public static func target(of host: String) -> String? {
        var out = Data()
        let ssh = RemoteShell(executable: "/usr/bin/ssh", arguments: ["-G", "--", host])
        guard (try? ssh.run("", timeout: 5, output: { out.append($0) })) != nil else { return nil }
        let lines = String(decoding: out, as: UTF8.self).split(separator: "\n")
        let parts = ["user ", "hostname ", "port "].map { k in lines.first { $0.hasPrefix(k) }?.dropFirst(k.count).lowercased() ?? "" }
        return parts.joined(separator: " ")
    }

    /// Blocks until the script ends. `output` gets its standard output in pieces; an error it throws stops the script.
    /// One loop serves all three pipes and the deadline: helper blocks on a shared queue may never get a thread.
    func run(_ script: String, timeout: TimeInterval, output: (Data) throws -> Void) throws {
        let p = Process(), pipes = [Pipe(), Pipe(), Pipe()]
        p.executableURL = URL(filePath: executable)
        p.arguments = arguments
        if let environment { p.environment = environment }
        (p.standardInput, p.standardOutput, p.standardError) = (pipes[0], pipes[1], pipes[2])
        let input = pipes[0].fileHandleForWriting, ends = [input, pipes[1].fileHandleForReading, pipes[2].fileHandleForReading]
        for h in ends { _ = fcntl(h.fileDescriptor, F_SETFL, fcntl(h.fileDescriptor, F_GETFL) | O_NONBLOCK) }
        // ssh may quit before it reads the script; without this the signal would end the app.
        _ = fcntl(input.fileDescriptor, F_SETNOSIGPIPE, 1)
        try p.run()

        let deadline = ContinuousClock.now + .seconds(timeout)
        var rest = Data(script.utf8), message = Data()
        // A negative descriptor is done; `poll` skips it.
        var fds = zip(ends, [POLLOUT, POLLIN, POLLIN]).map { pollfd(fd: $0.fileDescriptor, events: Int16($1), revents: 0) }
        do {
            // ssh can close its output and still write errors or hang, so the loop also waits for its end.
            while fds[1].fd >= 0 || p.isRunning {
                if stop?.isSet == true { throw CancellationError() }
                guard ContinuousClock.now < deadline else { throw RemoteFailure.timedOut }
                guard poll(&fds, 3, fds[1].fd >= 0 ? 200 : 10) > 0 else { continue }
                if fds[0].revents != 0 {
                    let n = rest.withUnsafeBytes { write(fds[0].fd, $0.baseAddress, $0.count) }
                    if n > 0 { rest = Data(rest.dropFirst(n)) }
                    if rest.isEmpty || (n < 0 && errno != EAGAIN && errno != EINTR) {
                        fds[0].fd = -1
                        try? input.close()
                    }
                }
                if fds[1].revents != 0 {
                    let d = Self.read(&fds[1])
                    if !d.isEmpty { try autoreleasepool { try output(d) } }
                }
                if fds[2].revents != 0 {
                    message.append(Self.read(&fds[2]))
                    // Only its end is used.
                    if message.count > 1 << 16 { message = Data(message.suffix(4096)) }
                }
            }
        } catch {
            p.terminate()
            throw error
        }
        guard p.terminationStatus != 0 else { return }
        while fds[2].fd >= 0, poll(&fds[2], 1, 0) > 0 { message.append(Self.read(&fds[2])) }
        throw RemoteFailure(String(decoding: message.suffix(4096), as: UTF8.self))
    }

    /// What is there now; marks the pipe done at its end.
    private static func read(_ p: inout pollfd) -> Data {
        var d = Data(count: 1 << 16)
        let n = d.withUnsafeMutableBytes { Darwin.read(p.fd, $0.baseAddress, $0.count) }
        if n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR) { p.fd = -1 }
        return n > 0 ? d.prefix(n) : Data()
    }
}
