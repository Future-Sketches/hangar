import Foundation

/// Long-lived `aerospace subscribe --all`. The stream finishes when the process exits (AeroSpace quit
/// or crashed), when the consumer stops iterating, or on `cancel()`. Starting it again, and when, is
/// the caller's call (`LiveSync` backs off instead of respawning every second).
public final class EventStream: Sendable {
    private let binary: URL
    private let state = State()

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var cancelled = false
        var process: Process?
        var lifeline: Pipe?
        func setProcess(_ p: Process?, lifeline l: Pipe?) { lock.withLock { process = p; lifeline = l } }
        /// Closing the lifeline makes the wrapper kill `subscribe` and exit.
        func cutLifeline() { lock.withLock { try? lifeline?.fileHandleForWriting.close(); lifeline = nil } }
        func cancel() {
            lock.withLock { cancelled = true }
            cutLifeline()
        }
        var isCancelled: Bool { lock.withLock { cancelled } }
    }

    /// $0 is the aerospace binary. The wrapper gives its stdout to `subscribe` only, so the stream
    /// ends as soon as `subscribe` exits; then the caller cuts the lifeline and the wrapper exits too.
    static let wrapper = #""$0" subscribe --all </dev/null & c=$!; exec >/dev/null; read _; kill $c 2>/dev/null; wait $c"#

    public init(binary: URL) {
        self.binary = binary
    }

    public func cancel() { state.cancel() }

    public func events() -> AsyncStream<AeroEvent> {
        let binary = binary
        let state = state
        return AsyncStream { continuation in
            let thread = Thread {
                if !state.isCancelled {
                    // `subscribe` doesn't notice when we die, and orphans live on (one ran 3 h after
                    // an app restart). A small sh wrapper holds a pipe from us: when we quit, crash or
                    // cancel, the pipe closes, `read` returns and it kills `subscribe`. No polling.
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: "/bin/sh")
                    process.arguments = ["-c", Self.wrapper, binary.path]
                    let out = Pipe()
                    let lifeline = Pipe()
                    process.standardOutput = out
                    process.standardError = FileHandle.nullDevice
                    process.standardInput = lifeline
                    state.setProcess(process, lifeline: lifeline)
                    ProcessCounter.shared.bump()
                    if (try? process.run()) != nil {
                        var buffer = Data()
                        while case let chunk = out.fileHandleForReading.availableData, !chunk.isEmpty {
                            buffer.append(chunk)
                            while let nl = buffer.firstIndex(of: 0x0A) {
                                let lineData = buffer[buffer.startIndex..<nl]
                                buffer.removeSubrange(buffer.startIndex...nl)
                                if let event = AeroEvent.parse(line: String(decoding: lineData, as: UTF8.self)) {
                                    continuation.yield(event)
                                }
                            }
                        }
                        state.cutLifeline()
                        process.waitUntilExit()
                    }
                    state.setProcess(nil, lifeline: nil)
                }
                continuation.finish()
            }
            thread.qualityOfService = .utility
            thread.start()
            continuation.onTermination = { _ in state.cancel() }
        }
    }
}
