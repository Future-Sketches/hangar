import Testing
@testable import CompanionCore

@Suite struct PaletteBuilderTests {
    static func win(_ id: Int, _ app: String, _ ws: String, _ mon: Int, title: String = "t") -> Window {
        Window(id: id, appName: app, bundleId: nil, title: title, workspace: ws, monitorId: mon)
    }

    static let windows = [win(10, "Obsidian", "1", 1, title: "Notes"), win(11, "Slack", "3", 2)]

    static func snapshot(persistent: Set<String> = [], windows: [Window] = windows) -> Snapshot {
        Snapshot.build(
            monitors: [Monitor(id: 1, name: "BIG"), Monitor(id: 2, name: "LAPTOP")],
            workspaces: [Workspace(name: "1", monitorId: 1, isVisible: true), Workspace(name: "2", monitorId: 1, isVisible: false),
                         Workspace(name: "3", monitorId: 2, isVisible: true)],
            windows: windows, persistent: persistent)
    }

    static let shortcuts = ShortcutIndex(modes: ["main": [
        "alt-2": "workspace 2", "alt-shift-2": "move-node-to-workspace --focus-follows-window 2",
        "alt-slash": "layout tiles horizontal vertical", "ctrl-alt-cmd-shift-s": "mode split",
    ], "split": ["left": "join-with left; mode main"]])

    static func items(focusedWindow: Int? = 10, focusedDesktop: String? = "1", snap: Snapshot = snapshot(),
                      setups: [Setup] = [], active: String? = nil) -> [PaletteItem] {
        PaletteBuilder.items(PaletteContext(snapshot: snap, setups: setups, activeSetupName: active, shortcuts: shortcuts,
                                            focusedWindowId: focusedWindow, focusedDesktop: focusedDesktop))
    }

    static func item(_ items: [PaletteItem], _ title: String) -> PaletteItem? { items.first { $0.title == title } }

    @Test func goesToEveryDesktopExceptTheOneYouAreOn() {
        let titles = Self.items().map(\.title)
        #expect(titles.contains("Go to Desktop 2"))
        #expect(titles.contains("Go to Desktop 3"))
        #expect(!titles.contains("Go to Desktop 1"))
    }

    @Test func aDesktopRowNamesItsScreenOnlyWhenThereAreSeveral() {
        #expect(Self.item(Self.items(), "Go to Desktop 2")?.subtitle == "BIG")
        let one = Snapshot.build(monitors: [Monitor(id: 1, name: "ONLY")],
                                 workspaces: [Workspace(name: "1", monitorId: 1, isVisible: true), Workspace(name: "2", monitorId: 1, isVisible: false)],
                                 windows: [], persistent: [])
        #expect(Self.item(Self.items(snap: one), "Go to Desktop 2")?.subtitle == nil)
    }

    @Test func goesToEachWindowByAppNameWithTheTitleBelow() {
        let it = Self.item(Self.items(), "Go to Obsidian")
        #expect(it?.command == .aero(.focusWindow(10)))
        #expect(it?.subtitle == "Notes · Desktop 1")
        #expect(it?.keywords.contains("Notes") == true)
    }

    @Test func sendsEveryWindowToEveryOtherDesktopAndScreen() {
        let items = Self.items()
        #expect(Self.item(items, "Send Obsidian to Desktop 2")?.command == .aero(.moveWindow(10, toWorkspace: "2")))
        #expect(Self.item(items, "Send Obsidian to the screen LAPTOP")?.command == .aero(.moveWindowToMonitor(10, monitorId: 2)))
        #expect(Self.item(items, "Send Slack to Desktop 1")?.command == .aero(.moveWindow(11, toWorkspace: "1")))
    }

    @Test func neverSendsAWindowWhereItAlreadyIs() {
        let titles = Self.items().map(\.title)
        #expect(!titles.contains("Send Obsidian to Desktop 1"))
        #expect(!titles.contains("Send Obsidian to the screen BIG"))
        #expect(!titles.contains("Send Slack to Desktop 3"))
    }

    @Test func oneScreenOffersNoScreenTargets() {
        let one = Snapshot.build(monitors: [Monitor(id: 1, name: "ONLY")],
                                 workspaces: [Workspace(name: "1", monitorId: 1, isVisible: true), Workspace(name: "2", monitorId: 1, isVisible: false)],
                                 windows: [Self.win(10, "Obsidian", "1", 1)], persistent: [])
        #expect(!Self.items(snap: one).contains { $0.title.contains("the screen") })
    }

