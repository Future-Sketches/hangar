import Testing
@testable import CompanionCore

@Suite struct HangarURLTests {
    @Test(arguments: [
        ("hangar://overview", HangarURLAction.overview),
        ("hangar://overview/", .overview),
        ("HANGAR://OVERVIEW", .overview),
        ("hangar://palette", .palette),
        ("hangar://settings", .settings(nil)),
        ("hangar://settings/general", .settings(.general)),
        ("hangar://settings/shortcuts", .settings(.shortcuts)),
        ("hangar://settings/app-rules", .settings(.appRules)),
        ("hangar://settings/apprules", .settings(.appRules)),
        ("hangar://settings/logitech", .settings(.logitech)),
        ("hangar://settings/macos-shortcuts", .settings(.macOSShortcuts)),
        ("hangar://settings/macos", .settings(.macOSShortcuts)),
        ("hangar://settings/spaces", .settings(.macOSShortcuts)),
        ("hangar://settings/about", .settings(.about)),
        ("hangar://macos-shortcuts", .settings(.macOSShortcuts)),
        ("hangar://macos-shortcuts/restore", .restoreMacOSShortcuts),
        ("hangar://restore-macos-shortcuts", .restoreMacOSShortcuts),
        ("hangar://tips", .tips),
        ("hangar://shortcuts", .shortcuts),
        ("hangar://undo", .undo),
        ("hangar://desktop/1", .desktop("1")),
        ("hangar://desktop/6", .desktop("6")),
        ("hangar://desktop/Work", .desktop("Work")),
        ("hangar://desktop/next", .nextDesktop),
        ("hangar://desktop/prev", .previousDesktop),
        ("hangar://desktop/previous", .previousDesktop),
        ("hangar://next-desktop", .nextDesktop),
        ("hangar://prev-desktop", .previousDesktop),
        ("hangar://previous-desktop", .previousDesktop),
        ("hangar://desktop/back", .backAndForthDesktop),
        ("hangar://desktop/back-and-forth", .backAndForthDesktop),
        ("hangar://send-window/3", .sendWindow(desktop: "3")),
        ("hangar://send-window/Notes", .sendWindow(desktop: "Notes")),
        ("hangar://layout/tiles", .layout(.tiles)),
        ("hangar://layout/toggle-orientation", .layout(.tiles)),
        ("hangar://layout/accordion", .layout(.accordion)),
        ("hangar://layout/tabs", .layout(.accordion)),
        ("hangar://layout/float", .layout(.float)),
        ("hangar://layout/floating", .layout(.float)),
        ("hangar://layout/fullscreen", .layout(.fullscreen)),
        ("hangar://layout/balance", .layout(.balance)),
        ("hangar://layout/balance-sizes", .layout(.balance)),
        ("hangar://layout/flatten", .layout(.flatten)),
        ("hangar://layout/reset", .layout(.flatten)),
        ("hangar://layout/join-left", .layout(.joinLeft)),
        ("hangar://layout/join-right", .layout(.joinRight)),
        ("hangar://layout/join-up", .layout(.joinUp)),
        ("hangar://layout/join-down", .layout(.joinDown)),
        ("hangar://layout/swap-left", .layout(.swapLeft)),
        ("hangar://layout/swap-right", .layout(.swapRight)),
        ("hangar://layout/swap-up", .layout(.swapUp)),
        ("hangar://layout/swap-down", .layout(.swapDown)),
        ("hangar://setup/Desk", .setup("Desk")),
        ("hangar://setup/Desk%203%20Screens", .setup("Desk 3 Screens")),
        ("hangar://setup/550E8400-E29B-41D4-A716-446655440000", .setup("550E8400-E29B-41D4-A716-446655440000")),
    ])
    func parsesValidURLs(raw: String, expected: HangarURLAction) {
        #expect(HangarURL.parse(raw) == expected)
        if let url = makeURL(raw) {
            #expect(HangarURL.parse(url) == expected)
        }
    }

    @Test(arguments: [
        "",
        "not a url",
        "https://overview",
        "http://desktop/1",
        "file:///Applications/Hangar.app",
        "hangar://",
        "hangar:///overview",
        "hangar://unknown",
        "hangar://overview/extra",
        "hangar://palette/extra",
        "hangar://tips/extra",
        "hangar://shortcuts/extra",
        "hangar://undo/extra",
        "hangar://settings/unknown",
        "hangar://settings/general/extra",
        "hangar://macos-shortcuts/unknown",
        "hangar://macos-shortcuts/restore/extra",
        "hangar://restore-macos-shortcuts/extra",
        "hangar://desktop",
        "hangar://desktop/",
        "hangar://desktop/1/2",
        "hangar://desktop/--flag",
        "hangar://desktop/_hidden",
        "hangar://desktop/a%20b",
        "hangar://desktop/a,b",
        "hangar://desktop/focused",
        "hangar://send-window",
        "hangar://send-window/",
        "hangar://send-window/next",
        "hangar://send-window/--window-id",
        "hangar://send-window/1/2",
        "hangar://layout",
        "hangar://layout/",
        "hangar://layout/unknown",
        "hangar://layout/tiles/extra",
        "hangar://setup",
        "hangar://setup/",
        "hangar://setup/%20%20",
        "hangar://setup/Desk/Extra",
        "hangar://user@overview",
        "hangar://overview:8080",
        "hangar://overview\n",
    ])
    func rejectsMalformedOrUnknownURLs(raw: String) {
        #expect(HangarURL.parse(raw) == nil)
    }

    @Test func formattingRoundTripsEveryAction() {
        let actions: [HangarURLAction] = [
            .overview,
            .palette,
            .settings(nil),
            .settings(.general),
            .settings(.shortcuts),
            .settings(.appRules),
            .settings(.logitech),
            .settings(.macOSShortcuts),
            .settings(.about),
            .restoreMacOSShortcuts,
            .tips,
            .shortcuts,
            .undo,
            .desktop("1"),
            .desktop("Code"),
            .nextDesktop,
            .previousDesktop,
            .backAndForthDesktop,
            .sendWindow(desktop: "2"),
            .setup("Desk Setup"),
        ] + HangarLayoutCommand.allCases.map { .layout($0) }

        for action in actions {
            let formatted = HangarURL.format(action)
            #expect(formatted.hasPrefix("hangar://"))
            #expect(HangarURL.parse(formatted) == action, Comment(rawValue: "Round-trip failed for \(formatted)"))
        }
    }

    @Test func layoutCommandsProvidePlainLabelsAndConfigCommands() {
        for cmd in HangarLayoutCommand.allCases {
            #expect(!cmd.label.isEmpty)
            #expect(!cmd.configCommand.isEmpty)
        }
        #expect(HangarLayoutCommand.tiles.configCommand == "layout tiles horizontal vertical")
        #expect(HangarLayoutCommand.accordion.configCommand == "layout accordion horizontal vertical")
        #expect(HangarLayoutCommand.float.configCommand == "layout floating tiling")
        #expect(HangarLayoutCommand.fullscreen.configCommand == "fullscreen")
        #expect(HangarLayoutCommand.balance.configCommand == "balance-sizes")
        #expect(HangarLayoutCommand.flatten.configCommand == "flatten-workspace-tree")
    }
}
