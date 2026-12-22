import AppKit
import CompanionCore

/// `Hangar --selftest`: one line per check, exit 1 if any failed. Reads only; never starts the UI,
/// the log, the watcher or the writer.
@MainActor
enum SelfTestCommand {
    private final class Result: @unchecked Sendable { var checks: [SelfTestCheck] = [] }

    static func run() -> Never {
        let screens = DisplayWatcher.currentFingerprint() // main-actor only, so read it before going off it
        let installation = AeroSpaceInstallation.detectLive {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(AppInfo.supportDirName)
        let runner = ProcessRunner(binary: ProcessRunner.resolveBinary())
        let done = DispatchSemaphore(value: 0)
        let result = Result()
        let updateInfo = UpdateBundleInfo.fromBundle(.main)
        Task.detached {
            result.checks = await SelfTest.run(
                runner: runner,
                supportDir: support,
                screens: screens,
                macOSShortcuts: LiveSymbolicHotKeysBackend(),
                installation: installation,
                updateInfo: updateInfo
            )
            done.signal()
        }
        done.wait()
        for c in result.checks { print(c.line) }
        let failed = result.checks.filter { !$0.passed }.count
        print(failed == 0 ? "OK: \(result.checks.count) checks passed" : "FAILED: \(failed) of \(result.checks.count) checks")
        fflush(stdout)
        exit(failed == 0 ? 0 : 1)
    }
}
