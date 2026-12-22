import Foundation

public enum CLICommand {
    /// Commands that only look. Everything else is treated as a write (it changes windows, focus or config).
    /// `reload-config` only counts as a look with `--dry-run`.
    public static func isRead(_ args: [String]) -> Bool {
        guard let first = args.first else { return true }
        switch first {
        case "--version", "list-monitors", "list-workspaces", "list-windows", "list-modes", "list-apps", "subscribe": return true
        case "config": return args.allSatisfy { $0 != "--set" }
        case "reload-config": return args.contains("--dry-run")
        default: return false
        }
    }
}

/// Writes what the CLI was asked and what it said into the diagnostics log. Looks that succeed are
/// not logged (the map reads four of them every refresh); actions and any failure are.
public struct LoggedRunner: CommandRunner {
    private let inner: CommandRunner
    private let log: DiagLog

    public init(_ inner: CommandRunner, log: DiagLog = .shared) {
        self.inner = inner
        self.log = log
    }

    public func run(_ args: [String]) async throws -> CommandResult {
        let t0 = ContinuousClock.now
        func ms() -> Int {
            let d = (ContinuousClock.now - t0).components
            return Int(d.seconds * 1000 + d.attoseconds / 1_000_000_000_000_000)
        }
        do {
            let r = try await inner.run(args)
            if !CLICommand.isRead(args) || r.exitCode != 0 {
                let err = r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                log.log("cli", "\(args.joined(separator: " ")) rc=\(r.exitCode) \(ms()) ms" + (err.isEmpty ? "" : " stderr=\(err)"))
            }
            return r
        } catch {
            log.log("cli", "\(args.joined(separator: " ")) threw \(error) after \(ms()) ms")
            throw error
        }
    }
}
