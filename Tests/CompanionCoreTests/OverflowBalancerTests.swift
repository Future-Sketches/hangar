import CoreGraphics
import Testing
@testable import CompanionCore

@Suite struct OverflowBalancerTests {
    private func win(
        _ id: Int,
        app: String,
        ws: String = "3",
        mon: Int = 1,
        layout: WindowLayout? = .hTiles,
        fullscreen: Bool = false
    ) -> Window {
        Window(id: id, appName: app, bundleId: nil, title: "", workspace: ws, monitorId: mon, layout: layout, isFullscreen: fullscreen)
    }

    @Test func detectsRightEdgeOverflowOnLaptopAndRunsOnce() {
        var balancer = OverflowBalancer()
        let laptop = DisplayBoundsInfo(
            name: "Built-in Retina Display",
            frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            isMain: true
        )
        let snap = Snapshot(screens: [
            Screen(id: 1, name: "Built-in Retina Display", desktops: [
                Desktop(id: "3", isVisible: true, isStray: false, windows: [
                    win(10, app: "cmux", ws: "3", layout: .hTiles),
                    win(11, app: "Claude", ws: "3", layout: .hTiles),
                ], rootLayout: .hTiles),
            ]),
        ])
        let bounds: [Int: WindowBoundsInfo] = [
            10: WindowBoundsInfo(windowId: 10, frame: CGRect(x: 8, y: 38, width: 1352, height: 1071)),
            11: WindowBoundsInfo(windowId: 11, frame: CGRect(x: 1368, y: 38, width: 600, height: 1071)), // maxX = 1968
        ]

        let first = balancer.check(snapshot: snap, windowBounds: bounds, displayBounds: [laptop])
        #expect(first.count == 1)
        #expect(first[0].desktopId == "3")
        #expect(first[0].details == [
            OverflowDetail(windowId: 11, appName: "Claude", edge: .right, overflowPoints: 240),
        ])
        #expect(first[0].logMessage.contains("desktop 3"))
        #expect(first[0].logMessage.contains("Claude"))
        #expect(first[0].logMessage.contains("240 pt"))

        // Calling again with the same windows on the same screen does NOT repeat balance-sizes.
        let second = balancer.check(snapshot: snap, windowBounds: bounds, displayBounds: [laptop])
        #expect(second.isEmpty)
    }

    @Test func reArmsWhenDesktopWindowsChangeOrDisplaySizeChanges() {
        var balancer = OverflowBalancer()
        let laptop = DisplayBoundsInfo(name: "Built-in", frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), isMain: true)
        let smaller = DisplayBoundsInfo(name: "Built-in", frame: CGRect(x: 0, y: 0, width: 1440, height: 900), isMain: true)

        let snapA = Snapshot(screens: [
            Screen(id: 1, name: "Built-in", desktops: [
                Desktop(id: "3", isVisible: true, isStray: false, windows: [
                    win(10, app: "cmux"),
                    win(11, app: "Claude"),
                ]),
            ]),
        ])
        let boundsOverflow: [Int: WindowBoundsInfo] = [
            10: WindowBoundsInfo(windowId: 10, frame: CGRect(x: 0, y: 0, width: 1352, height: 900)),
            11: WindowBoundsInfo(windowId: 11, frame: CGRect(x: 1360, y: 0, width: 600, height: 900)),
        ]

        #expect(balancer.check(snapshot: snapA, windowBounds: boundsOverflow, displayBounds: [laptop]).count == 1)
        #expect(balancer.check(snapshot: snapA, windowBounds: boundsOverflow, displayBounds: [laptop]).isEmpty)

        // Adding a third window changes the desktop's windows → re-armed.
        let snapB = Snapshot(screens: [
            Screen(id: 1, name: "Built-in", desktops: [
                Desktop(id: "3", isVisible: true, isStray: false, windows: [
                    win(10, app: "cmux"),
                    win(11, app: "Claude"),
                    win(12, app: "Ghostty"),
                ]),
            ]),
        ])
        #expect(balancer.check(snapshot: snapB, windowBounds: boundsOverflow, displayBounds: [laptop]).count == 1)
        #expect(balancer.check(snapshot: snapB, windowBounds: boundsOverflow, displayBounds: [laptop]).isEmpty)

        // Display dimensions change → re-armed even with the same windows.
        #expect(balancer.check(snapshot: snapB, windowBounds: boundsOverflow, displayBounds: [smaller]).count == 1)
        #expect(balancer.check(snapshot: snapB, windowBounds: boundsOverflow, displayBounds: [smaller]).isEmpty)
    }

    @Test func ignoresFloatingFullscreenMinimizedHiddenDesktopsAndWithinTolerance() {
        var balancer = OverflowBalancer()
        let laptop = DisplayBoundsInfo(name: "Built-in", frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), isMain: true)
        let snap = Snapshot(screens: [
            Screen(id: 1, name: "Built-in", desktops: [
                Desktop(id: "1", isVisible: true, isStray: false, windows: [
                    win(1, app: "FloatingApp", ws: "1", layout: .floating),
                    win(2, app: "FullApp", ws: "1", layout: .hTiles, fullscreen: true),
                    win(3, app: "MinimizedApp", ws: "1", layout: .hTiles),
                    win(4, app: "WithinTolerance", ws: "1", layout: .hTiles),
                    win(5, app: "OffScreenHideCorner", ws: "1", layout: .hTiles),
                ]),
                Desktop(id: "2", isVisible: false, isStray: false, windows: [
                    win(6, app: "HiddenDesktopApp", ws: "2", layout: .hTiles),
                ]),
            ]),
        ])
        let bounds: [Int: WindowBoundsInfo] = [
            1: WindowBoundsInfo(windowId: 1, frame: CGRect(x: 1500, y: 100, width: 500, height: 400)),
            2: WindowBoundsInfo(windowId: 2, frame: CGRect(x: 0, y: 0, width: 1900, height: 1117)),
            3: WindowBoundsInfo(windowId: 3, frame: CGRect(x: 1500, y: 100, width: 500, height: 400), isMinimized: true),
            4: WindowBoundsInfo(windowId: 4, frame: CGRect(x: 0, y: 0, width: 1730, height: 1117)), // +2 pt == tolerance
            5: WindowBoundsInfo(windowId: 5, frame: CGRect(x: 1727, y: 1116, width: 600, height: 500)), // intersection < 20 pt
            6: WindowBoundsInfo(windowId: 6, frame: CGRect(x: 1400, y: 0, width: 600, height: 900)), // hidden desktop
        ]

        #expect(balancer.check(snapshot: snap, windowBounds: bounds, displayBounds: [laptop]).isEmpty)
    }

    @Test func detectsLeftTopAndBottomOverflowsOnOffsetSecondaryDisplays() {
        var balancer = OverflowBalancer()
        let external = DisplayBoundsInfo(name: "SAMSUNG", frame: CGRect(x: 1728, y: -200, width: 2560, height: 1440), isMain: false)
        let snap = Snapshot(screens: [
            Screen(id: 2, name: "SAMSUNG", desktops: [
                Desktop(id: "4", isVisible: true, isStray: false, windows: [
                    win(20, app: "LeftSpill", ws: "4", mon: 2, layout: .hTiles),
                    win(21, app: "BottomSpill", ws: "4", mon: 2, layout: .vTiles),
                ]),
            ]),
        ])
        let bounds: [Int: WindowBoundsInfo] = [
            20: WindowBoundsInfo(windowId: 20, frame: CGRect(x: 1680, y: 0, width: 600, height: 800)), // 48 pt past left
            21: WindowBoundsInfo(windowId: 21, frame: CGRect(x: 2300, y: 600, width: 800, height: 700)), // maxY 1300 vs 1240 -> 60 pt past bottom
        ]

        let triggers = balancer.check(snapshot: snap, windowBounds: bounds, displayBounds: [external])
        #expect(triggers.count == 1)
        #expect(triggers[0].desktopId == "4")
        #expect(triggers[0].details == [
            OverflowDetail(windowId: 20, appName: "LeftSpill", edge: .left, overflowPoints: 48),
            OverflowDetail(windowId: 21, appName: "BottomSpill", edge: .bottom, overflowPoints: 60),
        ])
    }

    @Test func settingDefaultIsEnabledAndTurningOffSuppressesTriggers() {
        #expect(OverflowBalancer.defaultEnabled == true)
        #expect(OverflowBalancer.defaultsKey == "autoBalanceOverflow")

        var balancer = OverflowBalancer()
        let laptop = DisplayBoundsInfo(name: "Built-in", frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), isMain: true)
        let snap = Snapshot(screens: [
            Screen(id: 1, name: "Built-in", desktops: [
                Desktop(id: "3", isVisible: true, isStray: false, windows: [
                    win(10, app: "cmux"),
                    win(11, app: "Claude"),
                ]),
            ]),
        ])
        let bounds: [Int: WindowBoundsInfo] = [
            11: WindowBoundsInfo(windowId: 11, frame: CGRect(x: 1368, y: 38, width: 600, height: 1071)),
        ]

        #expect(balancer.check(snapshot: snap, windowBounds: bounds, displayBounds: [laptop], enabled: false).isEmpty)
        // Re-enabling later triggers cleanly because it was never balanced while disabled.
        #expect(balancer.check(snapshot: snap, windowBounds: bounds, displayBounds: [laptop], enabled: true).count == 1)
    }
}
