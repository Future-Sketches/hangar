import Testing
@testable import CompanionCore

@Suite struct MacOSShortcutsManagerTests {
    private struct ConfigEnv {
        let dir: FileURL
        let support: FileURL
        let configURL: FileURL
        let runner: FakeRunner
        let writer: SafeWriter
        let switcher: SetupSwitcher
        let editor: SetupSwitcherBaseConfigEditor

        init(configText: String, version: SemVer = SemVer(0, 21, 3)) {
            let dir = makeTempDir()
            let support = child(dir, "support")
            let configURL = child(dir, "aerospace.toml")
            writeFile(configText, to: configURL)
            let runner = FakeRunner()
            let writer = SafeWriter(
                configURL: configURL,
                backups: BackupStore(directory: child(support, "backups")),
                runner: runner
            )
            let switcher = SetupSwitcher(
                store: SetupStore(directory: support),
                writer: writer,
                configURL: configURL,
                version: version
            )
            self.dir = dir
            self.support = support
            self.configURL = configURL
            self.runner = runner
            self.writer = writer
            self.switcher = switcher
            self.editor = SetupSwitcherBaseConfigEditor(switcher: switcher, configURL: configURL)
        }
    }

    private func syntheticFixture() -> (
        backend: FakeSymbolicHotKeysBackend,
        unrelatedSpotlight: [UInt8],
        original118: [UInt8],
        aeroSpaceModes: [String: [String: String]]
    ) {
        // ID 64 is Spotlight (unrelated, must NEVER be touched).
        let spotlight = makePlistEntryBytes(enabled: true, parameters: [32, 49, 1_048_576])
        // ID 118 (Switch to Desktop 1) present with an extra unknown key to verify byte-for-byte restore.
        let desk1 = makePlistEntryBytes(enabled: true, parameters: [49, 18, 262_144], extra: ["customVendorTag": "preserve-me"])
        // ID 79 (Move left a space) is ABSENT from the plist before takeover (macOS factory default Ctrl+Left).
        // ID 81 (Move right a space) is ABSENT from the plist before takeover (macOS factory default Ctrl+Right).
        // Explicitly disable other factory-default keys so test scope is crisp.
        let entries: [String: [UInt8]] = [
            "64": spotlight,
            "118": desk1,
            "32": makePlistEntryBytes(enabled: false, parameters: [65_535, 126, 8_650_752]),
            "33": makePlistEntryBytes(enabled: false, parameters: [65_535, 125, 8_650_752]),
            "34": makePlistEntryBytes(enabled: false, parameters: [65_535, 126, 8_781_824]),
            "35": makePlistEntryBytes(enabled: false, parameters: [65_535, 125, 8_781_824]),
            "36": makePlistEntryBytes(enabled: false, parameters: [65_535, 103, 8_388_608]),
            "37": makePlistEntryBytes(enabled: false, parameters: [65_535, 103, 8_519_680]),
            "80": makePlistEntryBytes(enabled: false, parameters: [65_535, 123, 8_781_824]),
            "82": makePlistEntryBytes(enabled: false, parameters: [65_535, 124, 8_781_824]),
        ]
        let modes: [String: [String: String]] = [
            "main": [
                "ctrl-1": "workspace 1",
                "ctrl-left": "focus left",
            ],
        ]
        return (FakeSymbolicHotKeysBackend(entries: entries), spotlight, desk1, modes)
    }

