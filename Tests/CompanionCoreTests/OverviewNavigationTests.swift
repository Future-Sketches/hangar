import CoreGraphics
import Testing
@testable import CompanionCore

@Suite struct OverviewNavigationTests {
    private func twoScreenTargets() -> [OverviewNavTarget] {
        // Left screen: 2x2 grid (1, 2 on top row; 3, 4 on bottom row)
        // Right screen: 1x2 grid (5, 6 side by side)
        [
            OverviewNavTarget(id: "1", screenId: 1, screenName: "Left", displayIndex: 0,
                              frame: CGRect(x: 0, y: 0, width: 200, height: 140), isVisible: true,
                              label: "Mail", appNames: ["Mail"], windowCount: 1),
            OverviewNavTarget(id: "2", screenId: 1, screenName: "Left", displayIndex: 0,
                              frame: CGRect(x: 220, y: 0, width: 200, height: 140), isVisible: false,
                              label: "Notes", appNames: ["Notes"], windowCount: 1),
            OverviewNavTarget(id: "3", screenId: 1, screenName: "Left", displayIndex: 0,
                              frame: CGRect(x: 0, y: 160, width: 200, height: 140), isVisible: false,
                              label: nil, appNames: ["Browser", "Terminal"], windowCount: 2),
            OverviewNavTarget(id: "4", screenId: 1, screenName: "Left", displayIndex: 0,
                              frame: CGRect(x: 220, y: 160, width: 200, height: 140), isVisible: false,
                              label: "Design", appNames: ["Editor"], windowCount: 1),
            OverviewNavTarget(id: "5", screenId: 2, screenName: "Right", displayIndex: 1,
                              frame: CGRect(x: 600, y: 0, width: 200, height: 140), isVisible: true,
                              label: "Chat", appNames: ["Messenger"], windowCount: 1),
            OverviewNavTarget(id: "6", screenId: 2, screenName: "Right", displayIndex: 1,
                              frame: CGRect(x: 820, y: 0, width: 200, height: 140), isVisible: false,
                              label: nil, appNames: ["Music"], windowCount: 1),
        ]
    }

    @Test func selectsCurrentDesktopOnOpenAndConfirmsWithReturnOrSpace() {
        var nav = OverviewNavigator(targets: twoScreenTargets(), initialFocusedDesktopId: "3")
        #expect(nav.selectedDesktopId == "3")
        #expect(nav.handle(.confirm) == .activate(desktopId: "3"))

        // Falls back to first visible desktop when focused desktop isn't specified.
        let navDefault = OverviewNavigator(targets: twoScreenTargets(), initialFocusedDesktopId: nil)
        #expect(navDefault.selectedDesktopId == "1")
    }

    @Test func arrowKeysNavigateByGeometryAcrossRowsAndScreens() {
        var nav = OverviewNavigator(targets: twoScreenTargets(), initialFocusedDesktopId: "1")
        #expect(nav.handle(.arrow(.right)) == .selectionChanged(desktopId: "2"))
        #expect(nav.handle(.arrow(.down)) == .selectionChanged(desktopId: "4"))
        #expect(nav.handle(.arrow(.left)) == .selectionChanged(desktopId: "3"))
        #expect(nav.handle(.arrow(.up)) == .selectionChanged(desktopId: "1"))

        // Moving right from 2 crosses into the right screen's top-left card (5), then 6, then wraps to 1.
        _ = nav.handle(.arrow(.right)) // 2
        #expect(nav.handle(.arrow(.right)) == .selectionChanged(desktopId: "5"))
        #expect(nav.handle(.arrow(.right)) == .selectionChanged(desktopId: "6"))
        #expect(nav.handle(.arrow(.right)) == .selectionChanged(desktopId: "1"))
    }

    @Test func tabCyclesBetweenScreensAndShiftTabCyclesBackward() {
        var nav = OverviewNavigator(targets: twoScreenTargets(), initialFocusedDesktopId: "3")
        #expect(nav.handle(.tab(backward: false)) == .selectionChanged(desktopId: "5")) // visible desktop on Right screen
        #expect(nav.handle(.tab(backward: false)) == .selectionChanged(desktopId: "1")) // visible desktop on Left screen
        #expect(nav.handle(.tab(backward: true)) == .selectionChanged(desktopId: "5"))
    }

