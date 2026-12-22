import Testing
@testable import CompanionCore

@Suite struct MacOSShortcutsDetectorTests {
    @Test func catalogCoversMissionControlMoveSpaceAndDesktops1Through16() {
        let ids = Set(MacOSShortcutDefinition.all.map(\.id))
        for expected in [32, 33, 34, 35, 36, 37, 79, 80, 81, 82] + Array(118...133) {
            #expect(ids.contains(expected))
        }
        #expect(MacOSShortcutDefinition.byId[118]?.desktopNumber == 1)
        #expect(MacOSShortcutDefinition.byId[133]?.desktopNumber == 16)
        #expect(MacOSShortcutDefinition.byId[79]?.defaultEnabled == true)
        #expect(MacOSShortcutDefinition.byId[118]?.defaultEnabled == false)
    }

    @Test func decodesParametersAndIgnoresSystemFunctionAndNumericPadBits() {
        // Control + Left Arrow with macOS Fn bit (0x800000 | 0x040000 = 8650752)
        let leftKey = SymbolicHotKeyPlist.bindingKey(fromParameters: [65535, 123, 8_650_752])
        #expect(leftKey == BindingKey(modifiers: [.ctrl], key: "left"))

        // Control + Shift + Right Arrow with Fn + NumericPad bits
        let rightShift = SymbolicHotKeyPlist.bindingKey(fromParameters: [65535, 124, 8_781_824 | 2_097_152])
        #expect(rightShift == BindingKey(modifiers: [.ctrl, .shift], key: "right"))

        // Control + 1 (Switch to Desktop 1)
        let ctrl1 = SymbolicHotKeyPlist.bindingKey(fromParameters: [49, 18, 262_144])
        #expect(ctrl1 == BindingKey(modifiers: [.ctrl], key: "1"))

        // Hyper (ctrl + alt + cmd) + 1
        let hyper1 = SymbolicHotKeyPlist.bindingKey(fromParameters: [49, 18, 262_144 | 524_288 | 1_048_576])
        #expect(hyper1 == BindingKey(modifiers: [.ctrl, .alt, .cmd], key: "1"))

        // F11 with Fn bit only (no Ctrl/Alt/Shift/Cmd)
        let f11 = SymbolicHotKeyPlist.bindingKey(fromParameters: [65535, 103, 8_388_608])
        #expect(f11 == BindingKey(modifiers: [], key: "f11"))

        // Unassigned keyCode 65535 -> nil
        #expect(SymbolicHotKeyPlist.bindingKey(fromParameters: [65535, 65535, 262_144]) == nil)
    }

