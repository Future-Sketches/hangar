import Testing
@testable import CompanionCore

@Suite struct MoveTargetsTests {
    static func win(_ id: Int, _ ws: String, _ mon: Int) -> Window {
        Window(id: id, appName: "App", bundleId: nil, title: "t", workspace: ws, monitorId: mon)
    }

    static func snapshot(names: [String] = ["BIG", "LAPTOP"]) -> Snapshot {
        Snapshot.build(
            monitors: names.enumerated().map { Monitor(id: $0.offset + 1, name: $0.element) },
            workspaces: [Workspace(name: "1", monitorId: 1, isVisible: true), Workspace(name: "2", monitorId: 1, isVisible: false),
                         Workspace(name: "3", monitorId: 2, isVisible: true)],
            windows: [win(10, "1", 1), win(11, "3", 2)], persistent: [])
    }

    @Test func offersEveryDesktopAndScreenExceptWhereItIs() {
        let t = MoveTargets.for(window: 10, in: Self.snapshot())
        #expect(t.desktopGroups.map(\.screenName) == ["BIG", "LAPTOP"])
        #expect(t.desktopGroups[0].entries.map(\.title) == ["Desktop 2"])
        #expect(t.desktopGroups[1].entries.map(\.title) == ["Desktop 3"])
        #expect(t.screens.map(\.title) == ["LAPTOP"])
        #expect(t.screens.map(\.hit) == [.screen(2)])
    }

    @Test func theSameActionsADropWouldGive() {
        let snap = Self.snapshot()
        let t = MoveTargets.for(window: 10, in: snap)
        #expect(DropPlanner.action(payload: "10", onDesktop: "3", in: snap) == .moveWindow(10, toWorkspace: "3"))
        #expect(t.desktopGroups[1].entries[0].hit == .desktop("3"))
        #expect(DropPlanner.action(payload: "10", onScreen: 2, in: snap) == .moveWindowToMonitor(10, monitorId: 2))
    }

    @Test func oneScreenHasNoScreenListAndNoScreenHeadings() {
        let snap = Snapshot.build(monitors: [Monitor(id: 1, name: "ONLY")],
                                  workspaces: [Workspace(name: "1", monitorId: 1, isVisible: true), Workspace(name: "2", monitorId: 1, isVisible: false)],
                                  windows: [Self.win(10, "1", 1)], persistent: [])
        let t = MoveTargets.for(window: 10, in: snap)
        #expect(t.screens.isEmpty)
        #expect(t.desktopGroups.map(\.screenName) == [nil])
        #expect(t.desktopGroups[0].entries.map(\.title) == ["Desktop 2"])
    }

    @Test func screensWithTheSameNameAreToldApart() {
        let t = MoveTargets.for(window: 10, in: Self.snapshot(names: ["DELL", "DELL"]))
        #expect(t.desktopGroups.map(\.screenName) == ["DELL (1)", "DELL (2)"])
        #expect(t.screens.map(\.title) == ["DELL (2)"])
    }

    @Test func aWindowWeDontKnowStillGetsEveryTarget() {
        let t = MoveTargets.for(window: 999, in: Self.snapshot())
        #expect(t.desktopGroups.flatMap(\.entries).count == 3)
        #expect(t.screens.count == 2)
    }

    @Test func entryIdsAreUnique() {
        let t = MoveTargets.for(window: 999, in: Self.snapshot())
        let ids = t.desktopGroups.flatMap(\.entries).map(\.id) + t.screens.map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}
