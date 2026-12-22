import Testing
@testable import CompanionCore

@Suite struct AeroSpaceHealthTests {
    @Test func installationProbeChecksPathKnownCLIsAndStandardApp() {
        let none = AeroSpaceInstallation.detect(
            pathEnv: "/usr/bin:/bin",
            isExecutable: { _ in false },
            appExists: { _ in false }
        )
        #expect(!none.isInstalled)
        #expect(none.cliPath == nil)
        #expect(none.appPath == nil)

        let cliInHomebrew = AeroSpaceInstallation.detect(
            pathEnv: "/usr/bin",
            isExecutable: { $0 == "/opt/homebrew/bin/aerospace" },
            appExists: { _ in false }
        )
        #expect(cliInHomebrew.isInstalled)
        #expect(cliInHomebrew.cliPath == "/opt/homebrew/bin/aerospace")

        let cliInUsrLocal = AeroSpaceInstallation.detect(
            pathEnv: "",
            isExecutable: { $0 == "/usr/local/bin/aerospace" },
            appExists: { _ in false }
        )
        #expect(cliInUsrLocal.isInstalled)
        #expect(cliInUsrLocal.cliPath == "/usr/local/bin/aerospace")

        let appOnly = AeroSpaceInstallation.detect(
            pathEnv: "",
            isExecutable: { _ in false },
            appExists: { $0 == "/Applications/AeroSpace.app" }
        )
        #expect(appOnly.isInstalled)
        #expect(appOnly.cliPath == nil)
        #expect(appOnly.appPath == "/Applications/AeroSpace.app")

        let fromBundleLookup = AeroSpaceInstallation.detect(
            pathEnv: "",
            isExecutable: { _ in false },
            appExists: { $0 == "/Users/tester/Applications/AeroSpace.app" },
            bundleAppPath: { $0 == AeroSpaceInstallation.appBundleId ? "/Users/tester/Applications/AeroSpace.app" : nil }
        )
        #expect(fromBundleLookup.isInstalled)
        #expect(fromBundleLookup.appPath == "/Users/tester/Applications/AeroSpace.app")
    }

    @Test func evaluatesEveryDistinctHealthState() {
        let absent = AeroSpaceInstallation.Probe(cliPath: nil, appPath: nil)
        let present = AeroSpaceInstallation.Probe(cliPath: "/opt/homebrew/bin/aerospace", appPath: "/Applications/AeroSpace.app")

        #expect(AeroSpaceHealth.evaluate(installation: absent, isHung: false, error: CLIError.notInstalled) == .notInstalled)
        #expect(AeroSpaceHealth.evaluate(installation: present, isHung: false, error: CLIError.notInstalled) == .notRunning)
        #expect(AeroSpaceHealth.evaluate(installation: present, isHung: false, error: CLIError.notRunning("down")) == .notRunning)
        #expect(AeroSpaceHealth.evaluate(installation: present, isHung: true) == .notResponding)
        #expect(AeroSpaceHealth.evaluate(installation: present, isHung: false, error: CLIError.timedOut) == .notResponding)
        #expect(AeroSpaceHealth.evaluate(installation: present, isHung: false, version: SemVer(0, 21, 3)) == .ok)

        let tooOld = AeroSpaceHealth.evaluate(installation: present, isHung: false, version: SemVer(0, 18, 0))
        if case .readOnly(let msg) = tooOld {
            #expect(msg.contains("0.18.0"))
            #expect(msg.contains(AppStatus.minimumSupportedVersion.description))
        } else {
            Issue.record("Expected .readOnly for version below minimum, got \(tooOld)")
        }
    }

    @Test func welcomeGateBlocksStepOneUntilAeroSpaceAnswers() {
        #expect(AeroSpaceHealth.canContinueWelcome(from: .welcome, status: .notInstalled) == false)
        #expect(AeroSpaceHealth.canContinueWelcome(from: .welcome, status: .notRunning) == false)
        #expect(AeroSpaceHealth.canContinueWelcome(from: .welcome, status: .notResponding) == false)
        #expect(AeroSpaceHealth.canContinueWelcome(from: .welcome, status: .ok) == true)
        #expect(AeroSpaceHealth.canContinueWelcome(from: .welcome, status: .readOnly("too old")) == true)
        #expect(AeroSpaceHealth.canContinueWelcome(from: .surfaces, status: .notRunning) == true)
    }

    @Test func selfTestSummariesNameEachState() {
        #expect(AeroSpaceHealth.selfTestSummary(for: .ok, version: SemVer(0, 21, 3)).contains("running"))
        #expect(AeroSpaceHealth.selfTestSummary(for: .notInstalled).contains("not installed"))
        #expect(AeroSpaceHealth.selfTestSummary(for: .notInstalled).contains(AeroSpaceInstallation.brewInstallCommand))
        #expect(AeroSpaceHealth.selfTestSummary(for: .notRunning).contains("installed, not running"))
        #expect(AeroSpaceHealth.selfTestSummary(for: .notResponding).contains("not responding"))
        #expect(AeroSpaceHealth.selfTestSummary(for: .readOnly("needs 0.20.0")).contains("needs 0.20.0"))
    }
}