    @Test func takeoverDisablesMacOSKeysAddsAeroSpaceBindingsViaSafePathAndRestoresBothInOneStep() async throws {
        let initialConfig = """
        config-version = 2
        persistent-workspaces = ['1', '2', '3', '4', '5', '6']

        [mode.main.binding]
        ctrl-alt-cmd-1 = 'workspace 1'
        ctrl-alt-cmd-2 = 'workspace 2'
        """ + "\n"
        let env = ConfigEnv(configText: initialConfig)
        let spotlight = makePlistEntryBytes(enabled: true, parameters: [32, 49, 1_048_576])
        let desk1 = makePlistEntryBytes(enabled: true, parameters: [49, 18, 262_144], extra: ["customVendorTag": "preserve-me"])
        let desk7 = makePlistEntryBytes(enabled: true, parameters: [55, 26, 262_144]) // Desktop 7 does not exist in config
        // 79, 80, 81, 82 are absent from plist (macOS factory defaults enabled).
        let backend = FakeSymbolicHotKeysBackend(entries: [
            "64": spotlight,
            "118": desk1,
            "124": desk7,
            "32": makePlistEntryBytes(enabled: false, parameters: [65_535, 126, 8_650_752]),
            "33": makePlistEntryBytes(enabled: false, parameters: [65_535, 125, 8_650_752]),
            "34": makePlistEntryBytes(enabled: false, parameters: [65_535, 126, 8_781_824]),
            "35": makePlistEntryBytes(enabled: false, parameters: [65_535, 125, 8_781_824]),
            "36": makePlistEntryBytes(enabled: false, parameters: [65_535, 103, 8_388_608]),
            "37": makePlistEntryBytes(enabled: false, parameters: [65_535, 103, 8_519_680]),
        ])
        let activator = FakeSymbolicHotKeysActivator(result: .activated)
        let manager = MacOSShortcutsManager(supportDir: env.support, backend: backend, activator: activator)

        let existingBindings = ShortcutConfig.parse(baseText: initialConfig)
        let knownWorkspaces = MacOSHandoverPlanner.knownWorkspaces(baseText: initialConfig)
        let report = try manager.detect(shortcutBindings: existingBindings)
        let plan = manager.planTakeover(
            report: report,
            includeConfusingSpaces: true,
            existingBindings: existingBindings,
            knownWorkspaces: knownWorkspaces
        )

        // Dry-run preview shows both halves: 6 macOS keys disabled + 3 AeroSpace bindings added (118, 79/80, 81/82),
        // while Desktop 7 (124) is skipped because Desktop 7 isn't configured.
        #expect(Set(plan.changes.map(\.id)) == [118, 124, 79, 80, 81, 82])
        #expect(plan.bindingsToAdd.map(\.key.text) == ["ctrl-1", "ctrl-left", "ctrl-right"])
        #expect(plan.bindingsToAdd.map(\.command) == [
            "workspace 1",
            "workspace --wrap-around prev",
            "workspace --wrap-around next",
        ])
        #expect(plan.skippedBindings.map(\.hotkeyId) == [124])

        // Apply both halves.
        let apply = try await manager.applyTakeover(plan: plan, configEditor: env.editor)
        #expect(apply.activation == .activated)
        #expect(apply.aeroSpaceEditResult == .applied)
        #expect(apply.addedBindings.map(\.key.text) == ["ctrl-1", "ctrl-left", "ctrl-right"])

        // SafeWriter ran dry-run + reload once, and saved a config backup.
        #expect(env.runner.calls.contains(["reload-config", "--dry-run", "--no-gui"]))
        #expect(env.runner.calls.contains(["reload-config", "--no-gui"]))
        #expect(fileCount(child(env.support, "backups")) == 1)

        // AeroSpace config now has the 3 added bindings inside [mode.main.binding].
        let updatedConfig = readFile(env.configURL)
        #expect(updatedConfig.contains("ctrl-1 = 'workspace 1'"))
        #expect(updatedConfig.contains("ctrl-left = 'workspace --wrap-around prev'"))
        #expect(updatedConfig.contains("ctrl-right = 'workspace --wrap-around next'"))
        #expect(!updatedConfig.contains("ctrl-shift-left"))
        #expect(!updatedConfig.contains("ctrl-shift-right"))
        #expect(!updatedConfig.contains("ctrl-7"))

        // macOS prefs disabled touched keys only; Spotlight (64) untouched.
        #expect(backend.entryBytes("64") == spotlight)
        #expect(try manager.detect(shortcutBindings: ShortcutConfig.parse(baseText: updatedConfig)).item(id: 79)?.isEnabled == false)

        // Backup v2 persists both halves across app restart.
        let backupFiles = fileNames(child(env.support, "macos-shortcuts"))
        #expect(backupFiles.contains("active-backup.json"))
        #expect(backupFiles.contains(where: { $0.hasPrefix("backup-v2-") && $0.hasSuffix(".json") }))

        let restarted = MacOSShortcutsManager(supportDir: env.support, backend: backend, activator: activator)
        let loaded = try #require(restarted.loadActiveBackup())
        #expect(loaded.schemaVersion == 2)
        #expect(loaded.entries.count == 6)
        #expect(loaded.addedAeroSpaceBindings.map(\.key) == ["ctrl-1", "ctrl-left", "ctrl-right"])

        // Restore preview shows both halves.
        let liveBindings = ShortcutConfig.parse(baseText: updatedConfig)
        let restorePreview = try #require(try restarted.planRestore(liveBindings: liveBindings))
        #expect(Set(restorePreview.willRestore.map(\.id)) == [118, 124, 79, 80, 81, 82])
        #expect(restorePreview.bindingsToRemove.map(\.key) == ["ctrl-1", "ctrl-left", "ctrl-right"])
        #expect(restorePreview.handEdited.isEmpty)
        #expect(restorePreview.handEditedBindings.isEmpty)

        // Restore puts BOTH halves back in one revert (one SafeWriter edit = one Undo step).
        let restore = try await restarted.restore(configEditor: env.editor)
        #expect(restore.hadBackup)
        #expect(restore.aeroSpaceEditResult == .applied)
        #expect(restore.activation == .activated)
        #expect(Set(restore.restored.map(\.id)) == [118, 124, 79, 80, 81, 82])
        #expect(restore.removedBindings.map(\.key) == ["ctrl-1", "ctrl-left", "ctrl-right"])
        #expect(restore.skippedHandEdited.isEmpty)
        #expect(restore.skippedHandEditedBindings.isEmpty)

        // AeroSpace config is back to exact initial text, and macOS prefs are back byte-for-byte!
        #expect(readFile(env.configURL) == initialConfig)
        #expect(backend.entryBytes("118") == desk1)
        #expect(backend.entryBytes("124") == desk7)
        #expect(backend.entryBytes("79") == nil)
        #expect(backend.entryBytes("80") == nil)
        #expect(backend.entryBytes("81") == nil)
        #expect(backend.entryBytes("82") == nil)
        #expect(backend.entryBytes("64") == spotlight)
        #expect(restarted.loadActiveBackup() == nil)

        // One Undo step puts the AeroSpace config back to its pre-restore state cleanly.
        let undoResult = await env.switcher.undo()
        #expect(undoResult == .write(.applied))
        #expect(readFile(env.configURL) == updatedConfig)
    }

    @Test func takeoverDoesNotOverwriteConflictingMainModeBindingAndStillDisablesClashingMacOSKey() async throws {
        let initialConfig = """
        [mode.main.binding]
        ctrl-1 = 'workspace 1'
        ctrl-left = 'focus left'
        """ + "\n"
        let env = ConfigEnv(configText: initialConfig)
        let (backend, spotlight, original118, modes) = syntheticFixture()
        let activator = FakeSymbolicHotKeysActivator(result: .activated)
        let manager = MacOSShortcutsManager(supportDir: env.support, backend: backend, activator: activator)

        let existingBindings = ShortcutConfig.parse(baseText: initialConfig)
        let report = try manager.detect(aeroSpaceModes: modes, appHotkeys: [])
        // Clashes only: 118 (ctrl-1 already 'workspace 1') and 79 (ctrl-left already 'focus left').
        let plan = manager.planTakeover(
            report: report,
            includeConfusingSpaces: false,
            existingBindings: existingBindings,
            knownWorkspaces: ["1"]
        )
        #expect(Set(plan.changes.map(\.id)) == [118, 79])
        #expect(plan.bindingsToAdd.isEmpty)
        #expect(plan.alreadyBound.map(\.key.text) == ["ctrl-1"])
        #expect(plan.skippedBindings.map(\.hotkeyId) == [79])

        // Applying disables 118 & 79 without touching the AeroSpace config at all.
        let apply = try await manager.applyTakeover(plan: plan, configEditor: env.editor)
        #expect(apply.aeroSpaceEditResult == nil)
        #expect(apply.addedBindings.isEmpty)
        #expect(readFile(env.configURL) == initialConfig)
        #expect(env.runner.calls.isEmpty)
        #expect(backend.entryBytes("64") == spotlight)

        // Restoring puts 118 back byte-for-byte and removes 79 without touching user's existing ctrl-1 / ctrl-left.
        let restore = try await manager.restore(configEditor: env.editor)
        #expect(restore.removedBindings.isEmpty)
        #expect(readFile(env.configURL) == initialConfig)
        #expect(backend.entryBytes("118") == original118)
        #expect(backend.entryBytes("79") == nil)
    }

    @Test func restoreReportsAndLeavesHandEditedMacOSKeysAndHandEditedAeroSpaceBindingsAlone() async throws {
        let initialConfig = """
        config-version = 2
        persistent-workspaces = ['1', '2']

        [mode.main.binding]
        ctrl-alt-cmd-1 = 'workspace 1'
        """ + "\n"
        let env = ConfigEnv(configText: initialConfig)
        let (backend, spotlight, _, _) = syntheticFixture()
        let activator = FakeSymbolicHotKeysActivator(result: .activated)
        let manager = MacOSShortcutsManager(supportDir: env.support, backend: backend, activator: activator)

        let existingBindings = ShortcutConfig.parse(baseText: initialConfig)
        let report = try manager.detect(shortcutBindings: existingBindings)
        let plan = manager.planTakeover(
            report: report,
            includeConfusingSpaces: true,
            existingBindings: existingBindings,
            knownWorkspaces: ["1", "2"]
        )
        // 118 -> ctrl-1, 79 -> ctrl-left, 81 -> ctrl-right
        _ = try await manager.applyTakeover(plan: plan, configEditor: env.editor)

        // User hand-edits macOS ID 118 (re-enables on Option+1).
        let userHandEdit118 = makePlistEntryBytes(enabled: true, parameters: [49, 18, 524_288])
        backend.setEntryBytes("118", userHandEdit118)

        // User hand-edits AeroSpace ctrl-left to 'focus left' and deletes ctrl-right.
        let handEditedConfig = readFile(env.configURL)
            .replacingOccurrences(of: "ctrl-left = 'workspace --wrap-around prev'", with: "ctrl-left = 'focus left'")
            .replacingOccurrences(of: "ctrl-right = 'workspace --wrap-around next'\n", with: "")
        writeFile(handEditedConfig, to: env.configURL)

        let liveBindings = ShortcutConfig.parse(baseText: handEditedConfig)
        let preview = try #require(try manager.planRestore(liveBindings: liveBindings))
        #expect(Set(preview.willRestore.map(\.id)) == [79, 81])
        #expect(preview.handEdited.map(\.hotkeyId) == [118])
        #expect(preview.bindingsToRemove.map(\.key) == ["ctrl-1"])
        #expect(preview.handEditedBindings.map(\.key) == ["ctrl-left", "ctrl-right"])

        let result = try await manager.restore(configEditor: env.editor)
        #expect(result.hadBackup)
        #expect(Set(result.restored.map(\.id)) == [79, 81])
        #expect(result.skippedHandEdited.map(\.hotkeyId) == [118])
        #expect(result.removedBindings.map(\.key) == ["ctrl-1"])
        #expect(result.skippedHandEditedBindings.map(\.key) == ["ctrl-left", "ctrl-right"])

        // User's hand-edited macOS key and hand-edited AeroSpace binding both survived untouched.
        #expect(backend.entryBytes("118") == userHandEdit118)
        #expect(backend.entryBytes("79") == nil)
        #expect(backend.entryBytes("81") == nil)
        #expect(backend.entryBytes("64") == spotlight)

        let afterConfig = readFile(env.configURL)
        #expect(!afterConfig.contains("ctrl-1 = 'workspace 1'"))
        #expect(afterConfig.contains("ctrl-left = 'focus left'"))
    }

    @Test func readsMilestoneHV1BackupAndUpgradesWithAddMissingAeroSpaceBindingsNow() async throws {
        let initialConfig = """
        config-version = 2
        persistent-workspaces = ['1', '2', '3', '4', '5', '6']

        [mode.main.binding]
        ctrl-alt-cmd-1 = 'workspace 1'
        """ + "\n"
        let env = ConfigEnv(configText: initialConfig)
        let disabled79 = makePlistEntryBytes(enabled: false, parameters: [65_535, 123, 8_650_752])
        let disabled80 = makePlistEntryBytes(enabled: false, parameters: [65_535, 123, 8_781_824])
        let disabled81 = makePlistEntryBytes(enabled: false, parameters: [65_535, 124, 8_650_752])
        let disabled82 = makePlistEntryBytes(enabled: false, parameters: [65_535, 124, 8_781_824])
        let backend = FakeSymbolicHotKeysBackend(entries: [
            "79": disabled79,
            "80": disabled80,
            "81": disabled81,
            "82": disabled82,
        ])
        let activator = FakeSymbolicHotKeysActivator(result: .activated)
        let manager = MacOSShortcutsManager(supportDir: env.support, backend: backend, activator: activator)

        // Write a literal Milestone H v1 active-backup.json (schemaVersion: 1, NO addedAeroSpaceBindings key).
        let backupDir = child(env.support, "macos-shortcuts")
        let b64_79 = try SymbolicHotKeyPlist.canonicalize(SymbolicHotKeyPlist.encodeEntry(enabled: false, parameters: [65_535, 123, 8_650_752])).base64EncodedString()
        let b64_80 = try SymbolicHotKeyPlist.canonicalize(SymbolicHotKeyPlist.encodeEntry(enabled: false, parameters: [65_535, 123, 8_781_824])).base64EncodedString()
        let b64_81 = try SymbolicHotKeyPlist.canonicalize(SymbolicHotKeyPlist.encodeEntry(enabled: false, parameters: [65_535, 124, 8_650_752])).base64EncodedString()
        let b64_82 = try SymbolicHotKeyPlist.canonicalize(SymbolicHotKeyPlist.encodeEntry(enabled: false, parameters: [65_535, 124, 8_781_824])).base64EncodedString()
        let v1JSON = """
        {
          "createdAt": "2026-12-20T12:00:00Z",
          "entries": [
            { "existedBefore": false, "hotkeyId": 79, "name": "Move left a space", "writtenPlistBase64": "\(b64_79)" },
            { "existedBefore": false, "hotkeyId": 80, "name": "Move left a space (slow)", "writtenPlistBase64": "\(b64_80)" },
            { "existedBefore": false, "hotkeyId": 81, "name": "Move right a space", "writtenPlistBase64": "\(b64_81)" },
            { "existedBefore": false, "hotkeyId": 82, "name": "Move right a space (slow)", "writtenPlistBase64": "\(b64_82)" }
          ],
          "schemaVersion": 1
        }
        """
        let v1File = child(backupDir, "active-backup.json")
        createDir(backupDir)
        writeFile(v1JSON, to: v1File)

        // Reading the H-v1 backup works cleanly with empty addedAeroSpaceBindings.
        let loaded = try #require(manager.loadActiveBackup())
        #expect(loaded.schemaVersion == 1)
        #expect(loaded.entries.map(\.hotkeyId) == [79, 80, 81, 82])
        #expect(loaded.addedAeroSpaceBindings.isEmpty)

        // Planning missing bindings offers ctrl-left and ctrl-right!
        let existingBindings = ShortcutConfig.parse(baseText: initialConfig)
        let missing = try #require(manager.planMissingAeroSpaceBindings(
            existingBindings: existingBindings,
            knownWorkspaces: MacOSHandoverPlanner.knownWorkspaces(baseText: initialConfig)
        ))
        #expect(!missing.isEmpty)
        #expect(missing.bindingsToAdd.map(\.key.text) == ["ctrl-left", "ctrl-right"])
        #expect(missing.bindingsToAdd.map(\.command) == [
            "workspace --wrap-around prev",
            "workspace --wrap-around next",
        ])

        // Clicking "Add the AeroSpace bindings now" adds them safely without touching macOS prefs.
        let upgraded = try await manager.addMissingAeroSpaceBindings(plan: missing, configEditor: env.editor)
        #expect(upgraded.aeroSpaceEditResult == .applied)
        #expect(upgraded.addedBindings.map(\.key.text) == ["ctrl-left", "ctrl-right"])
        #expect(backend.mutationCallCount == 0)
        #expect(activator.callCount == 0)

        let afterConfig = readFile(env.configURL)
        #expect(afterConfig.contains("ctrl-left = 'workspace --wrap-around prev'"))
        #expect(afterConfig.contains("ctrl-right = 'workspace --wrap-around next'"))

        // Active backup is now v2 with the original 79-82 entries preserved + the 2 bindings recorded.
        let reloaded = try #require(manager.loadActiveBackup())
        #expect(reloaded.schemaVersion == 2)
        #expect(reloaded.entries.map(\.hotkeyId) == [79, 80, 81, 82])
        #expect(reloaded.addedAeroSpaceBindings.map(\.key) == ["ctrl-left", "ctrl-right"])

        // No more missing bindings offered.
        let missingAfter = try #require(manager.planMissingAeroSpaceBindings(
            existingBindings: ShortcutConfig.parse(baseText: afterConfig),
            knownWorkspaces: MacOSHandoverPlanner.knownWorkspaces(baseText: afterConfig)
        ))
        #expect(missingAfter.isEmpty)

        // One single Restore now reverts BOTH the macOS keys (79-82 back to absent) AND the added AeroSpace bindings!
        let restored = try await manager.restore(configEditor: env.editor)
        #expect(restored.hadBackup)
        #expect(Set(restored.restored.map(\.id)) == [79, 80, 81, 82])
        #expect(restored.removedBindings.map(\.key) == ["ctrl-left", "ctrl-right"])
        #expect(readFile(env.configURL) == initialConfig)
        #expect(backend.entryBytes("79") == nil)
        #expect(backend.entryBytes("81") == nil)
    }

    @Test func missionControlIsOptInOnlyAndAddsNoAeroSpaceBinding() async throws {
        let initialConfig = "[mode.main.binding]\nctrl-alt-cmd-1 = 'workspace 1'\n"
        let env = ConfigEnv(configText: initialConfig)
        // All Move Space disabled, Mission Control (32, 34) & App Windows (33, 35) enabled by default (absent).
        let backend = FakeSymbolicHotKeysBackend(entries: [
            "79": makePlistEntryBytes(enabled: false, parameters: [65_535, 123, 8_650_752]),
            "80": makePlistEntryBytes(enabled: false, parameters: [65_535, 123, 8_781_824]),
            "81": makePlistEntryBytes(enabled: false, parameters: [65_535, 124, 8_650_752]),
            "82": makePlistEntryBytes(enabled: false, parameters: [65_535, 124, 8_781_824]),
            "36": makePlistEntryBytes(enabled: false, parameters: [65_535, 103, 8_388_608]),
            "37": makePlistEntryBytes(enabled: false, parameters: [65_535, 103, 8_519_680]),
        ])
        let manager = MacOSShortcutsManager(supportDir: env.support, backend: backend, activator: FakeSymbolicHotKeysActivator())
        let report = try manager.detect(shortcutBindings: ShortcutConfig.parse(baseText: initialConfig))

        // Default (includeMissionControl: false) -> nothing planned.
        let planOff = manager.planTakeover(report: report, includeConfusingSpaces: true, includeMissionControl: false)
        #expect(planOff.isEmpty)

        // Opt-in (includeMissionControl: true) -> disables 32, 33, 34, 35 with zero AeroSpace bindings added.
        let planOn = manager.planTakeover(report: report, includeConfusingSpaces: true, includeMissionControl: true)
        #expect(Set(planOn.changes.map(\.id)) == [32, 33, 34, 35])
        #expect(planOn.bindingsToAdd.isEmpty)
        #expect(planOn.skippedBindings.map(\.hotkeyId) == [32, 33])

        let apply = try await manager.applyTakeover(plan: planOn, configEditor: env.editor)
        #expect(apply.aeroSpaceEditResult == nil)
        #expect(readFile(env.configURL) == initialConfig)
        #expect(env.runner.calls.isEmpty)
    }

    @Test func failedAeroSpaceDryRunLeavesMacOSPreferencesUntouched() async throws {
        let initialConfig = "[mode.main.binding]\nctrl-alt-cmd-1 = 'workspace 1'\n"
        let env = ConfigEnv(configText: initialConfig)
        env.runner.set(["reload-config", "--dry-run", "--no-gui"], CommandResult(stderr: "syntax error", exitCode: 1))
        let (backend, _, _, _) = syntheticFixture()
        let activator = FakeSymbolicHotKeysActivator()
        let manager = MacOSShortcutsManager(supportDir: env.support, backend: backend, activator: activator)

        let report = try manager.detect(shortcutBindings: ShortcutConfig.parse(baseText: initialConfig))
        let plan = manager.planTakeover(
            report: report,
            includeConfusingSpaces: true,
            existingBindings: ShortcutConfig.parse(baseText: initialConfig),
            knownWorkspaces: ["1"]
        )
        #expect(!plan.bindingsToAdd.isEmpty)

        await #expect(throws: MacOSShortcutsError.aeroSpaceEditFailed("syntax error")) {
            _ = try await manager.applyTakeover(plan: plan, configEditor: env.editor)
        }
        #expect(backend.mutationCallCount == 0)
        #expect(activator.callCount == 0)
        #expect(manager.loadActiveBackup() == nil)
        #expect(readFile(env.configURL) == initialConfig)
    }

    @Test func repeatTakeoverPreservesOriginalPreHangarStateAndMergesAddedBindings() async throws {
        let initialConfig = """
        config-version = 2
        persistent-workspaces = ['1', '2']

        [mode.main.binding]
        ctrl-left = 'focus left'
        """ + "\n"
        let env = ConfigEnv(configText: initialConfig)
        let (backend, _, original118, _) = syntheticFixture()
        let activator = FakeSymbolicHotKeysActivator(result: .activated)
        let manager = MacOSShortcutsManager(supportDir: env.support, backend: backend, activator: activator)

        // First takeover: clashes only -> disables 118 and 79; adds ctrl-1 ('workspace 1'), skips ctrl-left ('focus left').
        let report1 = try manager.detect(shortcutBindings: ShortcutConfig.parse(baseText: initialConfig))
        let plan1 = manager.planTakeover(
            report: report1,
            includeConfusingSpaces: false,
            existingBindings: ShortcutConfig.parse(baseText: initialConfig),
            knownWorkspaces: ["1", "2"]
        )
        // Note: 118 didn't clash with initialConfig since ctrl-1 wasn't in initialConfig; only 79 clashed!
        #expect(plan1.changes.map(\.id) == [79])
        _ = try await manager.applyTakeover(plan: plan1, configEditor: env.editor)

        // Second takeover: opt into confusing Spaces -> disables 118 and 81, adds ctrl-1 and ctrl-right.
        let current1 = readFile(env.configURL)
        let report2 = try manager.detect(shortcutBindings: ShortcutConfig.parse(baseText: current1))
        let plan2 = manager.planTakeover(
            report: report2,
            includeConfusingSpaces: true,
            existingBindings: ShortcutConfig.parse(baseText: current1),
            knownWorkspaces: ["1", "2"]
        )
        #expect(Set(plan2.changes.map(\.id)) == [118, 81])
        #expect(plan2.bindingsToAdd.map(\.key.text) == ["ctrl-1", "ctrl-right"])
        _ = try await manager.applyTakeover(plan: plan2, configEditor: env.editor)

        // Single Restore puts back ALL three macOS keys AND removes both Hangar-added bindings (leaving ctrl-left alone!).
        let restored = try await manager.restore(configEditor: env.editor)
        #expect(Set(restored.restored.map(\.id)) == [118, 79, 81])
        #expect(restored.removedBindings.map(\.key) == ["ctrl-1", "ctrl-right"])
        #expect(backend.entryBytes("118") == original118)
        #expect(backend.entryBytes("79") == nil)
        #expect(backend.entryBytes("81") == nil)
        #expect(readFile(env.configURL) == initialConfig)
    }

    @Test func reportsNeedsLogoutWhenActivatorCannotReloadLive() async throws {
        let initialConfig = "[mode.main.binding]\nctrl-1 = 'workspace 1'\nctrl-left = 'focus left'\n"
        let env = ConfigEnv(configText: initialConfig)
        let (backend, _, _, modes) = syntheticFixture()
        let activator = FakeSymbolicHotKeysActivator(result: .needsLogout(reason: "activateSettings exited 1"))
        let manager = MacOSShortcutsManager(supportDir: env.support, backend: backend, activator: activator)

        let report = try manager.detect(aeroSpaceModes: modes, appHotkeys: [])
        let plan = manager.planTakeover(
            report: report,
            includeConfusingSpaces: false,
            existingBindings: ShortcutConfig.parse(baseText: initialConfig),
            knownWorkspaces: ["1"]
        )
        let result = try await manager.applyTakeover(plan: plan, configEditor: env.editor)
        #expect(result.activation == .needsLogout(reason: "activateSettings exited 1"))
    }

    @Test func restoreWithNoBackupReturnsHadBackupFalseAndWritesNothing() async throws {
        let dir = makeTempDir()
        let (backend, _, _, _) = syntheticFixture()
        let activator = FakeSymbolicHotKeysActivator()
        let manager = MacOSShortcutsManager(supportDir: dir, backend: backend, activator: activator)

        #expect(try manager.planRestore() == nil)
        let result = try await manager.restore()
        #expect(!result.hadBackup)
        #expect(result.restored.isEmpty)
        #expect(result.skippedHandEdited.isEmpty)
        #expect(result.removedBindings.isEmpty)
        #expect(backend.mutationCallCount == 0)
        #expect(activator.callCount == 0)
    }
}
