import Foundation
import Darwin
import ProcessBridge

public struct ProcessRequest: Sendable {
    public let executable: URL
    public let arguments: [String]
    public let environment: [String: String]
    public let directory: URL?
    public let timeout: TimeInterval
    public let outputLimit: Int
    public let captureStdout: Bool
    public init(_ executable: URL, _ arguments: [String], environment: [String: String] = [:], directory: URL? = nil, timeout: TimeInterval = 3600, outputLimit: Int = 8 * 1024 * 1024, captureStdout: Bool = true) { self.executable = executable; self.arguments = arguments; self.environment = environment; self.directory = directory; self.timeout = timeout; self.outputLimit = outputLimit; self.captureStdout = captureStdout }
}
public struct ProcessResult: Sendable {
    public let status: Int32
    public let stdout: Data
    public let stderr: Data
    public let truncated: Bool
    public var text: String { String(decoding: stdout, as: UTF8.self) }
    public func checked() throws -> ProcessResult { guard status == 0 else { throw AppFailure.process(Diagnostics.redact(String(decoding: stderr.suffix(4096), as: UTF8.self))) }; guard !truncated else { throw AppFailure.oversized }; return self }
}
public enum ProcessChannel: Sendable { case stdout, stderr }
public typealias ProcessOutput = @Sendable (ProcessChannel, Data) -> Void
public protocol ProcessRunning: Sendable {
    func run(_ request: ProcessRequest, output: ProcessOutput?) async throws -> ProcessResult
    func cancelAll() async
}
private final class RunControl: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    func cancel() { lock.withLock { cancelled = true } }
    var isCancelled: Bool { lock.withLock { cancelled } }
}
/// Native process groups avoid the Foundation.Process child-tree race. All pipe/wait work runs off the main actor.
public final class ProcessRunner: ProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var active: [UUID: RunControl] = [:]
    public init() {}
    public var activeCount: Int { lock.withLock { active.count } }
    public func cancelAll() async {
        lock.withLock { active.values.forEach { $0.cancel() } }
        while activeCount > 0 { try? await Task.sleep(for: .milliseconds(20)) }
    }
    public func run(_ request: ProcessRequest, output: ProcessOutput? = nil) async throws -> ProcessResult {
        let id = UUID(), control = RunControl()
        lock.withLock { active[id] = control }
        defer { _ = lock.withLock { active.removeValue(forKey: id) } }
        return try await withTaskCancellationHandler {
            if Task.isCancelled { control.cancel() }
            return try await Task.detached(priority: .utility) { try Self.execute(request, control, output) }.value
        } onCancel: { control.cancel() }
    }
    private static func execute(_ r: ProcessRequest, _ control: RunControl, _ output: ProcessOutput?) throws -> ProcessResult {
        guard r.executable.path.hasPrefix("/"), !r.arguments.contains(where: { $0.contains("\0") }) else { throw AppFailure.process("Invalid process arguments.") }
        if control.isCancelled { throw CancellationError() }
        var out: [Int32] = [0,0], err: [Int32] = [0,0]
        guard pipe(&out) == 0 else { throw AppFailure.process("Cannot open stdout pipe.") }
        guard pipe(&err) == 0 else { close(out[0]); close(out[1]); throw AppFailure.process("Cannot open stderr pipe.") }
        for fd in out + err { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
        var readOpen = [true, true]
        defer { if readOpen[0] { close(out[0]) }; if readOpen[1] { close(err[0]) } }
        var env = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8", "HOME": FileManager.default.homeDirectoryForCurrentUser.path]
        env.merge(r.environment) { _, new in new }
        let args = ([r.executable.path] + r.arguments).map { strdup($0) }
        let vars = env.sorted { $0.key < $1.key }.map { strdup("\($0.key)=\($0.value)") }
        defer { args.forEach { free($0) }; vars.forEach { free($0) } }
        var argv = args + [nil], envp = vars + [nil], pid: pid_t = 0
        let result = md_spawn(r.executable.path, &argv, &envp, r.directory?.path, out[1], err[1], out[0], err[0], &pid)
        close(out[1]); close(err[1])
        guard result == 0 else { throw AppFailure.process("Cannot launch \(r.executable.lastPathComponent): \(String(cString: strerror(result)))") }
        for fd in [out[0], err[0]] { _ = fcntl(fd, F_SETFL, O_NONBLOCK) }
        let start = Date()
        var termination: Date?, timedOut = false, exceeded = false, exited = false
        var status: Int32 = 0, buffers = [Data(), Data()]
        var chunk = [UInt8](repeating: 0, count: 32 * 1024)
        while !exited || readOpen.contains(true) {
            if termination == nil && (control.isCancelled || Date().timeIntervalSince(start) > r.timeout || exceeded) {
                timedOut = !control.isCancelled && !exceeded
                termination = Date(); kill(-pid, SIGTERM)
            }
            if let termination, Date().timeIntervalSince(termination) > 0.3 { kill(-pid, SIGKILL) }
            for (i, fd) in [out[0], err[0]].enumerated() where readOpen[i] {
                // Bounded work per pipe guarantees a flooding stderr cannot starve stdout or cancellation.
                for _ in 0..<8 {
                    let n = read(fd, &chunk, chunk.count)
                    if n > 0 {
                        let data = Data(chunk.prefix(n)); output?(i == 0 ? .stdout : .stderr, data)
                        if i == 0 && !r.captureStdout { continue }
                        let remaining = max(0, r.outputLimit - buffers[i].count)
                        buffers[i].append(data.prefix(remaining))
                        if n > remaining { exceeded = true }
                    } else { if n == 0 { close(fd); readOpen[i] = false }; break }
                }
            }
            if !exited && waitpid(pid, &status, WNOHANG) == pid { exited = true; kill(-pid, SIGTERM); if termination == nil { termination = Date() } }
            if exited, let termination, Date().timeIntervalSince(termination) > 0.6 {
                kill(-pid, SIGKILL)
                for (i, fd) in [out[0], err[0]].enumerated() where readOpen[i] { close(fd); readOpen[i] = false }
            }
            if !exited || readOpen.contains(true) { usleep(10_000) }
        }
        kill(-pid, SIGKILL)
        if control.isCancelled { throw CancellationError() }
        if timedOut { throw AppFailure.timedOut }
        if exceeded { throw AppFailure.oversized }
        let code: Int32 = (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
        return ProcessResult(status: code, stdout: buffers[0], stderr: buffers[1], truncated: exceeded)
    }
}
public enum Diagnostics {
    public static func stripANSI(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{001B}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
    }
    public static func redact(_ s: String) -> String {
        var result = stripANSI(s)
        result = result.replacingOccurrences(of: "https?://[^\\s\\\"<>]+", with: "[URL redacted]", options: .regularExpression)
        result = result.replacingOccurrences(of: "(?im)(cookie|authorization|password|token|profile)[^\\n]*", with: "[sensitive detail redacted]", options: .regularExpression)
        return String(result.prefix(4096))
    }
}