    @Test func digitsOneThroughNineJumpStraightToDesktop() {
        var nav = OverviewNavigator(targets: twoScreenTargets(), initialFocusedDesktopId: "1")
        #expect(nav.handle(.character("4")) == .activate(desktopId: "4"))
        #expect(nav.handle(.character("9")) == .ignored) // no desktop 9
    }

    @Test func typingLettersFiltersAndJumpsByDesktopLabelOrAppName() {
        var nav = OverviewNavigator(targets: twoScreenTargets(), initialFocusedDesktopId: "1")
        // Type "not" -> matches desktop 2 ("Notes")
        _ = nav.handle(.character("n"))
        _ = nav.handle(.character("o"))
        _ = nav.handle(.character("t"))
        #expect(nav.filterQuery == "not")
        #expect(nav.selectedDesktopId == "2")
        #expect(nav.matchingDesktopIds == ["2"])
        #expect(nav.handle(.confirm) == .activate(desktopId: "2"))

        // Backspace clears filter back to empty
        _ = nav.handle(.backspace)
        _ = nav.handle(.backspace)
        _ = nav.handle(.backspace)
        #expect(nav.filterQuery.isEmpty)

        // Type "term" -> matches desktop 3 via app name "Terminal"
        for ch in "term" {
            _ = nav.handle(.character(String(ch)))
        }
        #expect(nav.selectedDesktopId == "3")
        #expect(nav.matchingDesktopIds == ["3"])
    }

    @Test func voiceOverDescriptionIncludesLabelScreenWindowCountAndApps() {
        let targets = twoScreenTargets()
        let labels = DesktopLabels(["1": "Mail"])
        let desc = OverviewNavigator.voiceOverDescription(for: targets[0], labels: labels)
        #expect(desc.contains("Desktop 1 · Mail"))
        #expect(desc.contains("Left"))
        #expect(desc.contains("1 window"))
        #expect(desc.contains("current"))
    }

    @Test func floatingWindowOverTiledOccludesOnlyUnderlyingTileLabel() {
        let tiledLeft = MiniWindowTile(windowId: 1, rect: CGRect(x: 0, y: 0, width: 0.5, height: 1), zIndex: 0)
        let tiledRight = MiniWindowTile(windowId: 2, rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1), zIndex: 1)
        let floating = MiniWindowTile(windowId: 3, rect: CGRect(x: 0.1, y: 0.2, width: 0.35, height: 0.5), isFloating: true, zIndex: 100)

        let layout = DesktopMiniLayout(desktopId: "1", source: .live, aspectRatio: 1.6, tiles: [tiledLeft, tiledRight, floating])
        let occluded = layout.occludedLabelWindowIds()
        // Floating (3) overlaps tiledLeft (1), so 1's label is hidden; 2 does not overlap; 3 is topmost so keeps its label.
        #expect(occluded == [1])

        // Dragging floating window 3 away reveals tiledLeft (1)'s label again.
        #expect(layout.occludedLabelWindowIds(ignoring: 3).isEmpty)

        // Adjacent non-overlapping tiles never occlude each other.
        let tiledOnly = DesktopMiniLayout(desktopId: "2", source: .live, aspectRatio: 1.6, tiles: [tiledLeft, tiledRight])
        #expect(tiledOnly.occludedLabelWindowIds().isEmpty)

        // Two overlapping floating windows: lower floating window is occluded, topmost keeps label.
        let floatTop = MiniWindowTile(windowId: 4, rect: CGRect(x: 0.15, y: 0.25, width: 0.3, height: 0.4), isFloating: true, zIndex: 101)
        let twoFloats = DesktopMiniLayout(desktopId: "3", source: .live, aspectRatio: 1.6, tiles: [tiledLeft, floating, floatTop])
        #expect(twoFloats.occludedLabelWindowIds() == [1, 3])
    }
}
