import Testing
@testable import CompanionCore

@Suite struct SelfTestTests {
    struct Env {
        let dir = makeTempDir()
        let runner = FakeRunner()
        var config: FileURL { child(dir, "aerospace.toml") }
        var support: FileURL { child(dir, "support") }

        init() throws {
            let r = runner
            r.set(["--version"], CommandResult(stdout: try fixture("version.txt")))
            r.set(["list-monitors", "--json"], CommandResult(stdout: try fixture("monitors-3.json")))
            r.set(["list-workspaces", "--all", "--json", "--format", AeroSpaceClient.workspacesFormat],
                  CommandResult(stdout: try fixture("workspaces.json")))
            r.set(["list-windows", "--all", "--json", "--format", AeroSpaceClient.windowsFormat],
                  CommandResult(stdout: try fixture("windows.json")))
            r.set(["list-windows", "--focused", "--json", "--format", "%{window-id}"], CommandResult(stdout: "[{\"window-id\": 3}]"))
            r.set(["config", "--config-path"], CommandResult(stdout: config.path + "\n"))
            r.set(["config", "--get", "mode", "--keys"], CommandResult(stdout: "main\nsplit\n"))
            r.set(["config", "--get", "mode.main.binding", "--json"], CommandResult(stdout: "{\"alt-h\": \"focus left\"}"))
            r.set(["config", "--get", "mode.split.binding", "--json"], CommandResult(stdout: try fixture("binding-split.json")))
            writeFile(try fixture("aerospace-sample.toml"), to: config)
        }
    }

    static let screens = ScreenFingerprint(displays: [DisplayIdentity(vendor: 0x610, model: 3, serial: 0, name: "Built-in")])

