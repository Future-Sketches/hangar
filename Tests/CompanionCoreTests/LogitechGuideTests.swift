import Testing
@testable import CompanionCore

@Suite struct LogitechGuideTests {
    @Test func detectsOptionsPlusByBundleIdFirstThenStandardPaths() {
        let fromBundle = LogiOptionsDetector.detect(
            bundleURL: { id in id == LogiOptionsDetector.bundleIdentifier ? "/Applications/logioptionsplus.app" : nil },
            fileExists: { _ in false }
        )
        #expect(fromBundle == .installed(appPath: "/Applications/logioptionsplus.app"))
        #expect(fromBundle.isInstalled)

        let fromPath = LogiOptionsDetector.detect(
            bundleURL: { _ in nil },
            fileExists: { $0 == "/Applications/logioptionsplus.app" }
        )
        #expect(fromPath == .installed(appPath: "/Applications/logioptionsplus.app"))

        let missing = LogiOptionsDetector.detect(
            bundleURL: { _ in nil },
            fileExists: { _ in false }
        )
        #expect(missing == .notInstalled)
        #expect(!missing.isInstalled)
        #expect(missing.appPath == nil)
    }

    @Test func buildsSuggestedMappingsWithLiveShortcutsAndValidURLs() {
        let appHotkeys: [AppHotkeyAction: HotkeySpec] = [
            .overview: HotkeySpec(parsing: "ctrl-alt-cmd-o")!,
            .palette: HotkeySpec(parsing: "ctrl-alt-cmd-p")!,
            .nextDesktop: HotkeySpec(parsing: "ctrl-alt-cmd-right")!,
        ]
        let shortcuts = ShortcutIndex(modes: [
            "main": [
                "ctrl-alt-cmd-1": "workspace 1",
                "ctrl-alt-cmd-2": "workspace 2",
                "ctrl-alt-cmd-slash": "layout tiles horizontal vertical",
                "ctrl-alt-cmd-shift-space": "layout floating tiling",
            ]
        ])
        let fp = ScreenFingerprint(displays: [])
        let setups = [makeSetup("Desk", fp), makeSetup("Laptop Only", fp)]

        let guide = LogitechGuide.build(
            appHotkeys: appHotkeys,
            shortcuts: shortcuts,
            desktops: ["1", "2", "3", "4", "5", "6"],
            setups: setups
        )

        let mouse = guide.mappings(for: .mxVertical)
        #expect(mouse.count >= 4)
        let overviewRow = mouse.first { $0.urlString == "hangar://overview" }
        #expect(overviewRow?.shortcutDisplay == "⌃⌥⌘O")
        let nextRow = mouse.first { $0.urlString == "hangar://desktop/next" }
        #expect(nextRow?.shortcutDisplay == "⌃⌥⌘→")
        let prevRow = mouse.first { $0.urlString == "hangar://desktop/prev" }
        #expect(prevRow?.shortcutDisplay == nil)

        let keyboard = guide.mappings(for: .mxKeysMini)
        #expect(keyboard.contains { $0.urlString == "hangar://desktop/1" && $0.shortcutDisplay == "⌃⌥⌘1" })
        #expect(keyboard.contains { $0.urlString == "hangar://desktop/6" })
        #expect(keyboard.contains { $0.urlString == "hangar://layout/tiles" && $0.shortcutDisplay == "⌃⌥⌘/" })
        #expect(keyboard.contains { $0.urlString == "hangar://layout/float" && $0.shortcutDisplay == "Hyper space" })

        // Every suggested mapping URL must parse cleanly through HangarURL.
        for mapping in mouse + keyboard {
            #expect(HangarURL.parse(mapping.urlString) != nil, Comment(rawValue: "Bad mapping URL: \(mapping.urlString)"))
        }

        // Full URL reference includes desktops, layouts, and saved setups.
        let allURLs = guide.urlSections.flatMap(\.items)
        #expect(allURLs.contains { $0.urlString == "hangar://setup/Desk" })
        #expect(allURLs.contains { $0.urlString == "hangar://setup/Laptop%20Only" })
        #expect(allURLs.contains { $0.urlString == "hangar://send-window/1" })
        for entry in allURLs {
            #expect(HangarURL.parse(entry.urlString) != nil, Comment(rawValue: "Bad reference URL: \(entry.urlString)"))
        }
    }

    @Test func fallsBackToAeroSpaceBindingForNextAndPrevDesktop() {
        let shortcuts = ShortcutIndex(modes: [
            "main": [
                "alt-right": "workspace --wrap-around next",
                "alt-left": "workspace --wrap-around prev",
            ]
        ])
        let guide = LogitechGuide.build(
            appHotkeys: [:],
            shortcuts: shortcuts,
            desktops: [],
            setups: []
        )
        let mouse = guide.mappings(for: .mxVertical)
        #expect(mouse.first { $0.urlString == "hangar://desktop/next" }?.shortcutDisplay == "⌥→")
        #expect(mouse.first { $0.urlString == "hangar://desktop/prev" }?.shortcutDisplay == "⌥←")
        // Defaults to desktops 1..6 when none provided.
        #expect(guide.mappings(for: .mxKeysMini).contains { $0.urlString == "hangar://desktop/6" })
    }
}
