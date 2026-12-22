import Testing
@testable import CompanionCore

@Suite struct SnapshotTests {
    // 18/12 morning: Samsung (1) has desktops 1-6 and a stray 9 with Firefox; the laptop (2) has strays 7 (visible) and 8 (empty).
    let monitors = [Monitor(id: 1, name: "SAMSUNG"), Monitor(id: 2, name: "Built-in Retina Display")]
    var workspaces: [Workspace] {
        var ws = (1...6).map { Workspace(name: String($0), monitorId: 1, isVisible: $0 == 2) }
        ws.append(Workspace(name: "9", monitorId: 1, isVisible: false))
        ws.append(Workspace(name: "8", monitorId: 2, isVisible: false)) // stray, empty, not visible
        ws.append(Workspace(name: "7", monitorId: 2, isVisible: true))  // stray but visible
        return ws
    }
    let windows = [
        Window(id: 1, appName: "Firefox", bundleId: "org.mozilla.firefox", title: "t", workspace: "9", monitorId: 1),
        Window(id: 2, appName: "Claude", bundleId: nil, title: "c", workspace: "2", monitorId: 1),
    ]
    let persistent: Set<String> = ["1", "2", "3", "4", "5", "6"]

    @Test func samsungHasDesktopsAndStrayNine() {
        let snap = Snapshot.build(monitors: monitors, workspaces: workspaces, windows: windows, persistent: persistent)
        #expect(snap.screens.map(\.name) == ["SAMSUNG", "Built-in Retina Display"])
        let samsung = snap.screens[0]
        #expect(samsung.desktops.map(\.id) == ["1", "2", "3", "4", "5", "6", "9"])
        let nine = samsung.desktops.last!
        #expect(nine.isStray)
        #expect(nine.windows.map(\.appName) == ["Firefox"])
        #expect(samsung.desktops[1].isVisible)
        #expect(!samsung.desktops[1].isStray)
    }

    @Test func emptyHiddenStrayOmittedVisibleStrayKept() {
        let snap = Snapshot.build(monitors: monitors, workspaces: workspaces, windows: windows, persistent: persistent)
        #expect(snap.screens[1].desktops.map(\.id) == ["7"])
    }

    @Test func nothingStrayWithoutPersistentList() {
        let snap = Snapshot.build(monitors: monitors, workspaces: workspaces, windows: windows, persistent: [])
        #expect(snap.screens[0].desktops.allSatisfy { !$0.isStray })
        #expect(snap.screens[1].desktops.map(\.id) == ["7", "8"])
    }

    @Test func naturalOrder() {
        let ws = ["10", "2", "1"].map { Workspace(name: $0, monitorId: 1, isVisible: false) }
        let snap = Snapshot.build(monitors: [Monitor(id: 1, name: "A")], workspaces: ws, windows: [], persistent: [])
        #expect(snap.screens[0].desktops.map(\.id) == ["1", "2", "10"])
    }

    @Test func persistentParse() {
        #expect(PersistentWorkspaces.parse(configText: "persistent-workspaces = ['1', '2', '3', '4', '5', '6']")
                == ["1", "2", "3", "4", "5", "6"])
        #expect(PersistentWorkspaces.parse(configText: "x = 1\npersistent-workspaces = [\n  \"1\",\n  \"2\", # two\n]\n")
                == ["1", "2"])
        #expect(PersistentWorkspaces.parse(configText: "# persistent-workspaces = ['9']\n") == [])
        #expect(PersistentWorkspaces.parse(configText: "gaps.inner = 8") == [])
    }

    @Test func carriesWorkspaceRootLayoutOntoDesktop() {
        let ws = [Workspace(name: "1", monitorId: 1, isVisible: true, rootLayout: .vTiles)]
        let snap = Snapshot.build(monitors: [Monitor(id: 1, name: "A")], workspaces: ws, windows: [], persistent: ["1"])
        #expect(snap.screens[0].desktops[0].rootLayout == .vTiles)
    }
}