    @Test func everyCheckPassesAgainstALiveLookingAeroSpace() async throws {
        let env = try Env()
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        for c in checks { #expect(c.passed, Comment(rawValue: c.line)) }
        #expect(checks.map(\.name) == ["aerospace health", "version and gate", "snapshot", "config path", "config parse", "config dry-run",
                                       "setups and state", "screens match a setup", "bindings main", "bindings split",
                                       "palette", "overview", "layout editor", "settings parse", "onboarding", "url scheme",
                                       "macos shortcuts", "updates"])
        #expect(checks[0].line.hasPrefix("PASS aerospace health — running (AeroSpace 0.21.3"))
        #expect(checks[1].line.hasPrefix("PASS version and gate — AeroSpace 0.21.3"))
    }

    @Test func theLivePaletteBuildsRowsAndFindsAFreeKey() async throws {
        let env = try Env()
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        let palette = try #require(checks.first { $0.name == "palette" })
        #expect(palette.passed)
        #expect(palette.detail.hasSuffix("key ⌃⌥⌘P"))
    }

    @Test func theLiveOverviewFindsAFreeKeyDistinctFromThePalette() async throws {
        let env = try Env()
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        let overview = try #require(checks.first { $0.name == "overview" })
        #expect(overview.passed)
        #expect(overview.detail.hasSuffix("key ⌃⌥⌘O"))
    }

    @Test func layoutEditorCheckBuildsMiniaturesAndCountsPersistentDesktopsReadOnly() async throws {
        let env = try Env()
        let before = dirSnapshot(env.dir)
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        let editor = try #require(checks.first { $0.name == "layout editor" })
        #expect(editor.passed)
        #expect(editor.detail.contains("miniature layouts"))
        #expect(editor.detail.contains("6 persistent desktops"))
        #expect(dirSnapshot(env.dir) == before)
    }

    @Test func settingsParseCheckCountsShortcutsAndAppRulesReadOnly() async throws {
        let env = try Env()
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        let settings = try #require(checks.first { $0.name == "settings parse" })
        #expect(settings.passed)
        #expect(settings.detail == "47 shortcuts in 3 modes, 20 app rules (0 custom)")
    }

    @Test func onboardingCheckBuildsLiveModesAndWelcomeReadOnly() async throws {
        let env = try Env()
        let before = dirSnapshot(env.dir)
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        let onboarding = try #require(checks.first { $0.name == "onboarding" })
        #expect(onboarding.passed)
        #expect(onboarding.detail.contains("4 screens"))
        #expect(onboarding.detail.contains("3 modes"))
        #expect(dirSnapshot(env.dir) == before)
    }

    @Test func urlSchemeCheckVerifiesRoundTripAndGuideReadOnly() async throws {
        let env = try Env()
        let before = dirSnapshot(env.dir)
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        let urlCheck = try #require(checks.first { $0.name == "url scheme" })
        #expect(urlCheck.passed)
        #expect(urlCheck.detail.contains("hangar://"))
        #expect(dirSnapshot(env.dir) == before)
    }

    @Test func macOSShortcutsCheckIsStrictlyReadOnlyAndReportsClashes() async throws {
        let env = try Env()
        let backend = FakeSymbolicHotKeysBackend(entries: [
            "118": makePlistEntryBytes(enabled: true, parameters: [49, 18, 262_144]), // Ctrl+1
        ])
        env.runner.set(["config", "--get", "mode.main.binding", "--json"], CommandResult(stdout: "{\"ctrl-1\": \"workspace 1\"}"))
        let before = dirSnapshot(env.dir)
        let checks = await SelfTest.run(
            runner: env.runner,
            supportDir: env.support,
            screens: Self.screens,
            macOSShortcuts: backend
        )
        let macCheck = try #require(checks.first { $0.name == "macos shortcuts" })
        #expect(macCheck.passed)
        #expect(macCheck.detail.contains("1 clashing"))
        #expect(backend.mutationCallCount == 0)
        #expect(dirSnapshot(env.dir) == before)
    }

    @Test func macOSShortcutsCheckReadsV2BackupWithAddedBindingsReadOnly() async throws {
        let env = try Env()
        let backupDir = child(env.support, "macos-shortcuts")
        createDir(backupDir)
        let b64 = try SymbolicHotKeyPlist.encodeEntry(enabled: false, parameters: [65_535, 123, 8_650_752]).base64EncodedString()
        let v2JSON = """
        {
          "addedAeroSpaceBindings": [
            { "command": "workspace --wrap-around prev", "key": "ctrl-left", "mode": "main", "sourceHotkeyIds": [79, 80] }
          ],
          "createdAt": "2026-12-21T12:00:00Z",
          "entries": [
            { "existedBefore": false, "hotkeyId": 79, "name": "Move left a space", "writtenPlistBase64": "\(b64)" }
          ],
          "schemaVersion": 2
        }
        """
        writeFile(v2JSON, to: child(backupDir, "active-backup.json"))
        let before = dirSnapshot(env.dir)
        let checks = await SelfTest.run(
            runner: env.runner,
            supportDir: env.support,
            screens: Self.screens,
            macOSShortcuts: FakeSymbolicHotKeysBackend()
        )
        let macCheck = try #require(checks.first { $0.name == "macos shortcuts" })
        #expect(macCheck.passed)
        #expect(macCheck.detail.contains("1 keys + 1 AeroSpace binding saved for restore"))
        #expect(dirSnapshot(env.dir) == before)
    }

    @Test func updatesCheckReportsConfiguredKeyAndMissingKeyReadOnly() async throws {
        let env = try Env()
        let before = dirSnapshot(env.dir)

        let configured = UpdateBundleInfo(
            feedURL: AppInfo.updateFeedURL,
            publicEDKey: UpdatePolicyTests.validKey,
            shortVersion: "0.2.0",
            buildVersion: "2",
            isAppBundle: true,
            hasSparkleFramework: true
        )
        let checksConfigured = await SelfTest.run(
            runner: env.runner,
            supportDir: env.support,
            screens: Self.screens,
            updateInfo: configured
        )
        let updateConfigured = try #require(checksConfigured.first { $0.name == "updates" })
        #expect(updateConfigured.passed)
        #expect(updateConfigured.detail.contains(AppInfo.updateFeedURL))
        #expect(updateConfigured.detail.contains("EdDSA public key configured"))

        let missingKey = UpdateBundleInfo(
            feedURL: AppInfo.updateFeedURL,
            publicEDKey: AppInfo.updatePublicEDKeyPlaceholder,
            shortVersion: "0.1.0",
            buildVersion: "1",
            isAppBundle: true,
            hasSparkleFramework: false
        )
        let checksMissing = await SelfTest.run(
            runner: env.runner,
            supportDir: env.support,
            screens: Self.screens,
            updateInfo: missingKey
        )
        let updateMissing = try #require(checksMissing.first { $0.name == "updates" })
        #expect(updateMissing.passed)
        #expect(updateMissing.detail.contains("SUPublicEDKey missing"))
        #expect(dirSnapshot(env.dir) == before)
    }

    @Test func updatesCheckFailsWhenFeedURLIsInvalid() async throws {
        let env = try Env()
        let brokenFeed = UpdateBundleInfo(
            feedURL: "http://insecure.example/appcast.xml",
            publicEDKey: UpdatePolicyTests.validKey,
            shortVersion: "0.2.0",
            buildVersion: "2",
            isAppBundle: true,
            hasSparkleFramework: true
        )
        let checks = await SelfTest.run(
            runner: env.runner,
            supportDir: env.support,
            screens: Self.screens,
            updateInfo: brokenFeed
        )
        let updateCheck = try #require(checks.first { $0.name == "updates" })
        #expect(!updateCheck.passed)
        #expect(updateCheck.detail.contains("HTTPS"))
    }

    @Test func itOnlyIssuesReadCommandsAndWritesNothing() async throws {
        let env = try Env()
        // a setup and a state already on disk, which must come out byte for byte the same
        let store = SetupStore(directory: env.support)
        try store.save([makeSetup("Laptop", Self.screens, text: "[gaps]\ninner.horizontal = 2\n")])
        var state = SwitcherState(); state.baseTablesStripped = true
        store.saveState(state)
        let before = dirSnapshot(env.dir)
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        #expect(!checks.isEmpty)
        #expect(!env.runner.calls.isEmpty)
        for call in env.runner.calls { #expect(CLICommand.isRead(call), Comment(rawValue: "not a read: \(call)")) }
        #expect(env.runner.calls.contains(["reload-config", "--dry-run", "--no-gui"]))
        #expect(!env.runner.calls.contains(["reload-config", "--no-gui"]))
        #expect(dirSnapshot(env.dir) == before, "nothing on disk may change")
        #expect(checks.first { $0.name == "setups and state" }?.detail.hasPrefix("1 setups") == true)
    }

    @Test func aMissingSupportFolderIsNotCreated() async throws {
        let env = try Env()
        _ = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        #expect(!fileNames(env.dir).contains("support"))
    }

    @Test func aTimeoutFailsTheCheckAndTheRestStillRun() async throws {
        let env = try Env()
        env.runner.set(["list-monitors", "--json"], error: .timedOut)
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        let snapshot = checks.first { $0.name == "snapshot" }
        #expect(snapshot?.passed == false)
        #expect(snapshot?.detail == "AeroSpace didn't answer in time")
        let health = checks.first { $0.name == "aerospace health" }
        #expect(health?.passed == false)
        #expect(health?.detail == "running, not responding")
        #expect(checks.filter(\.passed).count == checks.count - 2)
    }

    @Test func aRejectedDryRunFailsAndNamesTheReason() async throws {
        let env = try Env()
        env.runner.set(["reload-config", "--dry-run", "--no-gui"], CommandResult(stdout: "line 4: unknown key", exitCode: 1))
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        let dry = checks.first { $0.name == "config dry-run" }
        #expect(dry?.passed == false)
        #expect(dry?.detail.contains("line 4: unknown key") == true)
    }

    @Test func aDamagedBlockFailsTheParseCheck() async throws {
        let env = try Env()
        writeFile("a = 1\n" + ConfigDocument.startMarker + "\n", to: env.config)
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        #expect(checks.first { $0.name == "config parse" }?.passed == false)
    }

    @Test func aMissingBinaryFails() async {
        let dir = makeTempDir()
        let fake = FakeRunner()
        fake.setFallback(.failure(.notInstalled))
        let checks = await SelfTest.run(
            runner: fake,
            supportDir: child(dir, "s"),
            screens: nil,
            installation: AeroSpaceInstallation.Probe(cliPath: nil, appPath: nil)
        )
        #expect(checks.contains { !$0.passed })
        #expect(checks.first { $0.name == "aerospace health" }?.detail.contains("not installed") == true)
        #expect(checks.first { $0.name == "version and gate" }?.line == "FAIL version and gate — the aerospace command wasn't found")
    }

    @Test func installedButNotRunningReportsDistinctHealthState() async throws {
        let env = try Env()
        env.runner.set(["list-monitors", "--json"], error: .notRunning("Can't connect to AeroSpace server"))
        let checks = await SelfTest.run(
            runner: env.runner,
            supportDir: env.support,
            screens: Self.screens,
            installation: AeroSpaceInstallation.Probe(cliPath: "/opt/homebrew/bin/aerospace", appPath: "/Applications/AeroSpace.app")
        )
        let health = try #require(checks.first { $0.name == "aerospace health" })
        #expect(health.passed == false)
        #expect(health.detail == "installed, not running")
    }

    @Test func versionBelowMinimumFailsHealthAndNamesMinimum() async throws {
        let env = try Env()
        env.runner.set(["--version"], CommandResult(stdout: "aerospace CLI client version: 0.18.0 abc\n"))
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        let health = try #require(checks.first { $0.name == "aerospace health" })
        #expect(health.passed == false)
        #expect(health.detail.contains(AppStatus.minimumSupportedVersion.description))
        #expect(checks.first { $0.name == "version and gate" }?.passed == false)
    }

    @Test func anUnknownMajorVersionFailsTheGate() async throws {
        let env = try Env()
        env.runner.set(["--version"], CommandResult(stdout: "aerospace CLI client version: 1.0.0 abc\n"))
        let checks = await SelfTest.run(runner: env.runner, supportDir: env.support, screens: Self.screens)
        #expect(checks.first { $0.name == "aerospace health" }?.passed == false)
        #expect(checks.first { $0.name == "version and gate" }?.passed == false)
    }
}
