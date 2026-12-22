import Testing
@testable import CompanionCore

@Suite struct AppRulesEditorTests {
    @Test func parsesAllRulesFromSampleConfig() throws {
        let text = try fixture("aerospace-sample.toml")
        let entries = AppRulesConfig.parse(baseText: text)
        let managed = entries.compactMap(\.managed)
        let custom = entries.compactMap(\.custom)

        #expect(custom.isEmpty)
        #expect(managed.count == 20)
        #expect(managed.first { $0.bundleId == "com.tinyspeck.slackmacgap" }?.action == .desktop("2"))
        #expect(managed.first { $0.bundleId == "md.obsidian" }?.action == .desktop("6"))
        #expect(managed.first { $0.bundleId == "com.1password.1password" }?.action == .alwaysFloating)
        #expect(managed.first { $0.bundleId == "com.apple.finder" }?.action == .alwaysFloating)
    }

    @Test func classifiesUnknownAndComplexRulesAsCustomAndNeverLosesThem() throws {
        let sample = """
        # Custom title rule
        [[on-window-detected]]
        if.app-id = 'com.google.Chrome'
        if.window-title-regex-substring = 'Picture in Picture'
        run = 'layout floating'

        # Custom multi-command rule
        [[on-window-detected]]
        if.app-id = 'com.tinyspeck.slackmacgap'
        check-further-callbacks = true
        run = ['layout floating', 'move-node-to-workspace 2']

        # Subtable syntax rule
        [[on-window-detected]]
        [on-window-detected.if]
        app-id = 'com.apple.Safari'
        run = 'move-node-to-workspace 4'

        # Simple managed rule
        [[on-window-detected]]
        if.app-id = 'md.obsidian'
        run = 'move-node-to-workspace 6'
        """ + "\n"

        let entries = AppRulesConfig.parse(baseText: sample)
        #expect(entries.count == 4)
        #expect(entries.compactMap(\.custom).count == 3)
        let obsidian = try #require(entries.compactMap(\.managed).first)
        #expect(obsidian.bundleId == "md.obsidian")

        // Editing obsidian and adding a rule for Chrome must NOT touch any of the 3 custom rules.
        let updated = try AppRulesConfig.applying([
            .update(id: obsidian.id, action: .alwaysFloating),
            .add(bundleId: "com.google.Chrome", action: .desktop("4")),
        ], to: sample).get()

        #expect(updated.contains("if.window-title-regex-substring = 'Picture in Picture'"))
        #expect(updated.contains("check-further-callbacks = true"))
        #expect(updated.contains("run = ['layout floating', 'move-node-to-workspace 2']"))
        #expect(updated.contains("[on-window-detected.if]"))
        #expect(updated.contains("if.app-id = 'md.obsidian'\nrun = 'layout floating'"))
        // The new simple rule for Chrome was appended alongside the custom PiP rule.
        let reparsed = AppRulesConfig.parse(baseText: updated)
        #expect(reparsed.compactMap(\.custom).count == 3)
        #expect(reparsed.compactMap(\.managed).count == 2)
        #expect(reparsed.compactMap(\.managed).first { $0.bundleId == "com.google.Chrome" }?.action == .desktop("4"))
    }

    @Test func updatingExistingRuleReplacesOnlyRunLineAndPreservesComments() throws {
        let sample = """
        # 2 trabalho
        [[on-window-detected]]
        if.app-id = 'com.tinyspeck.slackmacgap'
        run = 'move-node-to-workspace 2' # work desk

        # 6 notas
        [[on-window-detected]]
        if.app-id = 'md.obsidian'
        run = 'move-node-to-workspace 6'
        """ + "\n"
        let entries = AppRulesConfig.parse(baseText: sample)
        let slack = try #require(entries.compactMap(\.managed).first { $0.bundleId == "com.tinyspeck.slackmacgap" })
        let updated = try AppRulesConfig.applying([.update(id: slack.id, action: .desktop("5"))], to: sample).get()
        let expected = """
        # 2 trabalho
        [[on-window-detected]]
        if.app-id = 'com.tinyspeck.slackmacgap'
        run = 'move-node-to-workspace 5' # work desk

        # 6 notas
        [[on-window-detected]]
        if.app-id = 'md.obsidian'
        run = 'move-node-to-workspace 6'
        """ + "\n"
        #expect(updated == expected)
    }

