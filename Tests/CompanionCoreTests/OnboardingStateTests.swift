import Testing
@testable import CompanionCore

@Suite struct OnboardingStateTests {
    @Test func freshInstallShowsWelcomeAndCompletionOrResetUpdatesState() {
        let store = OnboardingStore(storage: InMemoryOnboardingStore())
        #expect(store.shouldShowOnLaunch)

        store.markCompleted()
        #expect(!store.shouldShowOnLaunch)

        store.reset()
        #expect(store.shouldShowOnLaunch)
    }

    @Test func welcomeStepsProgressAndBoundCleanly() {
        #expect(WelcomeStep.totalSteps == 4)
        #expect(WelcomeStep.welcome.isFirst)
        #expect(!WelcomeStep.welcome.isLast)
        #expect(WelcomeStep.welcome.previous == nil)
        #expect(WelcomeStep.welcome.next == .surfaces)
        #expect(WelcomeStep.surfaces.next == .modes)
        #expect(WelcomeStep.modes.next == .safeConfig)
        #expect(WelcomeStep.safeConfig.isLast)
        #expect(WelcomeStep.safeConfig.next == nil)
    }

    @Test func contentInterpolatesLiveHotkeysAndFallsBackCleanlyWhenNil() {
        let toml = """
        [mode.main.binding]
        ctrl-alt-cmd-shift-s = 'mode split'
        alt-shift-semicolon = 'mode service'

        [mode.split.binding]
        left = ['join-with left', 'mode main']

        [mode.service.binding]
        r = ['reload-config', 'mode main']
        """
        let bindings = ShortcutConfig.parse(baseText: toml)

        let live = WelcomeContent.build(
            paletteHotkey: "⌃⌥⌘P",
            overviewHotkey: "⌃⌥⌘O",
            bindings: bindings,
            activeSetupName: "Office desk"
        )
        #expect(live.surfaces.count == 3)
        #expect(live.surfaces.first { $0.id == "palette" }?.shortcutBadge == "⌃⌥⌘P")
        #expect(live.surfaces.first { $0.id == "overview" }?.shortcutBadge == "⌃⌥⌘O")
        #expect(live.modes.map(\.name) == ["main", "split", "service"])
        #expect(live.modes.first { $0.name == "split" }?.entryShortcut == "Hyper S")
        #expect(live.modes.first { $0.name == "service" }?.entryShortcut == "⌥⇧;")
        #expect(live.hasSubModes)
        #expect(live.activeSetupSummary.contains("Office desk"))

        let fallback = WelcomeContent.build(
            paletteHotkey: nil,
            overviewHotkey: "   ",
            bindings: [],
            activeSetupName: nil
        )
        #expect(fallback.surfaces.first { $0.id == "palette" }?.shortcutBadge == "menu bar")
        #expect(fallback.surfaces.first { $0.id == "overview" }?.shortcutBadge == "menu bar")
        #expect(fallback.modes.isEmpty)
        #expect(!fallback.hasSubModes)
    }

    @Test func contentCoversZeroOneAndMultiModeConfigsViaShortcutIndex() {
        let zero = WelcomeContent.build(
            paletteHotkey: "⌃⌥⌘P",
            overviewHotkey: "⌃⌥⌘O",
            shortcuts: ShortcutIndex(modes: [:]),
            activeSetupName: nil
        )
        #expect(zero.modes.isEmpty)
        #expect(!zero.hasSubModes)

        let one = WelcomeContent.build(
            paletteHotkey: "⌃⌥⌘P",
            overviewHotkey: "⌃⌥⌘O",
            shortcuts: ShortcutIndex(modes: ["main": ["alt-1": "workspace 1"]]),
            activeSetupName: "Laptop only"
        )
        #expect(one.modes.map(\.name) == ["main"])
        #expect(!one.hasSubModes)

        let multi = WelcomeContent.build(
            paletteHotkey: "⌃⌥⌘P",
            overviewHotkey: "⌃⌥⌘O",
            shortcuts: ShortcutIndex(modes: [
                "main": ["ctrl-alt-cmd-shift-s": "mode split"],
                "split": ["esc": "mode main"],
            ]),
            activeSetupName: "Desk"
        )
        #expect(multi.modes.map(\.name) == ["main", "split"])
        #expect(multi.hasSubModes)
        #expect(multi.modes[1].entryShortcut == "Hyper S")
    }
}