    @Test func shortcutsAreFilledWhereTheKeysExist() {
        let items = Self.items()
        #expect(Self.item(items, "Go to Desktop 2")?.shortcut == "⌥2")
        #expect(Self.item(items, "Go to Desktop 3")?.shortcut == nil)
        #expect(Self.item(items, "Side by side ↔ one above the other")?.shortcut == "⌥/")
        #expect(Self.item(items, "Put next to the window on the left")?.shortcut == "Hyper S, then ←")
    }

    @Test func aSendShowsItsKeysOnlyForTheFocusedWindow() {
        let items = Self.items(focusedWindow: 10)
        #expect(Self.item(items, "Send Obsidian to Desktop 2")?.shortcut == "⌥⇧2")
        #expect(Self.item(items, "Send Slack to Desktop 2")?.shortcut == nil)
    }

    @Test func layoutActionsNeedAFocusedWindowWeKnow() {
        #expect(Self.item(Self.items(focusedWindow: 10), "Stack like tabs")?.command == .aero(.toggleAccordion(10)))
        #expect(Self.item(Self.items(focusedWindow: nil), "Stack like tabs") == nil)
        #expect(Self.item(Self.items(focusedWindow: 999), "Stack like tabs") == nil)
        #expect(Self.item(Self.items(focusedWindow: 10), "Put next to the window above")?.command == .aero(.joinWith(10, .up)))
        #expect(Self.item(Self.items(focusedWindow: 10), "Float or snap back to the grid")?.subtitle == "Obsidian")
    }

    @Test func desktopActionsNeedAFocusedDesktop() {
        #expect(Self.item(Self.items(focusedDesktop: "1"), "Make all the same size")?.command == .aero(.balanceSizes(workspace: "1")))
        #expect(Self.item(Self.items(focusedDesktop: "1"), "Undo all splits")?.command == .aero(.flatten(workspace: "1")))
        #expect(Self.item(Self.items(focusedDesktop: nil), "Undo all splits") == nil)
    }

    @Test func tidyUpIsOfferedOnlyForStrayDesktopsWithWindows() {
        let snap = Self.snapshot(persistent: ["1", "2"], windows: Self.windows) // desktop 3 is stray and has Slack
        #expect(Self.item(Self.items(snap: snap), "Tidy up Desktop 3")?.command == .tidyUp(desktop: "3"))
        #expect(Self.item(Self.items(snap: Self.snapshot(persistent: ["1", "2", "3"])), "Tidy up Desktop 3") == nil)
        #expect(!Self.items().contains { $0.title.hasPrefix("Tidy up") }) // no persistent list → nothing is stray
    }

    @Test func setupsExceptTheActiveOne() {
        let fp = ScreenFingerprint(displays: [])
        let a = makeSetup("Desk", fp)
        let b = makeSetup("Laptop", fp)
        let items = Self.items(setups: [a, b], active: "Desk")
        #expect(Self.item(items, "Switch to Laptop")?.command == .chooseSetup(b.id))
        #expect(Self.item(items, "Switch to Desk") == nil)
    }

