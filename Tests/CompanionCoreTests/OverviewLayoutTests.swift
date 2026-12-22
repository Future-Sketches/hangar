import CoreGraphics
import Testing
@testable import CompanionCore

@Suite struct OverviewLayoutTests {
    let big = Screen(id: 1, name: "BIG", desktops: [Desktop(id: "2", isVisible: true, isStray: false, windows: [])])
    let tall = Screen(id: 2, name: "TALL", desktops: [Desktop(id: "5", isVisible: true, isStray: false, windows: [])])
    let laptop = Screen(id: 3, name: "LAPTOP", desktops: [Desktop(id: "1", isVisible: true, isStray: false, windows: [])])

    let frames: [ScreenFrame] = [
        ScreenFrame(name: "BIG", frame: CGRect(x: 0, y: 0, width: 2560, height: 1440)),
        ScreenFrame(name: "TALL", frame: CGRect(x: -1080, y: -200, width: 1080, height: 1920)),
        ScreenFrame(name: "LAPTOP", frame: CGRect(x: 2560, y: 0, width: 1512, height: 982)),
    ]

    @Test func pairsEachScreenToItsPhysicalDisplayByName() {
        let assigned = OverviewLayout.assign([big, tall, laptop], to: frames)
        #expect(assigned.count == 3)
        #expect(assigned[0].index == 0 && assigned[0].screens == [big])
        #expect(assigned[1].index == 1 && assigned[1].screens == [tall])
        #expect(assigned[2].index == 2 && assigned[2].screens == [laptop])
    }

    @Test func pairsIdenticalMonitorNamesLeftToRight() {
        let s1 = Screen(id: 1, name: "DELL", desktops: [])
        let s2 = Screen(id: 2, name: "DELL", desktops: [])
        let f = [
            ScreenFrame(name: "DELL", frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080)),
            ScreenFrame(name: "DELL", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
        ]
        let assigned = OverviewLayout.assign([s1, s2], to: f)
        // Display index 1 is on the left (x=0) so it receives screen id 1; index 0 (x=1920) gets screen id 2.
        #expect(assigned[1].screens == [s1])
        #expect(assigned[0].screens == [s2])
    }

