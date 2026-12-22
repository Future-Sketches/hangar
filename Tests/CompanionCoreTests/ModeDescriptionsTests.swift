import Testing
@testable import CompanionCore

@Suite struct ModeDescriptionsTests {
    private let sampleTOML = """
    [mode.main.binding]
    ctrl-alt-cmd-shift-s = 'mode split'
    alt-shift-semicolon = 'mode service'
    ctrl-alt-cmd-1 = 'workspace 1'

    [mode.split.binding]
    left = ['join-with left', 'mode main']
    esc = 'mode main'

    [mode.service.binding]
    r = ['reload-config', 'mode main']
    esc = 'mode main'

    [mode.resize.binding]
    minus = 'resize smart -50'
    esc = 'mode main'
    """

    @Test func mainModeHasPlainSummaryAndNoEntryOrExit() {
        let bindings = ShortcutConfig.parse(baseText: sampleTOML)
        let info = ModeDescriptions.describe(mode: "main", bindings: bindings)
        #expect(info.name == "main")
        #expect(info.title == "Main mode")
        #expect(info.summary.contains("Always active"))
        #expect(info.entryShortcut == nil)
        #expect(info.exitHint == nil)
    }

    @Test func splitAndServiceModesResolveEntryShortcutsDynamically() {
        let bindings = ShortcutConfig.parse(baseText: sampleTOML)

        let split = ModeDescriptions.describe(mode: "split", bindings: bindings)
        #expect(split.title == "Split mode")
        #expect(split.summary.contains("splitting"))
        #expect(split.entryShortcut == "Hyper S")
        #expect(split.exitHint == "Press Esc to return to Main")

        let service = ModeDescriptions.describe(mode: "service", bindings: bindings)
        #expect(service.title == "Service mode")
        #expect(service.summary.contains("maintenance"))
        #expect(service.entryShortcut == "⌥⇧;")
        #expect(service.exitHint == "Press Esc to return to Main")
    }

    @Test func customUnboundModeGetsClearFallbackSummary() {
        let bindings = ShortcutConfig.parse(baseText: sampleTOML)
        let resize = ModeDescriptions.describe(mode: "resize", bindings: bindings)
        #expect(resize.name == "resize")
        #expect(resize.title == "Resize mode")
        #expect(resize.summary == "Custom AeroSpace mode.")
        #expect(resize.entryShortcut == nil)
        #expect(resize.exitHint == "Press Esc to return to Main")
    }

    @Test func shortcutIndexOverloadMatchesBindingsOverload() {
        let index = ShortcutIndex(modes: [
            "main": [
                "ctrl-alt-cmd-shift-s": "mode split",
                "alt-shift-r": "mode resize",
            ],
            "split": ["esc": "mode main"],
            "resize": ["esc": "mode main"],
        ])
        let split = ModeDescriptions.describe(mode: "split", shortcuts: index)
        #expect(split.entryShortcut == "Hyper S")
        #expect(split.exitHint == "Press Esc to return to Main")

        let resize = ModeDescriptions.describe(mode: "resize", shortcuts: index)
        #expect(resize.entryShortcut == "⌥⇧R")
        #expect(resize.summary == "Custom AeroSpace mode.")
    }
}
