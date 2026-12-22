import Testing
import CoreGraphics
@testable import CompanionCore

@Suite struct MapLogicTests {
    // MARK: ScreenGeometry (NSScreen coordinates: origin bottom-left, y up)
    let screens = [
        Screen(id: 1, name: "BIG", desktops: []),
        Screen(id: 2, name: "TALL", desktops: []),
        Screen(id: 3, name: "LAPTOP", desktops: []),
    ]
    let frames: [ScreenFrame] = [
        ScreenFrame(name: "BIG", frame: CGRect(x: 0, y: 0, width: 2560, height: 1440)),
        ScreenFrame(name: "TALL", frame: CGRect(x: -1080, y: -200, width: 1080, height: 1920)),
        ScreenFrame(name: "LAPTOP", frame: CGRect(x: 2560, y: 0, width: 1512, height: 982)),
    ]

    @Test func keepsRealArrangementAndAspect() {
        let r = ScreenGeometry.layout(screens, frames: frames, in: CGSize(width: 400, height: 300))
        #expect(r.count == 3)
        #expect(r[2]!.height > r[2]!.width)               // portrait stays portrait
        #expect(r[2]!.maxX <= r[1]!.minX + 0.001)         // TALL is left of BIG
        #expect(r[3]!.minX >= r[1]!.maxX - 0.001)         // LAPTOP is right of BIG
        let aspectReal = 2560.0 / 1440.0
        #expect(abs(r[1]!.width / r[1]!.height - aspectReal) < 0.001)
    }

    @Test func fitsInsideTheGivenSize() {
        let size = CGSize(width: 400, height: 300)
        let r = ScreenGeometry.layout(screens, frames: frames, in: size)
        for rect in r.values {
            #expect(rect.minX >= -0.001 && rect.minY >= -0.001)
            #expect(rect.maxX <= size.width + 0.001 && rect.maxY <= size.height + 0.001)
        }
    }

    @Test func yAxisIsFlippedForScreenDrawing() {
        let above = [Screen(id: 1, name: "LOW", desktops: []), Screen(id: 2, name: "HIGH", desktops: [])]
        let f = [ScreenFrame(name: "LOW", frame: CGRect(x: 0, y: 0, width: 100, height: 100)),
                 ScreenFrame(name: "HIGH", frame: CGRect(x: 0, y: 100, width: 100, height: 100))]
        let r = ScreenGeometry.layout(above, frames: f, in: CGSize(width: 200, height: 200))
        #expect(r[2]!.minY < r[1]!.minY)
    }

