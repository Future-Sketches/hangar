import Foundation

/// How many CLI processes this app has started (for the log line that shows what a refresh costs).
public final class ProcessCounter: @unchecked Sendable {
    public static let shared = ProcessCounter()
    private let lock = NSLock()
    private var n = 0
    func bump() { lock.withLock { n += 1 } }
    public var count: Int { lock.withLock { n } }
}

public struct ProcessRunner: CommandRunner {
    private let binary: URL?
    private let timeout: Duration

    public init(binary: URL? = nil, timeout: Duration = .seconds(5)) {
        self.binary = binary
        self.timeout = timeout
    }

    /// Explicit binary, else `aerospace` from PATH, else known Homebrew / app bundle paths.
    public static func resolveBinary() -> URL {
        if let found = AeroSpaceInstallation.detectLive().cliPath {
            return URL(fileURLWithPath: found)
        }
        return URL(fileURLWithPath: "/opt/homebrew/bin/aerospace")
    }

    public func run(_ args: [String]) async throws -> CommandResult {
        let exe = binary ?? Self.resolveBinary()
        guard FileManager.default.isExecutableFile(atPath: exe.path) else { throw CLIError.notInstalled }
        let timeoutSeconds = Double(timeout.components.seconds)
            + Double(timeout.components.attoseconds) / 1e18
        return try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global().async {
                cont.resume(with: Result { try Self.runBlocking(exe, args, timeout: timeoutSeconds) })
            }
        }
    }

    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func set(_ d: Data) { lock.lock(); data = d; lock.unlock() }
        func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
    }

    private static func runBlocking(_ exe: URL, _ args: [String], timeout: Double) throws -> CommandResult {
        let process = Process()
        process.executableURL = exe
        process.arguments = args
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        ProcessCounter.shared.bump()
        do { try process.run() } catch { throw CLIError.notInstalled }

        // Read both pipes concurrently so a full pipe never blocks the child.
        let outBox = Collector(), errBox = Collector()
        let group = DispatchGroup()
        for (pipe, box) in [(out, outBox), (err, errBox)] {
            group.enter()
            DispatchQueue.global().async {
                box.set((try? pipe.fileHandleForReading.readToEnd()) ?? Data())
                group.leave()
            }
        }
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if finished.wait(timeout: .now() + 1) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            _ = group.wait(timeout: .now() + 1)
            throw CLIError.timedOut
        }
        group.wait()
        return CommandResult(
            stdout: String(decoding: outBox.get(), as: UTF8.self),
            stderr: String(decoding: errBox.get(), as: UTF8.self),
            exitCode: process.terminationStatus)
    }
}
