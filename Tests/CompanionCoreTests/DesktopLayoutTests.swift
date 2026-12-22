import CoreGraphics
import Testing
@testable import CompanionCore

@Suite struct DesktopLayoutTests {
    private func win(
        _ id: Int,
        app: String = "App",
        ws: String = "1",
        mon: Int = 1,
        layout: WindowLayout? = .hTiles,
        fullscreen: Bool = false
    ) -> Window {
        Window(id: id, appName: app, bundleId: nil, title: "", workspace: ws, monitorId: mon, layout: layout, isFullscreen: fullscreen)
    }

    @Test func visibleDesktopNormalizesLiveBoundsProportionalToMonitor() {
        let snap = Snapshot(screens: [
            Screen(id: 1, name: "SAMSUNG", desktops: [
                Desktop(id: "2", isVisible: true, isStray: false, windows: [
                    win(10, app: "Code", ws: "2"),
                    win(11, app: "Safari", ws: "2"),
                ], rootLayout: .hTiles),
            ]),
        ])
        let display = DisplayBoundsInfo(name: "SAMSUNG", frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), isMain: true)
        let bounds: [Int: WindowBoundsInfo] = [
            10: WindowBoundsInfo(windowId: 10, frame: CGRect(x: 0, y: 0, width: 1536, height: 1440)),   // 60% left
            11: WindowBoundsInfo(windowId: 11, frame: CGRect(x: 1536, y: 0, width: 1024, height: 1440)), // 40% right
        ]
        var cache = DesktopLayoutCache()
        let layouts = cache.update(snapshot: snap, windowBounds: bounds, displayBounds: [display])
        let d2 = layouts["2"]!
        #expect(d2.source == .live)
        #expect(abs(d2.aspectRatio - (2560.0 / 1440.0)) < 0.01)
        #expect(d2.tiles.count == 2)
        let t10 = d2.tiles.first { $0.windowId == 10 }!
        let t11 = d2.tiles.first { $0.windowId == 11 }!
        #expect(abs(t10.rect.minX - 0.0) < 0.01)
        #expect(abs(t10.rect.width - 0.6) < 0.01)
        #expect(abs(t11.rect.minX - 0.6) < 0.01)
        #expect(abs(t11.rect.width - 0.4) < 0.01)
    }

    @Test func visibleDesktopWithNestedLSplitAndFloatingWindow() {
        let snap = Snapshot(screens: [
            Screen(id: 1, name: "SAMSUNG", desktops: [
                Desktop(id: "3", isVisible: true, isStray: false, windows: [
                    win(1, ws: "3", layout: .hTiles),
                    win(2, ws: "3", layout: .vTiles),
                    win(3, ws: "3", layout: .vTiles),
                    win(4, ws: "3", layout: .floating),
                ], rootLayout: .hTiles),
            ]),
        ])
        let display = DisplayBoundsInfo(name: "SAMSUNG", frame: CGRect(x: 0, y: 0, width: 2000, height: 1000))
        let bounds: [Int: WindowBoundsInfo] = [
            1: WindowBoundsInfo(windowId: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 1000)),
            2: WindowBoundsInfo(windowId: 2, frame: CGRect(x: 1000, y: 0, width: 1000, height: 500)),
            3: WindowBoundsInfo(windowId: 3, frame: CGRect(x: 1000, y: 500, width: 1000, height: 500)),
            4: WindowBoundsInfo(windowId: 4, frame: CGRect(x: 500, y: 250, width: 800, height: 500)),
        ]
        var cache = DesktopLayoutCache()
        let d3 = cache.update(snapshot: snap, windowBounds: bounds, displayBounds: [display])["3"]!
        #expect(d3.source == .live)
        let floating = d3.tiles.first { $0.windowId == 4 }!
        let tiled = d3.tiles.filter { !$0.isFloating }
        #expect(floating.isFloating)
        #expect(tiled.allSatisfy { floating.zIndex > $0.zIndex })
        let topRight = d3.tiles.first { $0.windowId == 2 }!
        let bottomRight = d3.tiles.first { $0.windowId == 3 }!
        #expect(abs(topRight.rect.minY - 0.0) < 0.01)
        #expect(abs(bottomRight.rect.minY - 0.5) < 0.01)
    }

    @Test func offScreenHideCornerBoundsAreIgnoredAndFallBackToSchematic() {
        // AeroSpace hides non-visible windows in the bottom-right corner off-screen with a 1px peek.
        let snap = Snapshot(screens: [
            Screen(id: 1, name: "SAMSUNG", desktops: [
                Desktop(id: "4", isVisible: true, isStray: false, windows: [
                    win(20, ws: "4"),
                ], rootLayout: .hTiles),
            ]),
        ])
        let display = DisplayBoundsInfo(name: "SAMSUNG", frame: CGRect(x: 0, y: 0, width: 2560, height: 1440))
        let offScreenBounds: [Int: WindowBoundsInfo] = [
            20: WindowBoundsInfo(windowId: 20, frame: CGRect(x: 2559, y: 1439, width: 1200, height: 900)),
        ]
        var cache = DesktopLayoutCache()
        let d4 = cache.update(snapshot: snap, windowBounds: offScreenBounds, displayBounds: [display])["4"]!
        #expect(d4.source == .schematic)
        #expect(d4.tiles.count == 1)
        #expect(abs(d4.tiles[0].rect.width - 1.0) < 0.01)
    }

    @Test func hiddenDesktopReusesCachedRealLayoutWhenUnchanged() {
        let display = DisplayBoundsInfo(name: "SAMSUNG", frame: CGRect(x: 0, y: 0, width: 2000, height: 1000))
        let visibleSnap = Snapshot(screens: [
            Screen(id: 1, name: "SAMSUNG", desktops: [
                Desktop(id: "2", isVisible: true, isStray: false, windows: [
                    win(10, ws: "2"),
                    win(11, ws: "2"),
                ], rootLayout: .hTiles),
            ]),
        ])
        let liveBounds: [Int: WindowBoundsInfo] = [
            10: WindowBoundsInfo(windowId: 10, frame: CGRect(x: 0, y: 0, width: 1400, height: 1000)), // 70%
            11: WindowBoundsInfo(windowId: 11, frame: CGRect(x: 1400, y: 0, width: 600, height: 1000)), // 30%
        ]
        var cache = DesktopLayoutCache()
        _ = cache.update(snapshot: visibleSnap, windowBounds: liveBounds, displayBounds: [display])

        // Now switch away from Desktop 2: its windows move off-screen.
        let hiddenSnap = Snapshot(screens: [
            Screen(id: 1, name: "SAMSUNG", desktops: [
                Desktop(id: "2", isVisible: false, isStray: false, windows: [
                    win(10, ws: "2"),
                    win(11, ws: "2"),
                ], rootLayout: .hTiles),
            ]),
        ])
        let offscreen: [Int: WindowBoundsInfo] = [
            10: WindowBoundsInfo(windowId: 10, frame: CGRect(x: 1999, y: 999, width: 1400, height: 1000)),
            11: WindowBoundsInfo(windowId: 11, frame: CGRect(x: 1999, y: 999, width: 600, height: 1000)),
        ]
        let cached = cache.update(snapshot: hiddenSnap, windowBounds: offscreen, displayBounds: [display])["2"]!
        #expect(cached.source == .cached)
        #expect(abs(cached.tiles.first { $0.windowId == 10 }!.rect.width - 0.7) < 0.01)
        #expect(abs(cached.tiles.first { $0.windowId == 11 }!.rect.width - 0.3) < 0.01)
    }

    @Test func hiddenDesktopInvalidatesCacheWhenWindowSetOrRootLayoutChanges() {
        let display = DisplayBoundsInfo(name: "SAMSUNG", frame: CGRect(x: 0, y: 0, width: 2000, height: 1000))
        var cache = DesktopLayoutCache()
        let visible = Snapshot(screens: [
            Screen(id: 1, name: "SAMSUNG", desktops: [
                Desktop(id: "2", isVisible: true, isStray: false, windows: [win(10, ws: "2"), win(11, ws: "2")], rootLayout: .hTiles),
            ]),
        ])
        _ = cache.update(snapshot: visible, windowBounds: [
            10: WindowBoundsInfo(windowId: 10, frame: CGRect(x: 0, y: 0, width: 1400, height: 1000)),
            11: WindowBoundsInfo(windowId: 11, frame: CGRect(x: 1400, y: 0, width: 600, height: 1000)),
        ], displayBounds: [display])

        // Window 12 added while hidden → cache invalidated → schematic
        let modifiedWindows = Snapshot(screens: [
            Screen(id: 1, name: "SAMSUNG", desktops: [
                Desktop(id: "2", isVisible: false, isStray: false, windows: [win(10, ws: "2"), win(11, ws: "2"), win(12, ws: "2")], rootLayout: .hTiles),
            ]),
        ])
        let invalidated = cache.update(snapshot: modifiedWindows, windowBounds: [:], displayBounds: [display])["2"]!
        #expect(invalidated.source == .schematic)
        #expect(invalidated.tiles.count == 3)

        // Root layout changed while hidden → cache invalidated → schematic v_tiles
        let changedLayout = Snapshot(screens: [
            Screen(id: 1, name: "SAMSUNG", desktops: [
                Desktop(id: "2", isVisible: false, isStray: false, windows: [win(10, ws: "2"), win(11, ws: "2")], rootLayout: .vTiles),
            ]),
        ])
        let vLayout = cache.update(snapshot: changedLayout, windowBounds: [:], displayBounds: [display])["2"]!
        #expect(vLayout.source == .schematic)
        #expect(abs(vLayout.tiles[0].rect.width - 1.0) < 0.01)
        #expect(abs(vLayout.tiles[0].rect.height - 0.5) < 0.01)
        #expect(abs(vLayout.tiles[1].rect.minY - 0.5) < 0.01)
    }

    @Test func schematicUsesSizeWeightsAndSeparatesFloatingAndAccordion() {
        let display = DisplayBoundsInfo(name: "ARZOPA", frame: CGRect(x: -1080, y: 0, width: 1080, height: 1920))
        let snap = Snapshot(screens: [
            Screen(id: 2, name: "ARZOPA", desktops: [
                Desktop(id: "5", isVisible: false, isStray: false, windows: [
                    win(1, ws: "5", mon: 2, layout: .vTiles),
                    win(2, ws: "5", mon: 2, layout: .vTiles),
                    win(3, ws: "5", mon: 2, layout: .floating),
                ], rootLayout: .vTiles),
                Desktop(id: "6", isVisible: false, isStray: false, windows: [
                    win(4, ws: "6", mon: 2, layout: .hAccordion),
                    win(5, ws: "6", mon: 2, layout: .hAccordion),
                ], rootLayout: .hAccordion),
            ]),
        ])
        // Hidden off-screen windows still report real sizes via AX/CG
        let offscreenSizes: [Int: WindowBoundsInfo] = [
            1: WindowBoundsInfo(windowId: 1, frame: CGRect(x: -1079, y: 1919, width: 1080, height: 1200)),
            2: WindowBoundsInfo(windowId: 2, frame: CGRect(x: -1079, y: 1919, width: 1080, height: 600)),
            3: WindowBoundsInfo(windowId: 3, frame: CGRect(x: -1079, y: 1919, width: 600, height: 500)),
        ]
        var cache = DesktopLayoutCache()
        let layouts = cache.update(snapshot: snap, windowBounds: offscreenSizes, displayBounds: [display])

        let d5 = layouts["5"]!
        #expect(d5.source == .schematic)
        #expect(d5.aspectRatio < 0.7) // portrait
        let t1 = d5.tiles.first { $0.windowId == 1 }!
        let t2 = d5.tiles.first { $0.windowId == 2 }!
        let t3 = d5.tiles.first { $0.windowId == 3 }!
        #expect(t1.rect.height > t2.rect.height) // 2:1 height weight respected
        #expect(t3.isFloating && t3.zIndex > t1.zIndex)

        let d6 = layouts["6"]!
        #expect(d6.source == .schematic)
        #expect(d6.tiles.count == 2)
        #expect(d6.tiles.allSatisfy { $0.isAccordion })
        #expect(d6.tiles[1].rect.minX > d6.tiles[0].rect.minX) // fanned accordion stack
    }

    @Test func accessibilityPromptStateNeverNagsAfterDismissOrGrant() {
        var state = AccessibilityPromptState()
        #expect(state.shouldShowBanner(isTrusted: false))
        #expect(!state.shouldShowBanner(isTrusted: true))
        state.dismiss()
        #expect(!state.shouldShowBanner(isTrusted: false))
        #expect(!AccessibilityPromptState.reason.isEmpty)
    }
}
