import Testing
@testable import CompanionCore

@Suite struct ShortcutEditorTests {
    @Test func bindingKeyParsesWithOrWithoutModifiersAndCanonicalizesOrder() throws {
        let a = try #require(BindingKey(parsing: "shift-cmd-alt-ctrl-1"))
        let b = try #require(BindingKey(parsing: "ctrl-alt-cmd-shift-1"))
        #expect(a == b)
        #expect(a.text == "ctrl-alt-cmd-shift-1")
        #expect(a.display == "Hyper 1")

        let plain = try #require(BindingKey(parsing: "left"))
        #expect(plain.modifiers.isEmpty)
        #expect(plain.text == "left")
        #expect(plain.display == "←")

        let bracket = try #require(BindingKey(parsing: "alt-leftsquarebracket"))
        #expect(bracket.text == "alt-leftSquareBracket")
        #expect(bracket.display == "⌥[")

        #expect(BindingKey(parsing: "") == nil)
        #expect(BindingKey(parsing: "ctrl-alt") == nil)
        #expect(BindingKey(parsing: "bogus-a") == nil)
    }

    @Test func bindingKeyMapsMacOSVirtualKeyCodes() {
        #expect(BindingKey.from(keyCode: 18, modifiers: [.ctrl, .alt, .cmd])?.text == "ctrl-alt-cmd-1")
        #expect(BindingKey.from(keyCode: 123, modifiers: [])?.text == "left")
        #expect(BindingKey.from(keyCode: 49, modifiers: [.cmd, .shift])?.text == "cmd-shift-space")
        #expect(BindingKey.from(keyCode: 53, modifiers: [])?.text == "esc")
        #expect(BindingKey.from(keyCode: 122, modifiers: [.alt])?.text == "alt-f1")
        // Modifier-only keyCodes never produce a binding key.
        #expect(BindingKey.from(keyCode: 55, modifiers: [.cmd]) == nil)
        #expect(BindingKey.from(keyCode: 56, modifiers: [.shift]) == nil)
    }

    @Test func parsesAllModesAndBindingsFromSampleConfig() throws {
        let text = try fixture("aerospace-sample.toml")
        let bindings = ShortcutConfig.parse(baseText: text)
        let modes = ShortcutConfig.modes(in: bindings)
        #expect(modes == ["main", "service", "split"])

        let main = bindings.filter { $0.mode == "main" }
        #expect(main.count == 32)
        let ws1 = try #require(main.first { $0.rawKey == "ctrl-alt-cmd-1" })
        #expect(ws1.command == "workspace 1")
        #expect(ws1.label == "Go to desktop 1")

        let split = bindings.filter { $0.mode == "split" }
        #expect(split.count == 11)
        let left = try #require(split.first { $0.rawKey == "left" })
        #expect(left.command == "join-with left; mode main")
        #expect(left.label == "Put next to the window on the left")
    }

