import CryptoKit
import Foundation

/// SHA-256 hex of the text's UTF-8 bytes.
public func configHash(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}

public enum WriteOutcome: Equatable, Sendable {
    case applied
    case unchanged
    case rejected(reason: String)
    case changedOnDisk
    case aeroSpaceUnavailable
    /// AeroSpace is running but has stopped answering: nothing was written.
    case notResponding
    /// The file is written and passed AeroSpace's dry-run, but the real reload never answered.
    case appliedNotConfirmed
}

/// The only thing that writes the live config. A candidate is written only when AeroSpace
/// is up, kept only when AeroSpace's own dry-run accepts it, and always has a backup.
public actor SafeWriter {
    private let configURL: URL
    private let backups: BackupStore
    private let runner: CommandRunner
    public private(set) var lastWrittenHash: String?

    private let health: CLIHealth?

    public init(configURL: URL, backups: BackupStore, runner: CommandRunner, health: CLIHealth? = nil) {
        self.health = health
        // Write through a symlinked dotfile instead of replacing the link with a file.
        self.configURL = configURL.resolvingSymlinksInPath()
        self.backups = backups
        self.runner = runner
    }

    private func readCurrent() throws -> String {
        guard FileManager.default.fileExists(atPath: configURL.path) else { return "" }
        return try String(contentsOf: configURL, encoding: .utf8)
    }

    private func write(_ text: String) throws {
        try Data(text.utf8).write(to: configURL, options: .atomic)
    }

    public func apply(_ newText: String, expectingCurrentHash: String) async -> WriteOutcome {
        let outcome = await applyChecked(newText, expectingCurrentHash: expectingCurrentHash)
        DiagLog.shared.log("write", "config \(configURL.lastPathComponent): \(outcome)")
        return outcome
    }

    private func applyChecked(_ newText: String, expectingCurrentHash: String) async -> WriteOutcome {
        if health?.isHung == true { return .notResponding }
        let current: String
        do { current = try readCurrent() } catch {
            return .rejected(reason: "Couldn't read the AeroSpace config file.")
        }
        guard configHash(current) == expectingCurrentHash else { return .changedOnDisk }
        if newText == current { return .unchanged }

        // AeroSpace must be up: never edit blind.
        guard let probe = try? await runner.run(["list-monitors", "--count"]), probe.exitCode == 0 else {
            return .aeroSpaceUnavailable
        }

        // The probe can take seconds: look again right before the backup and the write (no await
        // from here to the write), so an edit made meanwhile is never overwritten.
        guard let again = try? readCurrent(), configHash(again) == expectingCurrentHash else { return .changedOnDisk }

        let backup: URL
        let fresh: Bool
        do { (backup, fresh) = try backups.saveIfNew(again) } catch {
            DiagLog.shared.log("write", "backup failed: \(error)")
            return .rejected(reason: "Couldn't make a backup, so nothing was changed.")
        }
        DiagLog.shared.log("write", "backup \(backup.lastPathComponent) \(fresh ? "made" : "already held this text")")
        do { try write(newText) } catch {
            if fresh { try? backups.discard(backup) }
            return .rejected(reason: "Couldn't write the config file.")
        }

        // Put the old text back only if the file is still exactly what we wrote: otherwise
        // someone edited it meanwhile, and that edit wins.
        func restore() {
            if let now = try? readCurrent(), configHash(now) == configHash(newText) { try? write(current) }
        }

        // A rejected write leaves no new backup behind (when the file is back as it was).
        func dropBackup() {
            if fresh, let now = try? readCurrent(), now == again { try? backups.discard(backup) }
        }

        let dry: CommandResult
        do { dry = try await runner.run(["reload-config", "--dry-run", "--no-gui"]) } catch {
            restore()
            dropBackup()
            return .aeroSpaceUnavailable
        }
        if dry.exitCode != 0 {
            restore()
            dropBackup()
            let text = (dry.stdout.isEmpty ? dry.stderr : dry.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            return .rejected(reason: text)
        }

        // The dry-run passed, so a reload that times out may still have loaded the file: ask once more,
        // and if it stays silent keep the validated file and say it wasn't confirmed.
        var unconfirmed = false
        for attempt in 0..<2 {
            do {
                let reload = try await runner.run(["reload-config", "--no-gui"])
                if reload.exitCode != 0 {
                    restore()
                    dropBackup()
                    let text = (reload.stdout.isEmpty ? reload.stderr : reload.stdout)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    return .rejected(reason: text)
                }
                unconfirmed = false
                break
            } catch {
                unconfirmed = true
                if attempt == 0 { continue }
            }
        }
        try? backups.rotate()
        lastWrittenHash = configHash(newText)
        return unconfirmed ? .appliedNotConfirmed : .applied
    }

    /// Reads the newest backup's UTF-8 text without mutating anything.
    public func latestBackupText() -> String? {
        guard let url = try? backups.latest() else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Restores the newest backup. Note: the undo is itself a change with its own backup,
    /// so undoing twice toggles between the two states.
    public func undoLast() async -> WriteOutcome {
        guard let text = latestBackupText(),
              let current = try? readCurrent()
        else { return .unchanged }
        return await apply(text, expectingCurrentHash: configHash(current))
    }
}