    @Test func theAppsOwnCommandsAreAlwaysThere() {
        let items = Self.items(focusedWindow: nil, focusedDesktop: nil, snap: Snapshot(screens: []))
        #expect(Self.item(items, "Open overview")?.command == .openOverview)
        #expect(Self.item(items, "Open overview")?.shortcut == nil)
        #expect(Self.item(items, "Open settings")?.command == .openSettings)
        #expect(Self.item(items, "Undo last change")?.command == .undoLastChange)
        #expect(Self.item(items, "Show shortcuts")?.command == .showShortcuts)
        #expect(Self.item(items, "Show tips")?.command == .showTips)
        #expect(Self.item(items, "Logitech Options+ setup")?.command == .openLogitechSettings)
        #expect(Self.item(items, "macOS desktop shortcuts")?.command == .openMacOSShortcuts)
        #expect(Self.item(items, "Restore macOS shortcuts")?.command == .restoreMacOSShortcuts)

        let withBackup = PaletteBuilder.items(PaletteContext(
            snapshot: Snapshot(screens: []), setups: [], activeSetupName: nil, shortcuts: Self.shortcuts,
            focusedWindowId: nil, focusedDesktop: nil, macOSShortcutsBackupCount: 3))
        #expect(Self.item(withBackup, "Restore macOS shortcuts")?.subtitle?.contains("3") == true)

        let withBackupAndBindings = PaletteBuilder.items(PaletteContext(
            snapshot: Snapshot(screens: []), setups: [], activeSetupName: nil, shortcuts: Self.shortcuts,
            focusedWindowId: nil, focusedDesktop: nil, macOSShortcutsBackupCount: 4, macOSShortcutsAddedBindingsCount: 2))
        let subtitle = Self.item(withBackupAndBindings, "Restore macOS shortcuts")?.subtitle ?? ""
        #expect(subtitle.contains("4 macOS shortcuts") && subtitle.contains("2 AeroSpace bindings"))

        let withKey = PaletteBuilder.items(PaletteContext(
            snapshot: Snapshot(screens: []), setups: [], activeSetupName: nil, shortcuts: Self.shortcuts,
            focusedWindowId: nil, focusedDesktop: nil, overviewHotkey: "⌃⌥⌘O"))
        #expect(Self.item(withKey, "Open overview")?.shortcut == "⌃⌥⌘O")
    }

    @Test func idsAreUnique() {
        let ids = Self.items().map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func windowRowsAreRememberedByAppNotByWindowId() {
        let a = Self.item(Self.items(), "Send Obsidian to Desktop 2")!
        #expect(!a.memoryKey.contains("10"))
        #expect(a.memoryKey.contains("Obsidian"))
    }

    @Test func desktopsAreSortedNumericallyAcrossMonitors() {
        let snap = Snapshot.build(
            monitors: [Monitor(id: 1, name: "A"), Monitor(id: 2, name: "B")],
            workspaces: [
                Workspace(name: "5", monitorId: 1, isVisible: true),
                Workspace(name: "10", monitorId: 1, isVisible: false),
                Workspace(name: "3", monitorId: 2, isVisible: true),
                Workspace(name: "1", monitorId: 2, isVisible: false),
                Workspace(name: "2", monitorId: 1, isVisible: false),
            ],
            windows: [], persistent: []
        )
        let desktopTitles = Self.items(focusedWindow: nil, focusedDesktop: nil, snap: snap)
            .filter { $0.category == .desktops }
            .map(\.title)
        #expect(desktopTitles == [
            "Go to Desktop 1",
            "Go to Desktop 2",
            "Go to Desktop 3",
            "Go to Desktop 5",
            "Go to Desktop 10",
        ])
    }

    @Test func everyItemCarriesExpectedCategoryAndWindowBundleId() {
        let w = Window(id: 10, appName: "Obsidian", bundleId: "md.obsidian", title: "Notes", workspace: "1", monitorId: 1)
        let snap = Self.snapshot(windows: [w])
        let setup = makeSetup("Desk", ScreenFingerprint(displays: []))
        let items = Self.items(focusedWindow: 10, focusedDesktop: "1", snap: snap, setups: [setup], active: nil)

        #expect(Self.item(items, "Go to Desktop 2")?.category == .desktops)
        let goWin = Self.item(items, "Go to Obsidian")
        #expect(goWin?.category == .windows)
        #expect(goWin?.bundleId == "md.obsidian")
        let sendWin = Self.item(items, "Send Obsidian to Desktop 2")
        #expect(sendWin?.category == .windows)
        #expect(sendWin?.bundleId == "md.obsidian")
        #expect(Self.item(items, "Stack like tabs")?.category == .layout)
        #expect(Self.item(items, "Switch to Desk")?.category == .setups)
        #expect(Self.item(items, "Open settings")?.category == .app)
        #expect(Self.item(items, "Show tips")?.category == .app)
    }

    @Test func showTipsIsSearchableByHelpTipsModesAndWelcome() {
        let items = Self.items(focusedWindow: nil, focusedDesktop: nil, snap: Snapshot(screens: []))
        for query in ["help", "tips", "modes", "welcome"] {
            let results = PaletteSearch.search(items, query: query, history: PaletteHistory(), limit: 20)
            #expect(results.contains { $0.item.command == .showTips }, Comment(rawValue: "query '\(query)' should match Show tips"))
        }
    }
}