    @Test func detectsSameModeOtherModeAndAppHotkeyClashes() throws {
        let text = try fixture("aerospace-sample.toml")
        let bindings = ShortcutConfig.parse(baseText: text)
        let ws1 = try #require(bindings.first { $0.mode == "main" && $0.rawKey == "ctrl-alt-cmd-1" })
        let palette = try #require(HotkeySpec(parsing: "ctrl-alt-cmd-p"))
        let overview = try #require(HotkeySpec(parsing: "ctrl-alt-cmd-o"))
        let appHotkeys = [(surface: "Command palette", spec: palette), (surface: "Overview", spec: overview)]

        // Same key as another binding in main (different modifier order still clashes!)
        let sameModeKey = try #require(BindingKey(parsing: "cmd-alt-ctrl-2"))
        let sameClashes = ShortcutConfig.clashes(for: sameModeKey, inMode: "main", excludingId: ws1.id,
                                                 bindings: bindings, appHotkeys: appHotkeys)
        #expect(sameClashes.contains { $0.isBlocking })
        #expect(sameClashes.first?.message.contains("Go to desktop 2") == true)

        // Keeping its own key does not clash with itself.
        let selfKey = try #require(BindingKey(parsing: "ctrl-alt-cmd-1"))
        #expect(ShortcutConfig.clashes(for: selfKey, inMode: "main", excludingId: ws1.id,
                                       bindings: bindings, appHotkeys: appHotkeys).isEmpty)

        // Clashing with Hangar's palette or overview hotkey produces an advisory warning.
        let palKey = try #require(BindingKey(parsing: "ctrl-alt-cmd-p"))
        let palClashes = ShortcutConfig.clashes(for: palKey, inMode: "main", excludingId: ws1.id,
                                                bindings: bindings, appHotkeys: appHotkeys)
        #expect(palClashes == [.appHotkey(surface: "Command palette", keyDisplay: "⌃⌥⌘P")])
        #expect(palClashes.allSatisfy { !$0.isBlocking })

        let ovKey = try #require(BindingKey(parsing: "ctrl-alt-cmd-o"))
        let ovClashes = ShortcutConfig.clashes(for: ovKey, inMode: "main", excludingId: ws1.id,
                                               bindings: bindings, appHotkeys: appHotkeys)
        #expect(ovClashes == [.appHotkey(surface: "Overview", keyDisplay: "⌃⌥⌘O")])

        // Clashing with another mode is advisory.
        let otherKey = try #require(BindingKey(parsing: "left"))
        let otherClashes = ShortcutConfig.clashes(for: otherKey, inMode: "service", excludingId: nil,
                                                  bindings: bindings, appHotkeys: appHotkeys)
        #expect(otherClashes.contains {
            if case .otherMode(let mode, _, _) = $0 { return mode == "split" }
            return false
        })
        #expect(otherClashes.allSatisfy { !$0.isBlocking })
    }

    @Test func rebindingEditsOnlyTheKeyTokenAndPreservesEverythingElse() throws {
        let sample = """
        # Top comment
        [mode.main.binding]
        # Jump to desktop
        ctrl-alt-cmd-1 = 'workspace 1' # keep inline comment
        ctrl-alt-cmd-2 = 'workspace 2'

        [mode.split.binding]
        left = ['join-with left', 'mode main'] # array binding
        """ + "\n"
        let bindings = ShortcutConfig.parse(baseText: sample)
        let ws1 = try #require(bindings.first { $0.rawKey == "ctrl-alt-cmd-1" })
        let splitLeft = try #require(bindings.first { $0.mode == "split" && $0.rawKey == "left" })

        let updated = try ShortcutConfig.applying([
            .rebind(id: ws1.id, newKey: try #require(BindingKey(parsing: "ctrl-alt-cmd-9"))),
            .rebind(id: splitLeft.id, newKey: try #require(BindingKey(parsing: "h"))),
        ], to: sample).get()

        let expected = """
        # Top comment
        [mode.main.binding]
        # Jump to desktop
        ctrl-alt-cmd-9 = 'workspace 1' # keep inline comment
        ctrl-alt-cmd-2 = 'workspace 2'

        [mode.split.binding]
        h = ['join-with left', 'mode main'] # array binding
        """ + "\n"
        #expect(updated == expected)
    }

    @Test func rebindingRefusesDuplicateKeysInSameMode() throws {
        let sample = """
        [mode.main.binding]
        ctrl-alt-cmd-1 = 'workspace 1'
        ctrl-alt-cmd-2 = 'workspace 2'
        """ + "\n"
        let bindings = ShortcutConfig.parse(baseText: sample)
        let ws1 = try #require(bindings.first { $0.rawKey == "ctrl-alt-cmd-1" })
        let result = ShortcutConfig.applying([
            .rebind(id: ws1.id, newKey: try #require(BindingKey(parsing: "cmd-alt-ctrl-2")))
        ], to: sample)
        guard case .failure(.duplicateKey(let mode, _)) = result else {
            Issue.record("expected duplicateKey failure, got \(result)")
            return
        }
        #expect(mode == "main")
    }

    @Test func swappingTwoKeysInOneSaveSucceeds() throws {
        let sample = """
        [mode.main.binding]
        alt-1 = 'workspace 1'
        alt-2 = 'workspace 2'
        """ + "\n"
        let bindings = ShortcutConfig.parse(baseText: sample)
        let ws1 = try #require(bindings.first { $0.rawKey == "alt-1" })
        let ws2 = try #require(bindings.first { $0.rawKey == "alt-2" })
        let updated = try ShortcutConfig.applying([
            .rebind(id: ws1.id, newKey: try #require(BindingKey(parsing: "alt-2"))),
            .rebind(id: ws2.id, newKey: try #require(BindingKey(parsing: "alt-1"))),
        ], to: sample).get()
        #expect(updated == "[mode.main.binding]\nalt-2 = 'workspace 1'\nalt-1 = 'workspace 2'\n")
    }

    @Test func removeAndAddBindingPreserveCommentsAndCRLF() throws {
        let sample = "# header\r\n[mode.main.binding]\r\nalt-1 = 'workspace 1'\r\nalt-2 = 'workspace 2'\r\n\r\n[gaps]\r\ninner.horizontal = 8\r\n"
        let bindings = ShortcutConfig.parse(baseText: sample)
        let ws1 = try #require(bindings.first { $0.rawKey == "alt-1" })
        let updated = try ShortcutConfig.applying([
            .remove(id: ws1.id),
            .add(mode: "main", key: try #require(BindingKey(parsing: "alt-3")), command: "workspace 3"),
        ], to: sample).get()
        #expect(updated == "# header\r\n[mode.main.binding]\r\nalt-2 = 'workspace 2'\r\nalt-3 = 'workspace 3'\r\n\r\n[gaps]\r\ninner.horizontal = 8\r\n")
    }

    @Test func previewDescribesChangesInPlainEnglishWithDiffLines() throws {
        let sample = "[mode.main.binding]\nctrl-alt-cmd-1 = 'workspace 1'\n"
        let bindings = ShortcutConfig.parse(baseText: sample)
        let ws1 = try #require(bindings.first)
        let previews = ShortcutConfig.preview(
            edits: [.rebind(id: ws1.id, newKey: try #require(BindingKey(parsing: "ctrl-alt-cmd-9")))],
            bindings: bindings,
            baseText: sample
        )
        #expect(previews.count == 1)
        #expect(previews[0].summary == "Go to desktop 1: ⌃⌥⌘1 → ⌃⌥⌘9")
        #expect(previews[0].beforeLines == ["ctrl-alt-cmd-1 = 'workspace 1'"])
        #expect(previews[0].afterLines == ["ctrl-alt-cmd-9 = 'workspace 1'"])
    }

    @Test func handlesQuotedKeysAndMultilineArrayValues() throws {
        let sample = """
        [mode.main.binding]
        'alt-shift-1' = [
            'move-node-to-workspace 1',
            'mode main',
        ]
        """ + "\n"
        let bindings = ShortcutConfig.parse(baseText: sample)
        #expect(bindings.count == 1)
        #expect(bindings[0].rawKey == "alt-shift-1")
        #expect(bindings[0].label == "Send window to desktop 1")
        let rebound = try ShortcutConfig.applying([
            .rebind(id: bindings[0].id, newKey: try #require(BindingKey(parsing: "alt-shift-9")))
        ], to: sample).get()
        #expect(rebound.contains("alt-shift-9 = [\n    'move-node-to-workspace 1',\n    'mode main',\n]"))
        let removed = try ShortcutConfig.applying([.remove(id: bindings[0].id)], to: sample).get()
        #expect(removed == "[mode.main.binding]\n")
    }

    @Test func shortcutCategoryClassifiesStandardAeroSpaceCommands() {
        #expect(ShortcutCategory.classify(command: "workspace 1") == .desktops)
        #expect(ShortcutCategory.classify(command: "workspace-back-and-forth") == .desktops)
        #expect(ShortcutCategory.classify(command: "move-workspace-to-monitor --wrap-around next") == .desktops)

        #expect(ShortcutCategory.classify(command: "move-node-to-workspace --focus-follows-window 3") == .moveWindows)
        #expect(ShortcutCategory.classify(command: "move-node-to-monitor next") == .moveWindows)
        #expect(ShortcutCategory.classify(command: "move left") == .moveWindows)

        #expect(ShortcutCategory.classify(command: "focus left") == .focus)
        #expect(ShortcutCategory.classify(command: "focus-monitor next") == .focus)

        #expect(ShortcutCategory.classify(command: "layout tiles horizontal vertical") == .layoutAndSplits)
        #expect(ShortcutCategory.classify(command: "join-with left; mode main") == .layoutAndSplits)
        #expect(ShortcutCategory.classify(command: "balance-sizes") == .layoutAndSplits)
        #expect(ShortcutCategory.classify(command: "flatten-workspace-tree") == .layoutAndSplits)
        #expect(ShortcutCategory.classify(command: "fullscreen") == .layoutAndSplits)
        #expect(ShortcutCategory.classify(command: "resize smart +50") == .layoutAndSplits)

        #expect(ShortcutCategory.classify(command: "mode split") == .modes)
        #expect(ShortcutCategory.classify(command: "mode main") == .modes)

        #expect(ShortcutCategory.classify(command: "reload-config; mode main") == .other)
        #expect(ShortcutCategory.classify(command: "exec-and-forget open -a Terminal") == .other)
    }

    @Test func appHotkeyValidatorCatchesAeroSpaceAndCrossSurfaceClashes() throws {
        let text = try fixture("aerospace-sample.toml")
        let bindings = ShortcutConfig.parse(baseText: text)
        let overview = try #require(HotkeySpec(parsing: "ctrl-alt-cmd-o"))

        let bare = try #require(BindingKey(parsing: "p"))
        #expect(AppHotkeyValidator.validate(bare, bindings: bindings, otherSurface: ("Overview", overview)) == .needsModifier)

        let takenMain = try #require(BindingKey(parsing: "ctrl-alt-cmd-1"))
        let resMain = AppHotkeyValidator.validate(takenMain, bindings: bindings, otherSurface: ("Overview", overview))
        #expect(resMain == .clashesWithAeroSpace(mode: "main", label: "Go to desktop 1"))
        #expect(!resMain.isValid)

        let takenOther = try #require(BindingKey(parsing: "ctrl-alt-cmd-o"))
        let resOther = AppHotkeyValidator.validate(takenOther, bindings: bindings, otherSurface: ("Overview", overview))
        #expect(resOther == .clashesWithOtherSurface(surface: "Overview"))

        let freeKey = try #require(BindingKey(parsing: "ctrl-alt-cmd-j"))
        #expect(AppHotkeyValidator.validate(freeKey, bindings: bindings, otherSurface: ("Overview", overview)) == .valid)
    }
}
