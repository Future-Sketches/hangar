import CoreGraphics
import Testing
@testable import CompanionCore

@Suite struct OverviewDropTests {
    let box = CGRect(x: 100, y: 100, width: 200, height: 100)

    @Test func directionOpposites() {
        #expect(Direction.left.opposite == .right)
        #expect(Direction.right.opposite == .left)
        #expect(Direction.up.opposite == .down)
        #expect(Direction.down.opposite == .up)
    }

    @Test func detectsOuterEdgesAndLeavesCenterForDesktop() {
        #expect(OverviewHitTest.edge(of: CGPoint(x: 110, y: 150), in: box) == .left)
        #expect(OverviewHitTest.edge(of: CGPoint(x: 290, y: 150), in: box) == .right)
        #expect(OverviewHitTest.edge(of: CGPoint(x: 200, y: 108), in: box) == .up)
        #expect(OverviewHitTest.edge(of: CGPoint(x: 200, y: 192), in: box) == .down)
        #expect(OverviewHitTest.edge(of: CGPoint(x: 200, y: 150), in: box) == nil)
        #expect(OverviewHitTest.edge(of: CGPoint(x: 50, y: 150), in: box) == nil)
    }

    @Test func cornersPickNearestNormalizedEdge() {
        // 4 px from left (2% of 200) vs 10 px from top (10% of 100) → left wins
        #expect(OverviewHitTest.edge(of: CGPoint(x: 104, y: 110), in: box) == .left)
        // 20 px from left (10% of 200) vs 2 px from top (2% of 100) → up wins
        #expect(OverviewHitTest.edge(of: CGPoint(x: 120, y: 102), in: box) == .up)
    }

    @Test func tinyBoxStillResolvesEdgesWithoutCrashing() {
        let tiny = CGRect(x: 0, y: 0, width: 10, height: 10)
        #expect(OverviewHitTest.edge(of: CGPoint(x: 1, y: 5), in: tiny) == .left)
        #expect(OverviewHitTest.edge(of: CGPoint(x: 5, y: 9), in: tiny) == .down)
        #expect(OverviewHitTest.edge(of: CGPoint(x: 0, y: 0), in: .zero) == nil)
    }

    @Test func hitTestPrefersWindowEdgeOverDesktopOverScreenAndIgnoresSelf() {
        let windows = [
            WindowDropBox(windowId: 10, desktop: "1", rect: CGRect(x: 20, y: 40, width: 160, height: 60)),
            WindowDropBox(windowId: 11, desktop: "1", rect: CGRect(x: 20, y: 110, width: 160, height: 60)),
        ]
        let desktops = ["1": CGRect(x: 10, y: 20, width: 180, height: 180)]
        let screens = [1: CGRect(x: 0, y: 0, width: 400, height: 300)]

        // Left edge of window 11 while dragging window 10 → windowEdge.
        #expect(OverviewHitTest.hit(at: CGPoint(x: 25, y: 140), dragging: 10, windows: windows, desktops: desktops, screens: screens)
            == .windowEdge(windowId: 11, desktop: "1", edge: .left))