    @Test func removingManagedRuleLeavesCommentsAndOtherRulesIntactAndRefusesCustomRule() throws {
        let sample = """
        # Work apps
        [[on-window-detected]]
        if.app-id = 'com.tinyspeck.slackmacgap'
        run = 'move-node-to-workspace 2'
        # Notes
        [[on-window-detected]]
        if.app-id = 'md.obsidian'
        run = 'move-node-to-workspace 6'
        [[on-window-detected]]
        if.app-id = 'com.apple.Safari'
        if.window-title-regex-substring = 'Downloads'
        run = 'layout floating'
        """ + "\n"
        let entries = AppRulesConfig.parse(baseText: sample)
        let slack = try #require(entries.compactMap(\.managed).first { $0.bundleId == "com.tinyspeck.slackmacgap" })
        let custom = try #require(entries.compactMap(\.custom).first)

        // Trying to remove a custom rule is refused.
        let refused = AppRulesConfig.applying([.remove(id: custom.id)], to: sample)
        guard case .failure(.ruleNotFound) = refused else {
            Issue.record("expected custom rule removal to be refused, got \(refused)")
            return
        }

        let updated = try AppRulesConfig.applying([.remove(id: slack.id)], to: sample).get()
        #expect(!updated.contains("com.tinyspeck.slackmacgap"))
        #expect(updated.contains("# Notes"))
        #expect(updated.contains("md.obsidian"))
        #expect(updated.contains("if.window-title-regex-substring = 'Downloads'"))
    }

    @Test func addingRuleForExistingManagedAppUpdatesInPlaceAndPreservesCRLF() throws {
        let sample = "config-version = 2\r\n\r\n[[on-window-detected]]\r\nif.app-id = 'md.obsidian'\r\nrun = 'move-node-to-workspace 6'\r\n"
        let updated = try AppRulesConfig.applying([
            .add(bundleId: "md.obsidian", action: .desktop("3")),
            .add(bundleId: "com.tinyspeck.slackmacgap", action: .alwaysFloating),
        ], to: sample).get()
        #expect(updated.components(separatedBy: "\n").count == updated.components(separatedBy: "\r\n").count)
        let reparsed = AppRulesConfig.parse(baseText: updated).compactMap(\.managed)
        #expect(reparsed.count == 2)
        #expect(reparsed.first { $0.bundleId == "md.obsidian" }?.action == .desktop("3"))
        #expect(reparsed.first { $0.bundleId == "com.tinyspeck.slackmacgap" }?.action == .alwaysFloating)
    }

    @Test func plainLanguagePreviewIncludesScreenNameWhenMultipleScreensExist() throws {
        let sample = """
        [[on-window-detected]]
        if.app-id = 'com.1password.1password'
        run = 'layout floating'
        """ + "\n"
        let entries = AppRulesConfig.parse(baseText: sample)
        let onePass = try #require(entries.compactMap(\.managed).first)
        let multi = Snapshot.build(
            monitors: [Monitor(id: 1, name: "Samsung"), Monitor(id: 2, name: "Built-in")],
            workspaces: [Workspace(name: "1", monitorId: 2, isVisible: true), Workspace(name: "2", monitorId: 1, isVisible: true)],
            windows: [], persistent: ["1", "2"]
        )
        let previews = AppRulesConfig.preview(
            edits: [
                .add(bundleId: "com.tinyspeck.slackmacgap", action: .desktop("2")),
                .update(id: onePass.id, action: .desktop("1")),
            ],
            entries: entries,
            baseText: sample,
            appNames: ["com.tinyspeck.slackmacgap": "Slack", "com.1password.1password": "1Password"],
            snapshot: multi
        )
        #expect(previews.count == 2)
        #expect(previews[0].summary == "Slack will open on desktop 2, on Samsung.")
        #expect(previews[0].beforeLines.isEmpty)
        #expect(previews[0].afterLines == ["[[on-window-detected]]", "if.app-id = 'com.tinyspeck.slackmacgap'", "run = 'move-node-to-workspace 2'"])
        #expect(previews[1].summary == "1Password will open on desktop 1, on Built-in (was always floating).")

        // Single-screen snapshot omits the screen name.
        let single = Snapshot.build(
            monitors: [Monitor(id: 1, name: "Built-in")],
            workspaces: [Workspace(name: "2", monitorId: 1, isVisible: true)],
            windows: [], persistent: ["2"]
        )
        let singlePreview = AppRulesConfig.preview(
            edits: [.add(bundleId: "com.tinyspeck.slackmacgap", action: .desktop("2")), .remove(id: onePass.id)],
            entries: entries,
            baseText: sample,
            appNames: ["com.tinyspeck.slackmacgap": "Slack", "com.1password.1password": "1Password"],
            snapshot: single
        )
        #expect(singlePreview[0].summary == "Slack will open on desktop 2.")
        #expect(singlePreview[1].summary == "1Password will no longer have an automatic rule (was always floating).")
    }

    @Test func mergedRunningAppsDeduplicatesAndSorts() {
        let merged = RunningApp.merged([
            [RunningApp(bundleId: "com.b", name: "Beta"), RunningApp(bundleId: "com.a", name: "")],
            [RunningApp(bundleId: "com.a", name: "Alpha"), RunningApp(bundleId: "com.b", name: "Beta 2")],
        ])
        #expect(merged == [
            RunningApp(bundleId: "com.a", name: "Alpha"),
            RunningApp(bundleId: "com.b", name: "Beta"),
        ])
    }
}
