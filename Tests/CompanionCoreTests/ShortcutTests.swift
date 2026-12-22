import Testing
@testable import CompanionCore

@Suite struct ShortcutTests {
    @Test func rendersKeys() {
        #expect(KeySymbols.render("left") == "←")
        #expect(KeySymbols.render("slash") == "/")
        #expect(KeySymbols.render("comma") == ",")
        #expect(KeySymbols.render("esc") == "esc")
        #expect(KeySymbols.render("enter") == "↩")
        #expect(KeySymbols.render("b") == "B")
        #expect(KeySymbols.render("f5") == "F5")
    }

    @Test func rendersModifiers() {
        #expect(KeySymbols.render("alt-shift-left") == "⌥⇧←")
        #expect(KeySymbols.render("cmd-ctrl-alt-shift-s") == "Hyper S")
        #expect(KeySymbols.render("alt-slash") == "⌥/")
    }

    let main = ["alt-h": "focus left", "ctrl-alt-shift-cmd-s": "mode split", "alt-1": "workspace 1"]
    let split = [
        "left": "join-with left; mode main", "right": "join-with right; mode main",
        "slash": "layout tiles horizontal vertical; mode main", "esc": "mode main", "enter": "mode main",
    ]

    @Test func directShortcutInMain() {
        let idx = ShortcutIndex(modes: ["main": main, "split": split])
        #expect(idx.shortcut(forCommand: "focus left") == "⌥H")
    }

    @Test func shortcutInASubModeNamesTheEntryKey() {
        let idx = ShortcutIndex(modes: ["main": main, "split": split])
        #expect(idx.shortcut(forCommand: "join-with left") == "Hyper S, then ←")
        #expect(idx.shortcut(forCommand: "layout tiles horizontal vertical") == "Hyper S, then /")
    }

    @Test func noShortcutIsNil() {
        let idx = ShortcutIndex(modes: ["main": main, "split": split])
        #expect(idx.shortcut(forCommand: "balance-sizes") == nil)
    }

    @Test func guideGroupsKeysWithTheSameLabel() {
        let rows = KeyGuide.rows(bindings: split)
        #expect(rows.count == 4)
        let close = rows.last!
        #expect(close.label == "Close")
        #expect(close.keys == ["esc", "↩"])
        #expect(rows.first!.keys == ["←"])   // arrows first, in ← ↓ ↑ → order
        #expect(rows.map(\.label).contains("Side by side ↔ one above the other"))
    }

    @Test func guideIsEmptyForNoBindings() {
        #expect(KeyGuide.rows(bindings: [:]).isEmpty)
    }

    // MARK: toast copy
    @Test func noticesBecomePlainToasts() {
        let fp = ScreenFingerprint(displays: [])
        #expect(ToastCopy.make(for: .switched(to: "Desk"))?.text == "Switched to Desk")
        #expect(ToastCopy.make(for: .importedHandEdit)?.text == "Picked up your edit")
        #expect(ToastCopy.make(for: .none) == nil)
        let closest = ToastCopy.make(for: .usingClosest(setup: "Desk", newName: "LG + laptop", fingerprint: fp))
        #expect(closest?.text == "New setup: LG + laptop · using Desk")
        #expect(closest?.saveFingerprint == fp)
        #expect(ToastCopy.make(for: .rejected("Unknown key 'foo'\n"))?.text == "Couldn't save: Unknown key 'foo'. Nothing changed.")
        #expect(ToastCopy.make(for: .rejected("AeroSpace isn't running. Nothing was changed."))?.text
                == "AeroSpace isn't running. Nothing was changed.")
        #expect(ToastCopy.make(for: .readOnly(version: "1.0.0"))?.text.contains("1.0.0") == true)
    }

    @Test func undoOutcomesBecomeToasts() {
        #expect(ToastCopy.undo(.applied) == "Undid the last change")
        #expect(ToastCopy.undo(.unchanged) == "Nothing to undo")
        #expect(ToastCopy.undo(.rejected(reason: "bad")) == "Couldn't undo: bad. Nothing changed.")
        #expect(ToastCopy.undo(.aeroSpaceUnavailable) == "AeroSpace isn't running. Nothing was changed.")
        #expect(ToastCopy.undo(.changedOnDisk) == "The config changed while undoing. Nothing was changed.")
        #expect(ToastCopy.undo(UndoResult.editedSince).contains("edited the config since"))
        #expect(ToastCopy.undo(UndoResult.readOnly(version: "1.0.0")).contains("1.0.0"))
    }

    @Test func onlyRealConfigChangesAreWorthReReadingShortcuts() {
        #expect(SwitchNotice.none.changedConfig == false)
        #expect(SwitchNotice.rejected("x").changedConfig == false)
        #expect(SwitchNotice.readOnly(version: "1.0.0").changedConfig == false)
        #expect(SwitchNotice.switched(to: "Desk").changedConfig == true)
        #expect(SwitchNotice.importedHandEdit.changedConfig == true)
    }
}
