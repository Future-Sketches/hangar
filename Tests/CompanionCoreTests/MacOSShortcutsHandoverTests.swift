import Testing
@testable import CompanionCore

@Suite struct MacOSShortcutsHandoverTests {
    @Test func translatesSymbolicHotKeyParametersToAeroSpaceKeyNotationIgnoringFnAndNumPadBits() {
        let ctrl = 0x040000
        let shift = 0x020000
        let alt = 0x080000
        let cmd = 0x100000
        let fn = 0x800000
        let numPad = 0x200000
        let capsLock = 0x010000

        // Standard arrow defaults with Fn and/or NumericPad bits set by macOS.
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [65535, 123, ctrl | fn]) == "ctrl-left")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [65535, 124, ctrl | fn | numPad]) == "ctrl-right")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [65535, 126, ctrl | fn | numPad | capsLock]) == "ctrl-up")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [65535, 125, ctrl | shift | fn | numPad]) == "ctrl-shift-down")

        // Switch to Desktop 1-10 default parameters.
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [49, 18, ctrl]) == "ctrl-1")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [50, 19, ctrl]) == "ctrl-2")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [51, 20, ctrl]) == "ctrl-3")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [52, 21, ctrl]) == "ctrl-4")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [53, 23, ctrl]) == "ctrl-5")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [54, 22, ctrl]) == "ctrl-6")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [55, 26, ctrl]) == "ctrl-7")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [56, 28, ctrl]) == "ctrl-8")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [57, 25, ctrl]) == "ctrl-9")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [48, 29, ctrl]) == "ctrl-0")

        // Custom modifier combinations canonicalize to ctrl-alt-cmd-shift-<key>.
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(keyCode: 123, modifierFlags: alt | fn) == "alt-left")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(keyCode: 18, modifierFlags: cmd | ctrl | alt | shift) == "ctrl-alt-cmd-shift-1")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(keyCode: 103, modifierFlags: fn) == "f11")
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(keyCode: 83, modifierFlags: ctrl | numPad) == "ctrl-keypad1")

        // Unassigned or invalid parameters -> nil.
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [65535, 65535, ctrl]) == nil)
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(fromParameters: [49, 18]) == nil)
        #expect(SymbolicHotKeyTranslator.aeroSpaceKey(keyCode: 55, modifierFlags: cmd) == nil)
    }

    @Test func moveSpaceAndSlowVariantsMapToSinglePrevNextBindingsInMainMode() throws {
        let def79 = try #require(MacOSShortcutDefinition.byId[79])
        let def80 = try #require(MacOSShortcutDefinition.byId[80])
        let def81 = try #require(MacOSShortcutDefinition.byId[81])
        let def82 = try #require(MacOSShortcutDefinition.byId[82])

        let plan = MacOSHandoverPlanner.planBindings(
            candidates: [
                .init(definition: def79, key: def79.defaultKey),
                .init(definition: def80, key: def80.defaultKey),
                .init(definition: def81, key: def81.defaultKey),
                .init(definition: def82, key: def82.defaultKey),
            ],
            existingBindings: [],
            knownWorkspaces: ["1", "2", "3", "4", "5", "6"]
        )

        #expect(plan.bindingsToAdd.count == 2)
        #expect(plan.skippedBindings.isEmpty)
        #expect(plan.alreadyBound.isEmpty)

        #expect(plan.bindingsToAdd[0].key.text == "ctrl-left")
        #expect(plan.bindingsToAdd[0].command == "workspace --wrap-around prev")
        #expect(plan.bindingsToAdd[0].sourceHotkeyIds == [79, 80])
        #expect(plan.bindingsToAdd[0].tomlLine == "ctrl-left = 'workspace --wrap-around prev'")
        #expect(plan.bindingsToAdd[0].afterEffect.contains("previous AeroSpace desktop"))

        #expect(plan.bindingsToAdd[1].key.text == "ctrl-right")
        #expect(plan.bindingsToAdd[1].command == "workspace --wrap-around next")
        #expect(plan.bindingsToAdd[1].sourceHotkeyIds == [81, 82])
        #expect(plan.bindingsToAdd[1].tomlLine == "ctrl-right = 'workspace --wrap-around next'")
        #expect(plan.bindingsToAdd[1].afterEffect.contains("next AeroSpace desktop"))

        // ActionLabels also produces readable labels for these commands.
        #expect(ActionLabels.label(forCommand: "workspace --wrap-around prev") == "Go to previous desktop")
        #expect(ActionLabels.label(forCommand: "workspace --wrap-around next") == "Go to next desktop")
    }

    @Test func switchToDesktopBindsOnlyExistingOrUsedWorkspacesAndSkipsUnknownOnes() throws {
        let def1 = try #require(MacOSShortcutDefinition.byId[118]) // Desktop 1
        let def6 = try #require(MacOSShortcutDefinition.byId[123]) // Desktop 6
        let def7 = try #require(MacOSShortcutDefinition.byId[124]) // Desktop 7 (not configured)
        let def8 = try #require(MacOSShortcutDefinition.byId[125]) // Desktop 8 (used live)

        let baseText = """
        config-version = 2
        persistent-workspaces = ['1', '2', '3', '4', '5', '6']
        [mode.main.binding]
        ctrl-alt-cmd-1 = 'workspace 1'
        """ + "\n"
        let known = MacOSHandoverPlanner.knownWorkspaces(baseText: baseText, liveWorkspaceNames: ["8"])
        #expect(known == ["1", "2", "3", "4", "5", "6", "8"])

        let plan = MacOSHandoverPlanner.planBindings(
            candidates: [
                .init(definition: def1, key: def1.defaultKey),
                .init(definition: def6, key: def6.defaultKey),
                .init(definition: def7, key: def7.defaultKey),
                .init(definition: def8, key: def8.defaultKey),
            ],
            existingBindings: ShortcutConfig.parse(baseText: baseText),
            knownWorkspaces: known
        )

        #expect(plan.bindingsToAdd.map(\.key.text) == ["ctrl-1", "ctrl-6", "ctrl-8"])
        #expect(plan.bindingsToAdd.map(\.command) == ["workspace 1", "workspace 6", "workspace 8"])
        #expect(plan.skippedBindings.count == 1)
        #expect(plan.skippedBindings[0].hotkeyId == 124)
        #expect(plan.skippedBindings[0].reason == .workspaceNotConfigured(desktopNumber: 7))
    }

    @Test func existingDifferentMainModeBindingIsSkippedAndNeverOverwritten() throws {
        let sample = """
        [mode.main.binding]
        ctrl-left = 'focus left'
        ctrl-1 = 'workspace 1'
        """ + "\n"
        let existing = ShortcutConfig.parse(baseText: sample)
        let def79 = try #require(MacOSShortcutDefinition.byId[79])
        let def81 = try #require(MacOSShortcutDefinition.byId[81])
        let def118 = try #require(MacOSShortcutDefinition.byId[118])

        let plan = MacOSHandoverPlanner.planBindings(
            candidates: [
                .init(definition: def79, key: def79.defaultKey),
                .init(definition: def81, key: def81.defaultKey),
                .init(definition: def118, key: def118.defaultKey),
            ],
            existingBindings: existing,
            knownWorkspaces: ["1", "2"]
        )

        // ctrl-right is free -> added.
        #expect(plan.bindingsToAdd.map(\.key.text) == ["ctrl-right"])
        // ctrl-left already runs 'focus left' -> skipped, NOT overwritten.
        #expect(plan.skippedBindings.count == 1)
        #expect(plan.skippedBindings[0].hotkeyId == 79)
        #expect(plan.skippedBindings[0].reason == .existingDifferentBinding(existingCommand: "focus left", existingLabel: "Focus window on the left"))
        #expect(plan.skippedBindings[0].detail.contains("focus left"))
        // ctrl-1 already runs 'workspace 1' -> recorded as alreadyBound (not duplicated).
        #expect(plan.alreadyBound.count == 1)
        #expect(plan.alreadyBound[0].key.text == "ctrl-1")
        #expect(plan.alreadyBound[0].command == "workspace 1")
    }

    @Test func missionControlAndApplicationWindowsGetNoAeroSpaceBinding() throws {
        let def32 = try #require(MacOSShortcutDefinition.byId[32])
        let def34 = try #require(MacOSShortcutDefinition.byId[34])
        let def33 = try #require(MacOSShortcutDefinition.byId[33])
        let def35 = try #require(MacOSShortcutDefinition.byId[35])

        let plan = MacOSHandoverPlanner.planBindings(
            candidates: [
                .init(definition: def32, key: def32.defaultKey),
                .init(definition: def34, key: def34.defaultKey),
                .init(definition: def33, key: def33.defaultKey),
                .init(definition: def35, key: def35.defaultKey),
            ],
            existingBindings: [],
            knownWorkspaces: ["1"]
        )

        #expect(plan.bindingsToAdd.isEmpty)
        // Slow variants 34 and 35 fold into 32 and 33.
        #expect(plan.skippedBindings.map(\.hotkeyId) == [32, 33])
        #expect(plan.skippedBindings.allSatisfy { $0.reason == .noAeroSpaceEquivalent })
    }

    @Test func classifyRestoreRemovesUnchangedBindingsAndLeavesHandEditedOrDeletedOnesAlone() {
        let added = [
            MacOSAddedAeroSpaceBinding(key: "ctrl-left", command: "workspace --wrap-around prev", sourceHotkeyIds: [79, 80]),
            MacOSAddedAeroSpaceBinding(key: "ctrl-right", command: "workspace --wrap-around next", sourceHotkeyIds: [81, 82]),
            MacOSAddedAeroSpaceBinding(key: "ctrl-1", command: "workspace 1", sourceHotkeyIds: [118]),
        ]
        let liveText = """
        [mode.main.binding]
        ctrl-left = 'workspace --wrap-around prev'
        ctrl-right = 'focus right'
        """ + "\n"
        let liveBindings = ShortcutConfig.parse(baseText: liveText)

        let classified = MacOSHandoverPlanner.classifyRestore(addedBindings: added, liveBindings: liveBindings)
        #expect(classified.toRemove.map(\.key) == ["ctrl-left"])
        #expect(classified.handEdited.map(\.key) == ["ctrl-right", "ctrl-1"])
        #expect(classified.handEdited[0].detail.contains("focus right"))
        #expect(classified.handEdited[1].detail.contains("already removed"))
    }
}
