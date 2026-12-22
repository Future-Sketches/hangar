import Foundation

/// Counts CLI calls that timed out one after another. AeroSpace 0.22 is known to hang after a display
/// is disconnected: it is still running, but it doesn't answer. Two in a row means «not responding»;
/// any call that gets an answer (even an error exit) clears it.
public final class CLIHealth: @unchecked Sendable {
    public static let threshold = 2

    private let lock = NSLock()
    private var streak = 0
    private var changed: (@Sendable (Bool) -> Void)?

    public init() {}

    public var isHung: Bool { lock.withLock { streak >= Self.threshold } }

    /// Called (on whatever thread the call finished) when the state flips: true = now hung.
    public func onChange(_ f: @escaping @Sendable (Bool) -> Void) { lock.withLock { changed = f } }

    func recordTimeout() {
        let (flip, f): (Bool, (@Sendable (Bool) -> Void)?) = lock.withLock {
            streak += 1
            return (streak == Self.threshold, changed)
        }
        if flip {
            DiagLog.shared.log("health", "AeroSpace isn't responding: \(Self.threshold) calls timed out in a row. Writes and auto-switching paused")
            f?(true)
        }
    }

    func recordAnswer() {
        let (flip, f): (Bool, (@Sendable (Bool) -> Void)?) = lock.withLock {
            let was = streak >= Self.threshold
            streak = 0
            return (was, changed)
        }
        if flip {
            DiagLog.shared.log("health", "AeroSpace answered again. Writes and auto-switching resume")
            f?(false)
        }
    }
}

/// While AeroSpace is not responding, anything that changes things is refused without being tried
/// (it would only hang for the whole timeout again). Looks still go through: one that is answered
/// is what ends the pause.
public struct HangGuardRunner: CommandRunner {
    private let inner: CommandRunner
    public let health: CLIHealth

    public init(_ inner: CommandRunner, health: CLIHealth) {
        self.inner = inner
        self.health = health
    }

    public func run(_ args: [String]) async throws -> CommandResult {
        if health.isHung && !CLICommand.isRead(args) {
            DiagLog.shared.log("health", "refused while AeroSpace isn't responding: \(args.joined(separator: " "))")
            throw CLIError.timedOut
        }
        do {
            let r = try await inner.run(args)
            health.recordAnswer()
            return r
        } catch CLIError.timedOut {
            health.recordTimeout()
            throw CLIError.timedOut
        }
    }
}

/// Asks AeroSpace «are you there?» with backoff, but only while it is not responding, so that the
/// pause ends by itself even when nobody opens the window. Idle and healthy: no timer, no process.
public actor HangRecovery {
    private let health: CLIHealth
    private let probe: @Sendable () async -> Void
    private let backoff: Backoff
    private var task: Task<Void, Never>?

    public init(health: CLIHealth, backoff: Backoff = Backoff(), probe: @escaping @Sendable () async -> Void) {
        self.health = health
        self.backoff = backoff
        self.probe = probe
    }

    /// Call when the health flips. Starts the probing when hung; it ends itself when AeroSpace answers.
    public func hungChanged(_ hung: Bool) {
        guard hung, task == nil else { return }
        task = Task { await self.loop() }
    }

    private func loop() async {
        var attempt = 0
        while health.isHung && !Task.isCancelled {
            try? await Task.sleep(for: backoff.delay(attempt: attempt))
            attempt += 1
            if !health.isHung { break }
            await probe()
        }
        task = nil
    }

    public func stop() { task?.cancel(); task = nil }
}
