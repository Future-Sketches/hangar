import Testing
@testable import CompanionCore

@Suite struct WindowRestoreTests {
    private let setupId = makeUUID("11111111-2222-3333-4444-555555555555")

    private func makeSnapshot(_ desktops: [(id: String, stray: Bool, windows: [Window])]) -> Snapshot {
        Snapshot(screens: [
            Screen(id: 1, name: "Display A", desktops: desktops.map { d in
                Desktop(id: d.id, isVisible: d.id == "1", isStray: d.stray, windows: d.windows)
            }),
        ])
    }

    @Test func capturesNonStrayWindowsAndRoundTripsThroughStore() throws {
        let dir = makeTempDir()
        let store = WindowSnapshotStore(directory: dir)
        #expect(store.loadAll().isEmpty)

        let w1 = Window(id: 10, appName: "Mail", bundleId: "com.example.mail", title: "Inbox", workspace: "1", monitorId: 1)
        let w2 = Window(id: 20, appName: "Notes", bundleId: "com.example.notes", title: "Ideas", workspace: "2", monitorId: 1)
        let strayWin = Window(id: 30, appName: "Temp", bundleId: "com.example.temp", title: "Scratch", workspace: "stray", monitorId: 1)
        let snap = makeSnapshot([
            ("1", false, [w1]),
            ("2", false, [w2]),
            ("stray", true, [strayWin]),
        ])

        let captured = WindowRestorePlanner.capture(snapshot: snap, setupId: setupId, at: makeDate(1_000))
        #expect(captured.windows.map(\.windowId) == [10, 20]) // stray desktop excluded

        try store.save(captured)
        #expect(store.snapshot(for: setupId) == captured)
    }