    @Test func detectsAeroSpaceClashesAcrossEveryModeAndHangarHotkeysInPlainWords() throws {
        // Synthetic plist: Desktop 1 enabled on Ctrl+1, Desktop 2 disabled, Move Left on default (absent),
        // Mission Control customized to Ctrl+Opt+Cmd+O (clashes with Hangar Overview),
        // Desktop 3 customized to Alt+3 (clashes with a sub-mode binding).
        let entries: [String: [UInt8]] = [
            "118": try SymbolicHotKeyPlist.encodeEntryBytes(enabled: true, parameters: [49, 18, 262_144]),
            "119": try SymbolicHotKeyPlist.encodeEntryBytes(enabled: false, parameters: [50, 19, 262_144]),
            "120": try SymbolicHotKeyPlist.encodeEntryBytes(enabled: true, parameters: [51, 20, 524_288]),
            "32": try SymbolicHotKeyPlist.encodeEntryBytes(enabled: true, parameters: [111, 31, 262_144 | 524_288 | 1_048_576]),
            // Explicitly disable slow variants & show desktop so test focuses on chosen keys
            "33": try SymbolicHotKeyPlist.encodeEntryBytes(enabled: false, parameters: [65535, 125, 8_650_752]),
            "34": try SymbolicHotKeyPlist.encodeEntryBytes(enabled: false, parameters: [65535, 126, 8_781_824]),
            "35": try SymbolicHotKeyPlist.encodeEntryBytes(enabled: false, parameters: [65535, 125, 8_781_824]),
            "36": try SymbolicHotKeyPlist.encodeEntryBytes(enabled: false, parameters: [65535, 103, 8_388_608]),
            "37": try SymbolicHotKeyPlist.encodeEntryBytes(enabled: false, parameters: [65535, 103, 8_519_680]),
            "80": try SymbolicHotKeyPlist.encodeEntryBytes(enabled: false, parameters: [65535, 123, 8_781_824]),
            "82": try SymbolicHotKeyPlist.encodeEntryBytes(enabled: false, parameters: [65535, 124, 8_781_824]),
        ]

        let aeroSpaceModes: [String: [String: String]] = [
            "main": [
                "ctrl-1": "workspace 1",
                "ctrl-left": "focus left",
            ],
            "nav": [
                "alt-3": "workspace 3",
            ],
        ]
        let appHotkeys: [(surface: String, spec: HotkeySpec)] = [
            ("Overview", try #require(HotkeySpec(parsing: "ctrl-alt-cmd-o"))),
        ]

        let report = MacOSShortcutsDetector.detect(
            plistBytesById: entries,
            aeroSpaceModes: aeroSpaceModes,
            appHotkeys: appHotkeys
        )

        // ID 118: Ctrl+1 clashes with AeroSpace main 'workspace 1'
        let desk1 = try #require(report.item(id: 118))
        #expect(desk1.isEnabled)
        #expect(desk1.isPresentInPlist)
        #expect(desk1.clashes.count == 1)
        #expect(desk1.plainDescription == "macOS: ⌃1 switches to Desktop 1 — clashes with AeroSpace ⌃1 'workspace 1'")

        // ID 119: explicitly disabled -> no clash
        let desk2 = try #require(report.item(id: 119))
        #expect(!desk2.isEnabled)
        #expect(desk2.clashes.isEmpty)

        // ID 120: Alt+3 clashes with AeroSpace 'nav' mode 'workspace 3'
        let desk3 = try #require(report.item(id: 120))
        #expect(desk3.clashes.count == 1)
        #expect(desk3.plainDescription.contains("clashes with AeroSpace ⌥3 'workspace 3' (in nav mode)"))

        // ID 79: absent from plist, enabled by macOS default (Ctrl+Left) -> clashes with AeroSpace ctrl-left
        let moveLeft = try #require(report.item(id: 79))
        #expect(moveLeft.isEnabled)
        #expect(!moveLeft.isPresentInPlist)
        #expect(moveLeft.clashes.count == 1)
        #expect(moveLeft.plainDescription == "macOS: ⌃← moves left a space — clashes with AeroSpace ⌃← 'focus left'")

        // ID 81: absent from plist, enabled by default (Ctrl+Right), no exact clash -> confusing Spaces shortcut
        let moveRight = try #require(report.item(id: 81))
        #expect(moveRight.isEnabled)
        #expect(moveRight.clashes.isEmpty)
        #expect(moveRight.isConfusingSpacesShortcut)

        // ID 32: clashes with Hangar's Overview hotkey
        let mc = try #require(report.item(id: 32))
        #expect(mc.clashes.count == 1)
        #expect(mc.plainDescription.contains("clashes with Hangar Overview (⌃⌥⌘O)"))

        #expect(Set(report.clashingItems.map(\.id)) == [32, 79, 118, 120])
        #expect(Set(report.confusingItems.map(\.id)) == [81])
    }

    @Test func spacesSettingsInvertSpansDisplaysCorrectly() {
        let separateOn = MacOSSpacesSettings(spansDisplays: false, mruSpaces: true)
        #expect(separateOn.displaysHaveSeparateSpaces == true)
        #expect(separateOn.automaticallyRearrangeSpaces == true)

        let separateOff = MacOSSpacesSettings(spansDisplays: true, mruSpaces: false)
        #expect(separateOff.displaysHaveSeparateSpaces == false)
        #expect(separateOff.automaticallyRearrangeSpaces == false)
    }
}
