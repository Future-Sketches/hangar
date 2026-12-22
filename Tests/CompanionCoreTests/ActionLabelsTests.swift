import Testing
@testable import CompanionCore

@Suite struct ActionLabelsTests {
    @Test(arguments: [
        ("join-with left; mode main", "Put next to the window on the left"),
        ("join-with right; mode main", "Put next to the window on the right"),
        ("join-with up; mode main", "Put next to the window above"),
        ("join-with down; mode main", "Put next to the window below"),
        ("layout tiles horizontal vertical", "Side by side ↔ one above the other"),
        ("layout accordion horizontal vertical; mode main", "Stack like tabs"),
        ("balance-sizes; mode main", "Make all the same size"),
        ("flatten-workspace-tree; mode main", "Undo all splits"),
        ("layout floating tiling; mode main", "Float or snap back to the grid"),
        ("workspace 3", "Go to desktop 3"),
        ("workspace --wrap-around next", "Go to next desktop"),
        ("workspace --wrap-around prev", "Go to previous desktop"),
        ("move-node-to-workspace 4", "Send window to desktop 4"),
        ("move-node-to-workspace --focus-follows-window 4", "Send window to desktop 4"),
        ("focus-monitor --wrap-around next", "Go to the next screen"),
        ("move-node-to-monitor --wrap-around next", "Send window to the next screen"),
        ("move-workspace-to-monitor --wrap-around next", "Send this desktop to the next screen"),
        ("move-workspace-to-monitor --workspace 2 1", "Send this desktop to screen 1"),
        ("swap left", "Swap with window on the left"),
        ("swap dfs-next", "Swap with next window"),
        ("mode main", "Close"),
        ("mode split", "Enter split mode"),
        ("workspace-back-and-forth", "Switch to previous desktop"),
        ("focus left", "Focus window on the left"),
        ("focus right", "Focus window on the right"),
        ("focus up", "Focus window above"),
        ("focus down", "Focus window below"),
        ("move left", "Move window left"),
        ("move down", "Move window down"),
        ("fullscreen", "Toggle full screen"),
        ("resize smart -50", "Shrink window"),
        ("resize smart +50", "Grow window"),
        ("reload-config; mode main", "Reload AeroSpace config"),
        ("close-all-windows-but-current; mode main", "Close all other windows"),
        ("volume up", "volume up"),
    ])
    func labels(command: String, expected: String) {
        #expect(ActionLabels.label(forCommand: command) == expected)
    }

    @Test func labelOfSplitBinding() {
        #expect(ActionLabels.label(forCommand: "join-with left; mode main") == "Put next to the window on the left")
    }

    @Test func unknownCommandShownRaw() {
        #expect(ActionLabels.label(forCommand: "volume up") == "volume up")
    }
}