        // Center of window 11 while dragging window 10 → falls through to desktop 1.
        #expect(OverviewHitTest.hit(at: CGPoint(x: 100, y: 140), dragging: 10, windows: windows, desktops: desktops, screens: screens)
            == .desktop("1"))

        // Left edge of dragged window 10 itself → ignored, falls through to desktop 1.
        #expect(OverviewHitTest.hit(at: CGPoint(x: 25, y: 70), dragging: 10, windows: windows, desktops: desktops, screens: screens)
            == .desktop("1"))

        // Empty area of screen 1 → screen 1.
        #expect(OverviewHitTest.hit(at: CGPoint(x: 300, y: 150), dragging: 10, windows: windows, desktops: desktops, screens: screens)
            == .screen(1))

        // Outside everything → nil.
        #expect(OverviewHitTest.hit(at: CGPoint(x: 500, y: 500), dragging: 10, windows: windows, desktops: desktops, screens: screens) == nil)
    }

    func snap() -> Snapshot {
        let w1 = Window(id: 10, appName: "Obsidian", bundleId: nil, title: "Notes", workspace: "1", monitorId: 1)
        let w2 = Window(id: 11, appName: "VS Code", bundleId: nil, title: "App.swift", workspace: "1", monitorId: 1)
        let w3 = Window(id: 12, appName: "Slack", bundleId: nil, title: "General", workspace: "2", monitorId: 2)
        return Snapshot(screens: [
            Screen(id: 1, name: "BIG", desktops: [
                Desktop(id: "1", isVisible: true, isStray: false, windows: [w1, w2]),
                Desktop(id: "3", isVisible: false, isStray: false, windows: []),
            ]),
            Screen(id: 2, name: "LAPTOP", desktops: [
                Desktop(id: "2", isVisible: true, isStray: false, windows: [w3]),
            ]),
        ])
    }

    @Test func sameDesktopEdgeDropPlansJoinWithOppositeDirection() {
        let s = snap()
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .windowEdge(windowId: 11, desktop: "1", edge: .left), in: s)
            == [.joinWith(10, .right)])
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .windowEdge(windowId: 11, desktop: "1", edge: .right), in: s)
            == [.joinWith(10, .left)])
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .windowEdge(windowId: 11, desktop: "1", edge: .up), in: s)
            == [.joinWith(10, .down)])
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .windowEdge(windowId: 11, desktop: "1", edge: .down), in: s)
            == [.joinWith(10, .up)])
    }

    @Test func crossDesktopEdgeDropMovesThenJoins() {
        let s = snap()
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .windowEdge(windowId: 12, desktop: "2", edge: .right), in: s)
            == [.moveWindow(10, toWorkspace: "2"), .joinWith(10, .left)])
    }

    @Test func noOpDropsReturnEmptyActions() {
        let s = snap()
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .windowEdge(windowId: 10, desktop: "1", edge: .left), in: s).isEmpty)
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .desktop("1"), in: s).isEmpty)
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .screen(1), in: s).isEmpty)
    }

    @Test func desktopAndScreenDropsDelegateToMoveActions() {
        let s = snap()
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .desktop("3"), in: s) == [.moveWindow(10, toWorkspace: "3")])
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .screen(2), in: s) == [.moveWindowToMonitor(10, monitorId: 2)])
    }

    @Test func plainEnglishLabelsForEveryDropKind() {
        let s = snap()
        #expect(OverviewDropPlanner.label(for: .desktop("3"), in: s) == "Move to Desktop 3")
        #expect(OverviewDropPlanner.label(for: .screen(2), in: s) == "Move to LAPTOP")
        #expect(OverviewDropPlanner.label(for: .windowEdge(windowId: 11, desktop: "1", edge: .left), in: s) == "Put on the left of VS Code")
        #expect(OverviewDropPlanner.label(for: .windowEdge(windowId: 11, desktop: "1", edge: .right), in: s) == "Put on the right of VS Code")
        #expect(OverviewDropPlanner.label(for: .windowEdge(windowId: 11, desktop: "1", edge: .up), in: s) == "Put above VS Code")
        #expect(OverviewDropPlanner.label(for: .windowEdge(windowId: 11, desktop: "1", edge: .down), in: s) == "Put below VS Code")
        #expect(OverviewDropPlanner.label(for: .windowEdge(windowId: 999, desktop: "1", edge: .up), in: s) == "Put above")
        #expect(OverviewDropPlanner.label(for: .windowSwap(windowId: 11, desktop: "1"), in: s) == "Swap with VS Code")
        #expect(OverviewDropPlanner.label(for: .windowSwap(windowId: 999, desktop: "1"), in: s) == "Swap windows")
    }

    @Test func sameDesktopCenterHitsWindowSwapWhileCrossDesktopFallsThrough() {
        let windows = [
            WindowDropBox(windowId: 10, desktop: "1", rect: CGRect(x: 20, y: 40, width: 140, height: 100)),
            WindowDropBox(windowId: 11, desktop: "1", rect: CGRect(x: 170, y: 40, width: 140, height: 100)),
            WindowDropBox(windowId: 12, desktop: "2", rect: CGRect(x: 420, y: 40, width: 140, height: 100)),
            WindowDropBox(windowId: 13, desktop: "1", rect: CGRect(x: 100, y: 60, width: 80, height: 60), isFloating: true),
        ]
        let desktops = [
            "1": CGRect(x: 10, y: 20, width: 320, height: 150),
            "2": CGRect(x: 410, y: 20, width: 180, height: 150),
        ]
        let screens = [1: CGRect(x: 0, y: 0, width: 700, height: 300)]

        // Same desktop center of sibling tiled window → swap
        #expect(OverviewHitTest.hit(
            at: CGPoint(x: 240, y: 90),
            dragging: 10,
            draggingDesktop: "1",
            windows: windows,
            desktops: desktops,
            screens: screens
        ) == .windowSwap(windowId: 11, desktop: "1"))

        // Cross-desktop center of window 12 → desktop 2
        #expect(OverviewHitTest.hit(
            at: CGPoint(x: 490, y: 90),
            dragging: 10,
            draggingDesktop: "1",
            windows: windows,
            desktops: desktops,
            screens: screens
        ) == .desktop("2"))

        // Floating window never steals swap target
        #expect(OverviewHitTest.hit(
            at: CGPoint(x: 140, y: 90),
            dragging: 10,
            draggingDesktop: "1",
            windows: windows,
            desktops: desktops,
            screens: screens
        ) == .desktop("1"))
    }

    @Test func layoutAwareSwapPlansAdjacentMultiStepAndTwoWindowSchematic() {
        let w1 = Window(id: 10, appName: "A", bundleId: nil, title: "", workspace: "1", monitorId: 1, layout: .hTiles)
        let w2 = Window(id: 11, appName: "B", bundleId: nil, title: "", workspace: "1", monitorId: 1, layout: .hTiles)
        let w3 = Window(id: 12, appName: "C", bundleId: nil, title: "", workspace: "1", monitorId: 1, layout: .hTiles)
        let s3 = Snapshot(screens: [
            Screen(id: 1, name: "BIG", desktops: [
                Desktop(id: "1", isVisible: true, isStray: false, windows: [w1, w2, w3], rootLayout: .hTiles),
            ]),
        ])
        let liveThree = ["1": DesktopMiniLayout(desktopId: "1", source: .live, aspectRatio: 1.6, tiles: [
            MiniWindowTile(windowId: 10, rect: CGRect(x: 0, y: 0, width: 0.33, height: 1)),
            MiniWindowTile(windowId: 11, rect: CGRect(x: 0.33, y: 0, width: 0.34, height: 1)),
            MiniWindowTile(windowId: 12, rect: CGRect(x: 0.67, y: 0, width: 0.33, height: 1)),
        ])]

        // Adjacent swap (10 ↔ 11): single atomic swap right
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .windowSwap(windowId: 11, desktop: "1"), in: s3, layouts: liveThree)
            == [.swap(10, .right)])

        // Separated swap (10 ↔ 12 with 11 in between): moves 10 past 11 & 12, then 12 back past 11
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .windowSwap(windowId: 12, desktop: "1"), in: s3, layouts: liveThree)
            == [.swap(10, .right), .swap(10, .right), .swap(12, .left)])

        // 2-window schematic desktop uses wrap-around dfs-next so orientation never matters
        let s2 = Snapshot(screens: [
            Screen(id: 1, name: "BIG", desktops: [
                Desktop(id: "1", isVisible: false, isStray: false, windows: [w1, w2], rootLayout: .hTiles),
            ]),
        ])
        let schematicTwo = ["1": DesktopMiniLayout(desktopId: "1", source: .schematic, aspectRatio: 1.6, tiles: [
            MiniWindowTile(windowId: 10, rect: CGRect(x: 0, y: 0, width: 0.5, height: 1)),
            MiniWindowTile(windowId: 11, rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)),
        ])]
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .windowSwap(windowId: 11, desktop: "1"), in: s2, layouts: schematicTwo)
            == [.swapDFS(10, next: true)])
    }

    @Test func layoutAwareSameDesktopEdgeJoinUsesActualNeighborDirectionAndOrder() {
        let s = snap()
        let live = ["1": DesktopMiniLayout(desktopId: "1", source: .live, aspectRatio: 1.6, tiles: [
            MiniWindowTile(windowId: 10, rect: CGRect(x: 0, y: 0, width: 0.5, height: 1)),
            MiniWindowTile(windowId: 11, rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)),
        ])]

        // 10 is left of 11. Dropping 10 on 11's top edge: join-with right already puts 10 on top.
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .windowEdge(windowId: 11, desktop: "1", edge: .up), in: s, layouts: live)
            == [.joinWith(10, .right)])

        // Dropping 10 on 11's bottom edge: join-with right puts 10 on top, then swap down puts 10 below 11.
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .windowEdge(windowId: 11, desktop: "1", edge: .down), in: s, layouts: live)
            == [.joinWith(10, .right), .swap(10, .down)])

        // Dropping 10 on 11's far right edge swaps 10 to the right of 11.
        #expect(OverviewDropPlanner.actions(windowId: 10, onto: .windowEdge(windowId: 11, desktop: "1", edge: .right), in: s, layouts: live)
            == [.swap(10, .right)])
    }
}