    @Test func aScreenWeCannotPlaceTurnsTheWholeDrawingIntoAnOrderedRow() {
        let r = ScreenGeometry.layout(screens + [Screen(id: 4, name: "GHOST", desktops: [])], frames: frames,
                                      in: CGSize(width: 400, height: 300))
        #expect(r.count == 4)
        let ids = r.keys.sorted()
        for (a, b) in zip(ids, ids.dropFirst()) { #expect(r[a]!.maxX <= r[b]!.minX + 0.001) } // no mix of real and invented frames
    }

    @Test func twoMonitorsWithTheSameNameArePairedInOrder() {
        let twins = [Screen(id: 1, name: "DELL", desktops: []), Screen(id: 2, name: "DELL", desktops: [])]
        let f = [ScreenFrame(name: "DELL", frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080)),
                 ScreenFrame(name: "DELL", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))] // NSScreen order differs
        let r = ScreenGeometry.layout(twins, frames: f, in: CGSize(width: 400, height: 200))
        #expect(r.count == 2)
        #expect(r[1]!.minX < r[2]!.minX) // AeroSpace lists them left to right
    }

    @Test func differingNamesFallBackToPositionWhenTheCountsAgree() {
        let s = [Screen(id: 1, name: "Left monitor", desktops: []), Screen(id: 2, name: "Right monitor", desktops: [])]
        let f = [ScreenFrame(name: "Right (2)", frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080)),
                 ScreenFrame(name: "Left (1)", frame: CGRect(x: 0, y: -300, width: 1080, height: 1920))]
        let r = ScreenGeometry.layout(s, frames: f, in: CGSize(width: 400, height: 300))
        #expect(r[1]!.height > r[1]!.width) // the portrait one is still the left one
        #expect(r[1]!.maxX <= r[2]!.minX + 0.001)
    }

    @Test func noFramesAtAllLaysOutLeftToRight() {
        let r = ScreenGeometry.layout(screens, frames: [], in: CGSize(width: 300, height: 100))
        #expect(r[1]!.maxX <= r[2]!.minX + 0.001 && r[2]!.maxX <= r[3]!.minX + 0.001)
    }

    @Test func wideThreeMonitorLayoutTopAlignsWithZeroDeadGap() {
        let size = CGSize(width: 560, height: 360)
        let r = ScreenGeometry.layout(screens, frames: frames, in: size)
        let top = r.values.map(\.minY).min()!
        let bottom = r.values.map(\.maxY).max()!
        #expect(abs(top) < 0.001)
        // Union height equals the scaled height without wasted vertical padding.
        let expectedScale = min(size.width / 5152.0, size.height / 1920.0)
        #expect(abs(bottom - 1920.0 * expectedScale) < 0.01)
    }

    @Test func centerAlignmentStillCentersVerticallyWhenRequested() {
        let size = CGSize(width: 560, height: 360)
        let r = ScreenGeometry.layout(screens, frames: frames, in: size, verticalAlign: .center)
        let top = r.values.map(\.minY).min()!
        let bottom = r.values.map(\.maxY).max()!
        #expect(top > 50)
        #expect(abs((size.height - bottom) - top) < 0.01)
    }

    @Test func recommendedMapWidthScalesForScreenCounts() {
        #expect(ScreenGeometry.recommendedMapWidth(for: 0) == 440)
        #expect(ScreenGeometry.recommendedMapWidth(for: 1) == 440)
        #expect(ScreenGeometry.recommendedMapWidth(for: 2) == 520)
        #expect(ScreenGeometry.recommendedMapWidth(for: 3) == 560)
        #expect(ScreenGeometry.recommendedMapWidth(for: 4) == 560)
    }

    @Test func minCardHeightFloorKeepsWideThreeScreenRowLegibleAndPortraitTaller() {
        let size = CGSize(width: ScreenGeometry.recommendedMapWidth(for: 3), height: 360)
        let r = ScreenGeometry.layout(screens, frames: frames, in: size, verticalAlign: .top, minCardHeight: 160)
        #expect(abs(r.values.map(\.minY).min()!) < 0.001)
        for rect in r.values {
            #expect(rect.height >= 159.9)
            #expect(rect.maxY <= size.height + 0.001)
        }
        // Portrait TALL stays visually taller than landscape BIG and LAPTOP.
        #expect(r[2]!.height > r[1]!.height)
        #expect(r[2]!.height > r[3]!.height)
        #expect(r[2]!.height > r[2]!.width)
    }

    // MARK: Drops
    func snap() -> Snapshot {
        let w1 = Window(id: 7, appName: "Firefox", bundleId: nil, title: "t", workspace: "9", monitorId: 1)
        return Snapshot(screens: [
            Screen(id: 1, name: "A", desktops: [
                Desktop(id: "2", isVisible: true, isStray: false, windows: []),
                Desktop(id: "9", isVisible: false, isStray: true, windows: [w1]),
            ]),
            Screen(id: 2, name: "B", desktops: [Desktop(id: "7", isVisible: true, isStray: true, windows: [])]),
        ])
    }

    @Test func dropOnDesktopMovesWindow() {
        #expect(DropPlanner.action(payload: "7", onDesktop: "2", in: snap()) == .moveWindow(7, toWorkspace: "2"))
    }

    @Test func dropOnItsOwnDesktopDoesNothing() {
        #expect(DropPlanner.action(payload: "7", onDesktop: "9", in: snap()) == nil)
    }

    @Test func dropOnScreenMovesToMonitor() {
        #expect(DropPlanner.action(payload: "7", onScreen: 2, in: snap()) == .moveWindowToMonitor(7, monitorId: 2))
        #expect(DropPlanner.action(payload: "7", onScreen: 1, in: snap()) == nil)   // already there
    }

    @Test func staleOrJunkPayload() {
        #expect(DropPlanner.action(payload: "999", onDesktop: "2", in: snap()) == .moveWindow(999, toWorkspace: "2")) // let AeroSpace say «gone»
        #expect(DropPlanner.action(payload: "junk", onDesktop: "2", in: snap()) == nil)
    }

    // MARK: Tidy up
    @Test func tidyMovesStrayWindowsToTheVisibleDesktopOnTheSameScreen() {
        let s = snap()
        #expect(TidyUp.actions(for: "9", in: s) == [.moveWindow(7, toWorkspace: "2")])
    }

    @Test func tidyOfAVisibleStrayFallsBackToFirstRealDesktop() {
        let w = Window(id: 1, appName: "X", bundleId: nil, title: "", workspace: "7", monitorId: 2)
        let s = Snapshot(screens: [Screen(id: 2, name: "B", desktops: [
            Desktop(id: "7", isVisible: true, isStray: true, windows: [w]),
            Desktop(id: "3", isVisible: false, isStray: false, windows: []),
        ])])
        #expect(TidyUp.actions(for: "7", in: s) == [.moveWindow(1, toWorkspace: "3")])
    }

    @Test func tidyWithNowhereToGoIsEmpty() {
        #expect(TidyUp.actions(for: "7", in: snap()).isEmpty)
        #expect(TidyUp.actions(for: "nope", in: snap()).isEmpty)
    }
}

