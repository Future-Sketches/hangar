import CoreGraphics
import Testing
@testable import CompanionCore

@Suite struct DesktopSwitchHUDTests {
    private func sampleSnapshot() -> Snapshot {
        let w1 = Window(id: 1, appName: "Mail", bundleId: "com.apple.mail", title: "Inbox", workspace: "1", monitorId: 1)
        let w2 = Window(id: 2, appName: "Ghostty", bundleId: "com.mitchellh.ghostty", title: "Shell 1", workspace: "3", monitorId: 2)
        let w3 = Window(id: 3, appName: "Ghostty", bundleId: "com.mitchellh.ghostty", title: "Shell 2", workspace: "3", monitorId: 2)
        let w4 = Window(id: 4, appName: "Safari", bundleId: "com.apple.Safari", title: "Docs", workspace: "3", monitorId: 2)
        let w5 = Window(id: 5, appName: "Slack", bundleId: "com.tinyspeck.slackmacgap", title: "General", workspace: "5", monitorId: 3)

        let builtIn = Screen(id: 1, name: "Built-in Retina Display", desktops: [
            Desktop(id: "6", isVisible: false, isStray: false, windows: []),
            Desktop(id: "1", isVisible: true, isStray: false, windows: [w1]),
            Desktop(id: "10", isVisible: false, isStray: false, windows: []),
            Desktop(id: "stray-empty", isVisible: false, isStray: true, windows: []),
        ])
        let external = Screen(id: 2, name: "External Display", desktops: [
            Desktop(id: "4", isVisible: false, isStray: false, windows: []),
            Desktop(id: "2", isVisible: false, isStray: false, windows: []),
            Desktop(id: "3", isVisible: true, isStray: false, windows: [w2, w3, w4]),
        ])
        let side = Screen(id: 3, name: "Portable Display", desktops: [
            Desktop(id: "5", isVisible: true, isStray: false, windows: [w5]),
        ])
        return Snapshot(screens: [builtIn, external, side])
    }

    @Test func selectsOnlyTheTargetScreensDesktopsInNumericOrderAndDeduplicatesApps() {
        let snap = sampleSnapshot()

        // Desktop 3 lives on External Display (id 2) alongside 2 and 4.
        let hud3 = DesktopSwitchHUD.state(forWorkspace: "3", in: snap)
        #expect(hud3.screenId == 2)
        #expect(hud3.screenName == "External Display")
        #expect(hud3.currentDesktopId == "3")
        #expect(hud3.title == "Desktop 3")
        #expect(hud3.desktops.map(\.id) == ["2", "3", "4"])
        #expect(hud3.desktops.map(\.isCurrent) == [false, true, false])
        #expect(hud3.desktops.map(\.hasWindows) == [false, true, false])
        // Two Ghostty windows deduplicate to one Ghostty icon, followed by Safari.
        #expect(hud3.apps.map(\.appName) == ["Ghostty", "Safari"])
        #expect(hud3.apps.map(\.bundleId) == ["com.mitchellh.ghostty", "com.apple.Safari"])
        #expect(hud3.overflowAppCount == 0)

        // Desktop 10 on Built-in sorts numerically after 1 and 6; empty non-current stray desktop is omitted.
        let hud10 = DesktopSwitchHUD.state(forWorkspace: "10", in: snap)
        #expect(hud10.screenId == 1)
        #expect(hud10.desktops.map(\.id) == ["1", "6", "10"])
        #expect(hud10.desktops.map(\.isCurrent) == [false, false, true])
        #expect(hud10.apps.isEmpty)
    }

    @Test func capsVisibleAppsAndReportsOverflowCount() {
        let windows = (1...8).map { i in
            Window(id: i, appName: "App \(i)", bundleId: "com.example.app\(i)", title: "Window", workspace: "1", monitorId: 1)
        }
        let snap = Snapshot(screens: [
            Screen(id: 1, name: "Built-in", desktops: [Desktop(id: "1", isVisible: true, isStray: false, windows: windows)]),
        ])
        let hud = DesktopSwitchHUD.state(forWorkspace: "1", in: snap, maxVisibleApps: 6)
        #expect(hud.apps.count == 6)
        #expect(hud.overflowAppCount == 2)
        #expect(hud.totalAppCount == 8)
    }

    @Test func nonNumericWorkspaceNameIsShownDirectlyAndFallbackWorksWithoutSnapshot() {
        let hud = DesktopSwitchHUD.state(forWorkspace: "code", in: nil)
        #expect(hud.screenId == nil)
        #expect(hud.title == "code")
        #expect(hud.desktops == [DesktopSwitchHUDItem(id: "code", isCurrent: true, windowCount: 0)])
        #expect(hud.apps.isEmpty)
    }

    @Test func mapsTargetScreenToCorrectPhysicalDisplayAcrossMultipleMonitors() {
        let snap = sampleSnapshot()
        let displays = [
            ScreenFrame(name: "Built-in Retina Display", frame: CGRect(x: 0, y: 0, width: 1512, height: 982)),
            ScreenFrame(name: "External Display", frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440)),
            ScreenFrame(name: "Portable Display", frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080)),
        ]

        #expect(DesktopSwitchHUD.targetDisplayIndex(forScreenId: 1, screens: snap.screens, displays: displays, fallbackIndex: 0) == 0)
        #expect(DesktopSwitchHUD.targetDisplayIndex(forScreenId: 2, screens: snap.screens, displays: displays, fallbackIndex: 0) == 1)
        #expect(DesktopSwitchHUD.targetDisplayIndex(forScreenId: 3, screens: snap.screens, displays: displays, fallbackIndex: 0) == 2)
        #expect(DesktopSwitchHUD.targetDisplayIndex(forScreenId: nil, screens: snap.screens, displays: displays, fallbackIndex: 1) == 1)
        #expect(DesktopSwitchHUD.targetDisplayIndex(forScreenId: 1, screens: snap.screens, displays: [], fallbackIndex: 0) == nil)
    }

    @Test func visibilityGateRespectsToggleOverviewAndNoOpSwitches() {
        #expect(DesktopSwitchHUD.defaultEnabled == true)
        #expect(DesktopSwitchHUD.shouldShow(enabled: true, isOverviewOpen: false, workspace: "2", previousWorkspace: "1") == true)
        #expect(DesktopSwitchHUD.shouldShow(enabled: true, isOverviewOpen: false, workspace: "2", previousWorkspace: nil) == true)
        #expect(DesktopSwitchHUD.shouldShow(enabled: false, isOverviewOpen: false, workspace: "2", previousWorkspace: "1") == false)
        #expect(DesktopSwitchHUD.shouldShow(enabled: true, isOverviewOpen: true, workspace: "2", previousWorkspace: "1") == false)
        #expect(DesktopSwitchHUD.shouldShow(enabled: true, isOverviewOpen: false, workspace: "2", previousWorkspace: "2") == false)
        #expect(DesktopSwitchHUD.shouldShow(enabled: true, isOverviewOpen: false, workspace: " ", previousWorkspace: "1") == false)
    }
}
