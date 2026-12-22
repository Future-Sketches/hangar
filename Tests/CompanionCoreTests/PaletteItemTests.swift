import Testing
@testable import CompanionCore

@Suite struct PaletteItemTests {
    @Test func configCommandIsWhatABindingWouldHold() {
        #expect(AeroAction.focusWorkspace("3").configCommand == "workspace 3")
        #expect(AeroAction.focusNextWorkspace.configCommand == "workspace next")
        #expect(AeroAction.focusPrevWorkspace.configCommand == "workspace prev")
        #expect(AeroAction.workspaceBackAndForth.configCommand == "workspace-back-and-forth")
        #expect(AeroAction.toggleFullscreen(9).configCommand == "fullscreen")
        #expect(AeroAction.moveWindow(9, toWorkspace: "3").configCommand == "move-node-to-workspace 3")
        #expect(AeroAction.joinWith(9, .left).configCommand == "join-with left")
        #expect(AeroAction.toggleOrientation(9).configCommand == "layout tiles horizontal vertical")
        #expect(AeroAction.toggleAccordion(9).configCommand == "layout accordion horizontal vertical")
        #expect(AeroAction.toggleFloating(9).configCommand == "layout floating tiling")
        #expect(AeroAction.balanceSizes(workspace: "2").configCommand == "balance-sizes")
        #expect(AeroAction.flatten(workspace: "2").configCommand == "flatten-workspace-tree")
    }

    @Test func actionsWithNoPlainBindingHaveNone() {
        #expect(AeroAction.focusWindow(9).configCommand == nil)
        #expect(AeroAction.moveWindowToMonitor(9, monitorId: 2).configCommand == nil)
    }

    @Test func aBindingWrittenWithFlagsIsStillFound() {
        let main = ["ctrl-alt-cmd-shift-3": "move-node-to-workspace --focus-follows-window 3",
                    "ctrl-alt-cmd-n": "focus-monitor --wrap-around next"]
        let idx = ShortcutIndex(modes: ["main": main])
        #expect(idx.shortcut(forCommand: "move-node-to-workspace 3") == "Hyper 3")
        #expect(idx.shortcut(forCommand: "move-node-to-workspace 4") == nil)
        #expect(idx.shortcut(forCommand: "focus-monitor next") != nil)
    }

    @Test func aFlagOnTheAskedCommandIsIgnoredToo() {
        let idx = ShortcutIndex(modes: ["main": ["alt-1": "workspace 1"]])
        #expect(idx.shortcut(forCommand: "workspace --foo 1") == "⌥1")
    }
}