@Suite struct DropHitTests {
    let desktops: [String: CGRect] = ["1": CGRect(x: 10, y: 30, width: 100, height: 40),
                                      "2": CGRect(x: 10, y: 75, width: 100, height: 40)]
    let screens: [Int: CGRect] = [1: CGRect(x: 0, y: 0, width: 120, height: 200),
                                  2: CGRect(x: 130, y: 0, width: 120, height: 200)]

    @Test func pointOnADesktopCardHitsTheDesktop() {
        #expect(DropHit.at(CGPoint(x: 50, y: 90), desktops: desktops, screens: screens) == .desktop("2"))
    }

    @Test func pointOnAScreensEmptyAreaHitsTheScreen() {
        #expect(DropHit.at(CGPoint(x: 50, y: 180), desktops: desktops, screens: screens) == .screen(1))
        #expect(DropHit.at(CGPoint(x: 200, y: 50), desktops: desktops, screens: screens) == .screen(2))
    }

    @Test func pointOutsideEverythingHitsNothing() {
        #expect(DropHit.at(CGPoint(x: 300, y: 300), desktops: desktops, screens: screens) == nil)
    }
}

@Suite struct HeaderStatusTests {
    @Test func exactMatchShowsSetupNameAndScreenCountWithoutMismatch() {
        let status = HeaderStatus.describe(setupName: "Office desk", connectedCount: 3, matchesActiveSetup: true)
        #expect(status.title == "Office desk")
        #expect(status.subtitle == "3 screens")
        #expect(!status.isUnsavedMismatch)
    }

    @Test func singleScreenUsesSingularLabel() {
        let status = HeaderStatus.describe(setupName: "Laptop only", connectedCount: 1, matchesActiveSetup: true)
        #expect(status.title == "Laptop only")
        #expect(status.subtitle == "1 screen")
        #expect(!status.isUnsavedMismatch)
    }

    @Test func closestFallbackFlagsUnsavedMismatch() {
        let status = HeaderStatus.describe(setupName: "Laptop only", connectedCount: 3, matchesActiveSetup: false)
        #expect(status.title == "Laptop only")
        #expect(status.subtitle == "3 screens (unsaved)")
        #expect(status.isUnsavedMismatch)
    }

    @Test func noActiveSetupWithConnectedScreensShowsAppNameAndUnsaved() {
        let status = HeaderStatus.describe(setupName: nil, connectedCount: 2, matchesActiveSetup: false)
        #expect(status.title == AppInfo.name)
        #expect(status.subtitle == "2 screens (unsaved)")
        #expect(status.isUnsavedMismatch)
    }

