import Testing
@testable import CompanionCore

struct AppSupportTests {
    @Test func downErrorsSplitNotInstalledAndNotRunning() {
        #expect(AppStatus.from(error: CLIError.notRunning("x")) == .notRunning)
        #expect(AppStatus.from(error: CLIError.timedOut) == nil) // one timeout is no status; two in a row is (CLIHealth)
        #expect(AppStatus.from(error: CLIError.notInstalled, isInstalled: false) == .notInstalled)
        #expect(AppStatus.from(error: CLIError.notInstalled, isInstalled: true) == .notRunning)
    }

    @Test func otherErrorsKeepStatusUnknown() {
        #expect(AppStatus.from(error: CLIError.failed(CommandResult())) == nil)
    }

    @Test func unknownMajorAndBelowMinimumAreReadOnly() {
        #expect(AppStatus.forVersion(SemVer(0, 21, 3)) == .ok)
        #expect(AppStatus.forVersion(AppStatus.minimumSupportedVersion) == .ok)
        #expect(AppStatus.forVersion(SemVer(1, 0, 0)) == .readOnly("AeroSpace 1.0.0 is newer than this app knows. Showing the map only."))
        let older = AppStatus.forVersion(SemVer(0, 19, 9))
        if case .readOnly(let msg) = older {
            #expect(msg.contains(AppStatus.minimumSupportedVersion.description))
        } else {
            Issue.record("Expected readOnly for 0.19.9, got \(older)")
        }
    }

    @Test func coalescerRunsOncePerBurst() async throws {
        let counter = Counter()
        let c = RefreshCoalescer(interval: .milliseconds(30)) { await counter.bump() }
        for _ in 0..<10 { await c.trigger() }
        try await Task.sleep(for: .milliseconds(200))
        #expect(await counter.value == 1)
        await c.trigger()
        try await Task.sleep(for: .milliseconds(200))
        #expect(await counter.value == 2)
    }
}

actor Counter {
    var value = 0
    func bump() { value += 1 }
}