    @Test func fallsBackToPositionWhenNamesDifferButCountsAgree() {
        let left = Screen(id: 1, name: "AeroLeft", desktops: [])
        let right = Screen(id: 2, name: "AeroRight", desktops: [])
        let f = [
            ScreenFrame(name: "MacRight", frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080)),
            ScreenFrame(name: "MacLeft", frame: CGRect(x: 0, y: 0, width: 1080, height: 1920)),
        ]
        let assigned = OverviewLayout.assign([left, right], to: f)
        #expect(assigned[1].screens == [left])
        #expect(assigned[0].screens == [right])
    }

    @Test func putsAllScreensOnPrimaryDisplayWhenCountsDisagreeAndKeepsOtherDisplaysDimmed() {
        let assigned = OverviewLayout.assign([big, tall, laptop], to: Array(frames.prefix(2)), primaryIndex: 1)
        #expect(assigned.count == 2)
        #expect(assigned[0].screens.isEmpty)
        #expect(assigned[1].screens == [big, tall, laptop])
    }

    @Test func emptyDisplaysReturnsEmpty() {
        #expect(OverviewLayout.assign([big], to: []).isEmpty)
    }

    @Test func portraitAndLandscapeGridColumns() {
        let portrait = CGSize(width: 1080, height: 1920)
        let landscape = CGSize(width: 2560, height: 1440)
        #expect(OverviewLayout.gridColumns(desktopCount: 1, size: portrait) == 1)
        #expect(OverviewLayout.gridColumns(desktopCount: 3, size: portrait) == 1)
        #expect(OverviewLayout.gridColumns(desktopCount: 4, size: portrait) == 2)

        #expect(OverviewLayout.gridColumns(desktopCount: 1, size: landscape) == 1)
        #expect(OverviewLayout.gridColumns(desktopCount: 2, size: landscape) == 2)
        #expect(OverviewLayout.gridColumns(desktopCount: 3, size: landscape) == 3)
        #expect(OverviewLayout.gridColumns(desktopCount: 4, size: landscape) == 2)
        #expect(OverviewLayout.gridColumns(desktopCount: 6, size: landscape) == 3)
        #expect(OverviewLayout.gridColumns(desktopCount: 8, size: landscape) == 4)
    }

    @Test func coordinatesRoundTripAcrossSideBySideAndNegativeOriginMonitors() {
        let panelA = CGRect(x: -1080, y: -200, width: 1080, height: 1920) // maxY = 1720
        let panelB = CGRect(x: 0, y: 0, width: 2560, height: 1440)         // maxY = 1440
        let bounds = OverviewCoords.canvasBounds(of: [panelA, panelB])
        #expect(bounds == CGRect(x: -1080, y: -200, width: 3640, height: 1920))

        // Top-left of panelB in local coords (0, 0) is y = 1720 - 1440 = 280 in unified top-down global space.
        let g = OverviewCoords.toGlobal(localPoint: CGPoint(x: 100, y: 50), panelFrame: panelB, canvasMaxY: bounds.maxY)
        #expect(g == CGPoint(x: 100, y: 330))
        #expect(OverviewCoords.toLocal(globalPoint: g, panelFrame: panelB, canvasMaxY: bounds.maxY) == CGPoint(x: 100, y: 50))

        // Same point expressed in panelA's local coords (panelA ends at x = 0, so x = 100 is 1180 from panelA.minX).
        let inA = OverviewCoords.toLocal(globalPoint: g, panelFrame: panelA, canvasMaxY: bounds.maxY)
        #expect(inA == CGPoint(x: 1180, y: 330))

        // Local rect translates origin and preserves size.
        let gr = OverviewCoords.toGlobal(localRect: CGRect(x: 10, y: 20, width: 200, height: 80), panelFrame: panelA, canvasMaxY: bounds.maxY)
        #expect(gr == CGRect(x: -1070, y: 20, width: 200, height: 80))

        // AppKit mouseLocation at panelB's top-left (x: 100, y: 1440 - 50 = 1390) maps to the exact same global point.
        let fromAppKit = OverviewCoords.appKitToGlobal(CGPoint(x: 100, y: 1390), canvasMaxY: bounds.maxY)
        #expect(fromAppKit == g)
    }

    @Test func cardMinHeightExpandsGenerouslyForThreeLandscapeDesktops() {
        let cols = OverviewLayout.gridColumns(desktopCount: 3, size: CGSize(width: 2560, height: 1440))
        let h = OverviewLayout.cardMinHeight(desktopCount: 3, columns: cols, availableHeight: 1240)
        #expect(h >= 300)
        #expect(h <= 460)
    }

    @Test func cardMinHeightFillsPortraitMiddleWithoutOverflowing() {
        let cols = OverviewLayout.gridColumns(desktopCount: 1, size: CGSize(width: 1080, height: 1920))
        let h = OverviewLayout.cardMinHeight(desktopCount: 1, columns: cols, availableHeight: 1700)
        #expect(h >= 300)
        #expect(h <= 460)
    }

    @Test func cardMinHeightScalesDownSmoothlyForManyDesktops() {
        let cols6 = OverviewLayout.gridColumns(desktopCount: 6, size: CGSize(width: 1512, height: 982))
        let cols9 = OverviewLayout.gridColumns(desktopCount: 9, size: CGSize(width: 1512, height: 982))
        let h1 = OverviewLayout.cardMinHeight(desktopCount: 3, columns: 3, availableHeight: 780)
        let h6 = OverviewLayout.cardMinHeight(desktopCount: 6, columns: cols6, availableHeight: 780)
        let h9 = OverviewLayout.cardMinHeight(desktopCount: 9, columns: cols9, availableHeight: 780)
        #expect(h1 >= h6)
        #expect(h6 >= h9)
        #expect(h9 >= 180)
    }
}
