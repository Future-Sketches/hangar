import Testing
@testable import CompanionCore

@Suite struct AppRuleFollowTests {
    private func sampleRules() -> [AppRuleEntry] {
        let base = """
        [[on-window-detected]]
        if.app-id = 'com.example.mail'
        run = 'move-node-to-workspace 2'

        [[on-window-detected]]
        if.app-id = 'com.example.chat'
        run = 'move-node-to-workspace 3'

        [[on-window-detected]]
        if.app-id = 'com.example.calc'
        run = 'layout floating'
        """
        return AppRulesConfig.parse(baseText: base)
    }

    @Test func settingsAreOffByDefaultAndRoundTripThroughStore() throws {
        let dir = makeTempDir()
        let store = AppRuleFollowStore(directory: dir)
        let defaults = store.load()
        #expect(defaults.globalEnabled == false)
        #expect(defaults.shouldFollow(bundleId: "com.example.mail") == false)

        var updated = defaults
        updated.globalEnabled = true
        updated.setRuleEnabled(false, for: "com.example.chat")
        #expect(updated.shouldFollow(bundleId: "com.example.mail") == true)
        #expect(updated.shouldFollow(bundleId: "com.example.chat") == false)

        try store.save(updated)
        #expect(store.load() == updated)
    }

    @Test func followsOnlyWhenUserRecentlyLaunchedOrActivatedRuledApp() {
        var tracker = AppRuleFollowTracker()
        let rules = sampleRules()
        let settings = AppRuleFollowSettings(globalEnabled: true)

        // Background window without user launch/activation: NEVER follows!
        let bg = tracker.evaluate(
            bundleId: "com.example.mail",
            rules: rules,
            settings: settings,
            currentFocusedWorkspace: "1",
            now: makeDate(1_000)
        )
        #expect(bg == .ignore(.noRecentUserAction))

        // User launches Mail at t=1000, window detected at t=1001.2 (within 2 s) -> follows to desktop 2!
        tracker.recordUserAction(bundleId: "com.example.mail", at: makeDate(1_000))
        let launched = tracker.evaluate(
            bundleId: "com.example.mail",
            rules: rules,
            settings: settings,
            currentFocusedWorkspace: "1",
            now: makeDate(1_001.2)
        )
        #expect(launched == .follow(workspace: "2", bundleId: "com.example.mail"))

        // Second window from the exact same launch burst is deduplicated.
        let secondWindow = tracker.evaluate(
            bundleId: "com.example.mail",
            rules: rules,
            settings: settings,
            currentFocusedWorkspace: "1",
            now: makeDate(1_001.4)
        )
        #expect(secondWindow == .ignore(.duplicateWithinBurst))

        // Activation older than 2 seconds expires -> never follows!
        tracker.recordUserAction(bundleId: "com.example.chat", at: makeDate(1_000))
        let expired = tracker.evaluate(
            bundleId: "com.example.chat",
            rules: rules,
            settings: settings,
            currentFocusedWorkspace: "1",
            now: makeDate(1_002.5)
        )
        #expect(expired == .ignore(.userActionExpired))
    }

    @Test func respectsGlobalTogglePerRuleToggleFloatingRulesAndContextGuards() {
        var tracker = AppRuleFollowTracker()
        let rules = sampleRules()
        tracker.recordUserAction(bundleId: "com.example.mail", at: makeDate(500))
        tracker.recordUserAction(bundleId: "com.example.chat", at: makeDate(500))
        tracker.recordUserAction(bundleId: "com.example.calc", at: makeDate(500))
        tracker.recordUserAction(bundleId: "com.example.unruled", at: makeDate(500))

        // Global off -> ignored.
        #expect(tracker.evaluate(
            bundleId: "com.example.mail",
            rules: rules,
            settings: AppRuleFollowSettings(globalEnabled: false),
            currentFocusedWorkspace: "1",
            now: makeDate(500.5)
        ) == .ignore(.disabledGlobally))

        // Per-rule off -> ignored for that app while other ruled apps still follow.
        let perRuleOff = AppRuleFollowSettings(globalEnabled: true, perRuleEnabled: ["com.example.chat": false])
        #expect(tracker.evaluate(
            bundleId: "com.example.chat",
            rules: rules,
            settings: perRuleOff,
            currentFocusedWorkspace: "1",
            now: makeDate(500.5)
        ) == .ignore(.disabledForRule))

        // Floating rule and unruled app -> ignored.
        #expect(tracker.evaluate(
            bundleId: "com.example.calc",
            rules: rules,
            settings: perRuleOff,
            currentFocusedWorkspace: "1",
            now: makeDate(500.5)
        ) == .ignore(.noDesktopRule))
        #expect(tracker.evaluate(
            bundleId: "com.example.unruled",
            rules: rules,
            settings: perRuleOff,
            currentFocusedWorkspace: "1",
            now: makeDate(500.5)
        ) == .ignore(.noDesktopRule))

        // Already on target desktop -> ignored.
        #expect(tracker.evaluate(
            bundleId: "com.example.mail",
            rules: rules,
            settings: perRuleOff,
            currentFocusedWorkspace: "2",
            now: makeDate(500.5)
        ) == .ignore(.alreadyOnTargetDesktop))

        // Overview open or read-only -> ignored.
        #expect(tracker.evaluate(
            bundleId: "com.example.mail",
            rules: rules,
            settings: perRuleOff,
            currentFocusedWorkspace: "1",
            isOverviewOpen: true,
            now: makeDate(500.5)
        ) == .ignore(.overviewOpen))
        #expect(tracker.evaluate(
            bundleId: "com.example.mail",
            rules: rules,
            settings: perRuleOff,
            currentFocusedWorkspace: "1",
            isReadOnly: true,
            now: makeDate(500.5)
        ) == .ignore(.readOnly))
    }
}