    @Test func noConnectedScreensOmitsSubtitleAndMismatch() {
        let status = HeaderStatus.describe(setupName: nil, connectedCount: 0, matchesActiveSetup: false)
        #expect(status.title == AppInfo.name)
        #expect(status.subtitle == nil)
        #expect(!status.isUnsavedMismatch)
    }
}

@Suite struct FooterFormattingTests {
    @Test func shortcutLabelKeepsNonEmptyKeycapAndDropsEmptyOrNil() {
        let present = FooterShortcutLabel.format(title: "Command Palette", hotkey: "⌃⌥⌘P")
        #expect(present.title == "Command Palette")
        #expect(present.keycap == "⌃⌥⌘P")

        let absent = FooterShortcutLabel.format(title: "Overview", hotkey: nil)
        #expect(absent.title == "Overview")
        #expect(absent.keycap == nil)

        let blank = FooterShortcutLabel.format(title: "Overview", hotkey: "   ")
        #expect(blank.keycap == nil)
    }

    @Test func undoSummaryFormatsBackupRecencyAndFallback() {
        let fallback = UndoSummary.tooltip(backupFilename: nil, nowEpoch: 1_700_000_000)
        #expect(fallback.contains("Restore"))

        let invalid = UndoSummary.tooltip(backupFilename: "not-a-backup.toml", nowEpoch: 1_700_000_000)
        #expect(invalid == fallback)

        let ts = UndoSummary.timestamp(fromFilename: "aerospace-20261221-120000-000.toml")
        #expect(ts != nil)
        if let ts {
            #expect(UndoSummary.tooltip(backupFilename: "aerospace-20261221-120000-000.toml", nowEpoch: ts + 10) == "Restore config backup from just now")
            #expect(UndoSummary.tooltip(backupFilename: "aerospace-20261221-120000-000.toml", nowEpoch: ts + 180) == "Restore config backup from 3 min ago")
            #expect(UndoSummary.tooltip(backupFilename: "aerospace-20261221-120000-000.toml", nowEpoch: ts + 7200) == "Restore config backup from 2 hours ago")
            #expect(UndoSummary.tooltip(backupFilename: "aerospace-20261221-120000-000.toml", nowEpoch: ts + 172_800) == "Restore config backup from 2 days ago")
        }
    }
}

@Suite struct FocusedTargetLabelTests {
    private func sampleSnapshot() -> Snapshot {
        let w = Window(id: 42, appName: "Terminal", bundleId: "com.apple.Terminal", title: "zsh", workspace: "2", monitorId: 1)
        return Snapshot(screens: [
            Screen(id: 1, name: "Main", desktops: [
                Desktop(id: "2", isVisible: true, isStray: false, windows: [w]),
            ]),
        ])
    }

    @Test func returnsAppNameAndDesktopWhenWindowIsFound() {
        let target = FocusedTargetLabel.describe(windowId: 42, desktopId: "2", in: sampleSnapshot())
        #expect(target.hasWindow)
        #expect(target.appName == "Terminal")
        #expect(target.bundleId == "com.apple.Terminal")
        #expect(target.desktopId == "2")
        #expect(FocusedTargetLabel.text(windowId: 42, desktopId: "2", in: sampleSnapshot()) == "Focused: Terminal · Desktop 2")
    }

    @Test func fallsBackToDesktopWhenWindowIdIsStale() {
        let target = FocusedTargetLabel.describe(windowId: 999, desktopId: "2", in: sampleSnapshot())
        #expect(!target.hasWindow)
        #expect(target.desktopId == "2")
        #expect(target.text == "Desktop 2 · Click a window above to arrange it")
    }

    @Test func returnsGuidanceWhenNothingIsFocused() {
        let target = FocusedTargetLabel.describe(windowId: nil, desktopId: nil, in: sampleSnapshot())
        #expect(!target.hasWindow)
        #expect(target.text == "Click a window above to arrange it")
    }
}