    @Test func movesOnlyWindowsWhoseRememberedDesktopDiffersAndBuildsOneUndoStep() {
        let saved = SetupWindowSnapshot(
            setupId: setupId,
            capturedAt: makeDate(1_000),
            windows: [
                RememberedWindow(windowId: 1, bundleId: "com.example.mail", appName: "Mail", title: "Inbox", desktopId: "1"),
                RememberedWindow(windowId: 2, bundleId: "com.example.notes", appName: "Notes", title: "Plan", desktopId: "2"),
                RememberedWindow(windowId: 3, bundleId: "com.example.term", appName: "Terminal", title: "Shell", desktopId: "3"),
            ]
        )

        // Window 1 stayed on 1; windows 2 and 3 moved to 1 while unplugged.
        let live = makeSnapshot([
            ("1", false, [
                Window(id: 1, appName: "Mail", bundleId: "com.example.mail", title: "Inbox — Updated", workspace: "1", monitorId: 1, layout: .hTiles),
                Window(id: 2, appName: "Notes", bundleId: "com.example.notes", title: "Plan", workspace: "1", monitorId: 1, layout: .hTiles),
                Window(id: 3, appName: "Terminal", bundleId: "com.example.term", title: "Shell", workspace: "1", monitorId: 1, layout: .vTiles),
            ]),
            ("2", false, []),
            ("3", false, []),
        ])

        let plan = WindowRestorePlanner.plan(saved: saved, setupName: "Desk", live: live)
        #expect(plan.moves.map(\.windowId) == [2, 3])
        #expect(plan.moves.map(\.toDesktop) == ["2", "3"])
        #expect(plan.moves.allSatisfy { $0.matchKind == .windowId })
        #expect(plan.aeroActions == [
            .moveWindow(2, toWorkspace: "2"),
            .moveWindow(3, toWorkspace: "3"),
        ])
        #expect(plan.undoActions == [
            .moveWindow(3, toWorkspace: "1"),
            .moveWindow(2, toWorkspace: "1"),
        ])
    }

    @Test func handlesReusedWindowIdsAppRestartsClosedAppsAndNewWindows() {
        let saved = SetupWindowSnapshot(
            setupId: setupId,
            capturedAt: makeDate(1_000),
            windows: [
                // ID 42 belonged to AppA on desktop 2.
                RememberedWindow(windowId: 42, bundleId: "com.example.appa", appName: "AppA", title: "Doc A", desktopId: "2"),
                // AppB restarted so its window ID changed from 50 to 900, same bundle + title.
                RememberedWindow(windowId: 50, bundleId: "com.example.appb", appName: "AppB", title: "Project", desktopId: "3"),
                // AppC was closed and is no longer running.
                RememberedWindow(windowId: 60, bundleId: "com.example.appc", appName: "AppC", title: "Closed", desktopId: "4"),
            ]
        )

        let live = makeSnapshot([
            ("1", false, [
                // ID 42 was REUSED by a completely different app (AppZ)! Must NOT be moved to desktop 2.
                Window(id: 42, appName: "AppZ", bundleId: "com.example.appz", title: "Other", workspace: "1", monitorId: 1, layout: .hTiles),
                // AppB restarted with new ID 900 and same title -> fallback match moves to desktop 3!
                Window(id: 900, appName: "AppB", bundleId: "com.example.appb", title: "Project", workspace: "1", monitorId: 1, layout: .hTiles),
                // Brand new window of AppB with a different title -> left untouched!
                Window(id: 901, appName: "AppB", bundleId: "com.example.appb", title: "New Scratch", workspace: "1", monitorId: 1, layout: .hTiles),
            ]),
            ("2", false, []),
            ("3", false, []),
            ("4", false, []),
        ])

        let plan = WindowRestorePlanner.plan(saved: saved, setupName: "Desk", live: live)
        #expect(plan.moves.count == 1)
        #expect(plan.moves[0].windowId == 900)
        #expect(plan.moves[0].toDesktop == "3")
        #expect(plan.moves[0].matchKind == .bundleAndTitle)
    }

    @Test func skipsUnknownDesktopsRecentlyTouchedDesktopsAndFloatingOrFullscreenWindows() {
        let now = makeDate(2_000)
        let saved = SetupWindowSnapshot(
            setupId: setupId,
            capturedAt: makeDate(1_000),
            windows: [
                // Target desktop "99" does not exist.
                RememberedWindow(windowId: 1, bundleId: "com.example.a", appName: "AppA", title: "A", desktopId: "99"),
                // Sitting on desktop "1" which user touched 10 s ago (< 30 s guard).
                RememberedWindow(windowId: 2, bundleId: "com.example.b", appName: "AppB", title: "B", desktopId: "3"),
                // Sitting on desktop "2" which user touched 45 s ago (expired -> eligible), floating!
                RememberedWindow(windowId: 3, bundleId: "com.example.c", appName: "AppC", title: "C", desktopId: "3"),
                // Sitting on desktop "2", fullscreen!
                RememberedWindow(windowId: 4, bundleId: "com.example.d", appName: "AppD", title: "D", desktopId: "3"),
                // Sitting on desktop "2", tiled -> moves cleanly!
                RememberedWindow(windowId: 5, bundleId: "com.example.e", appName: "AppE", title: "E", desktopId: "3"),
            ]
        )

        let live = makeSnapshot([
            ("1", false, [
                Window(id: 1, appName: "AppA", bundleId: "com.example.a", title: "A", workspace: "1", monitorId: 1, layout: .hTiles),
                Window(id: 2, appName: "AppB", bundleId: "com.example.b", title: "B", workspace: "1", monitorId: 1, layout: .hTiles),
            ]),
            ("2", false, [
                Window(id: 3, appName: "AppC", bundleId: "com.example.c", title: "C", workspace: "2", monitorId: 1, layout: .floating),
                Window(id: 4, appName: "AppD", bundleId: "com.example.d", title: "D", workspace: "2", monitorId: 1, layout: .hTiles, isFullscreen: true),
                Window(id: 5, appName: "AppE", bundleId: "com.example.e", title: "E", workspace: "2", monitorId: 1, layout: .hTiles),
            ]),
            ("3", false, []),
        ])

        let touched = [
            "1": makeDate(1_990), // protected (10s ago)
            "2": makeDate(1_955), // expired (45s ago)
        ]

        // Default: never moves floating/fullscreen windows without saying so.
        let defaultPlan = WindowRestorePlanner.plan(
            saved: saved,
            setupName: "Desk",
            live: live,
            recentlyTouchedDesktops: touched,
            now: now,
            recentTouchWindowSeconds: 30,
            includeFloatingAndFullscreen: false
        )
        #expect(defaultPlan.moves.map(\.windowId) == [5])
        #expect(defaultPlan.skippedUnknownDesktop.map(\.windowId) == [1])
        #expect(defaultPlan.skippedRecentlyTouched.map(\.windowId) == [2])
        #expect(defaultPlan.skippedFloatingOrFullscreen.map(\.windowId) == [3, 4])
        #expect(defaultPlan.disclosureNote?.contains("floating or fullscreen") == true)

        // When explicitly opted in, floating/fullscreen windows are included AND disclosed.
        let inclusivePlan = WindowRestorePlanner.plan(
            saved: saved,
            setupName: "Desk",
            live: live,
            recentlyTouchedDesktops: touched,
            now: now,
            recentTouchWindowSeconds: 30,
            includeFloatingAndFullscreen: true
        )
        #expect(inclusivePlan.moves.map(\.windowId) == [3, 4, 5])
        #expect(inclusivePlan.hasSpecialWindowsMoved == true)
        #expect(inclusivePlan.disclosureNote?.contains("Includes 2 floating or fullscreen") == true)
    }
}
