import Testing
@testable import CompanionCore

@Suite struct AeroSpaceClientTests {
    @Test func decodesThreeMonitors() async throws {
        let json = try fixture("monitors-3.json")
        let runner = FakeRunner([["list-monitors", "--json"]: CommandResult(stdout: json)])
        let monitors = try await AeroSpaceClient(runner: runner).monitors()
        #expect(monitors.count == 3)
        #expect(monitors.first?.name == "SAMSUNG")
    }

    @Test func decodesOneMonitor() async throws {
        let runner = FakeRunner([["list-monitors", "--json"]: CommandResult(stdout: try fixture("monitors-1.json"))])
        let monitors = try await AeroSpaceClient(runner: runner).monitors()
        #expect(monitors == [Monitor(id: 1, name: "Built-in Retina Display")])
    }

    @Test func decodesWorkspaces() async throws {
        let args = ["list-workspaces", "--all", "--json", "--format", AeroSpaceClient.workspacesFormat]
        let runner = FakeRunner([args: CommandResult(stdout: try fixture("workspaces.json"))])
        let ws = try await AeroSpaceClient(runner: runner).workspaces()
        #expect(!ws.isEmpty)
        #expect(ws.filter(\.isVisible).count == 1)
        #expect(ws.allSatisfy { $0.rootLayout == nil })
    }

    @Test func decodesWorkspacesWithRootLayout() async throws {
        let args = ["list-workspaces", "--all", "--json", "--format", AeroSpaceClient.workspacesFormat]
        let json = """
        [
          {"workspace": "1", "monitor-id": 1, "workspace-is-visible": true, "workspace-root-container-layout": "h_tiles"},
          {"workspace": "2", "monitor-id": 1, "workspace-is-visible": false, "workspace-root-container-layout": "v_accordion"}
        ]
        """
        let runner = FakeRunner([args: CommandResult(stdout: json)])
        let ws = try await AeroSpaceClient(runner: runner).workspaces()
        #expect(ws.map(\.rootLayout) == [.hTiles, .vAccordion])
    }

    @Test func decodesWindowsWithWorkspace() async throws {
        let args = ["list-windows", "--all", "--json", "--format", AeroSpaceClient.windowsFormat]
        let runner = FakeRunner([args: CommandResult(stdout: try fixture("windows.json"))])
        let windows = try await AeroSpaceClient(runner: runner).windows()
        #expect(!windows.isEmpty)
        #expect(windows.allSatisfy { !$0.workspace.isEmpty && $0.layout == nil && !$0.isFullscreen })
    }

    @Test func decodesWindowsWithLayoutAndFullscreen() async throws {
        let args = ["list-windows", "--all", "--json", "--format", AeroSpaceClient.windowsFormat]
        let json = """
        [
          {"window-id": 10, "app-name": "Code", "app-bundle-id": "com.microsoft.VSCode", "window-title": "main.swift",
           "workspace": "3", "monitor-id": 1, "window-layout": "h_tiles", "window-is-fullscreen": false},
          {"window-id": 11, "app-name": "Finder", "app-bundle-id": "com.apple.finder", "window-title": "Home",
           "workspace": "3", "monitor-id": 1, "window-layout": "floating", "window-is-fullscreen": false},
          {"window-id": 12, "app-name": "Safari", "app-bundle-id": "com.apple.Safari", "window-title": "Docs",
           "workspace": "4", "monitor-id": 1, "window-layout": "v_accordion", "window-is-fullscreen": true}
        ]
        """
        let runner = FakeRunner([args: CommandResult(stdout: json)])
        let windows = try await AeroSpaceClient(runner: runner).windows()
        #expect(windows.map(\.layout) == [.hTiles, .floating, .vAccordion])
        #expect(windows.map(\.isFullscreen) == [false, false, true])
        #expect(windows[0].layout?.isTiled == true)
        #expect(windows[1].layout?.isFloating == true)
        #expect(windows[2].layout?.isAccordion == true)
    }

    @Test func decodesRunningAppsDeduplicatedAndSorted() async throws {
        let json = """
        [
          {"app-bundle-id": "com.tinyspeck.slackmacgap", "app-name": "Slack", "app-pid": 12},
          {"app-bundle-id": "md.obsidian", "app-name": "Obsidian", "app-pid": 34},
          {"app-bundle-id": "com.tinyspeck.slackmacgap", "app-name": "Slack", "app-pid": 56},
          {"app-bundle-id": "", "app-name": "Helper", "app-pid": 78}
        ]
        """
        let runner = FakeRunner([["list-apps", "--json"]: CommandResult(stdout: json)])
        let apps = try await AeroSpaceClient(runner: runner).apps()
        #expect(apps == [
            RunningApp(bundleId: "md.obsidian", name: "Obsidian"),
            RunningApp(bundleId: "com.tinyspeck.slackmacgap", name: "Slack"),
        ])
    }

    @Test func focusedWindowId() async throws {
        let args = ["list-windows", "--focused", "--json", "--format", "%{window-id}"]
        let ok = FakeRunner([args: CommandResult(stdout: "[{\"window-id\": 42}]")])
        #expect(try await AeroSpaceClient(runner: ok).focusedWindowId() == 42)
        let none = FakeRunner([args: CommandResult(stdout: "[]")])
        #expect(try await AeroSpaceClient(runner: none).focusedWindowId() == nil)
        let failed = FakeRunner([args: CommandResult(stderr: "No window is focused", exitCode: 1)])
        #expect(try await AeroSpaceClient(runner: failed).focusedWindowId() == nil)
    }

    @Test func modesList() async throws {
        let runner = FakeRunner([["config", "--get", "mode", "--keys"]: CommandResult(stdout: "main\nservice\nsplit\n")])
        #expect(try await AeroSpaceClient(runner: runner).modes() == ["main", "service", "split"])
    }

    @Test func bindingsOfSplitMode() async throws {
        let runner = FakeRunner([["config", "--get", "mode.split.binding", "--json"]:
                                    CommandResult(stdout: try fixture("binding-split.json"))])
        let b = try await AeroSpaceClient(runner: runner).bindings(mode: "split")
        #expect(b["left"] == "join-with left; mode main")
    }

    @Test func configPathTrimmed() async throws {
        let runner = FakeRunner([["config", "--config-path"]: CommandResult(stdout: "/Users/tester/.aerospace.toml\n")])
        #expect(try await AeroSpaceClient(runner: runner).configPath().path == "/Users/tester/.aerospace.toml")
    }

    @Test func parsesVersion() async throws {
        let out = "aerospace CLI client version: 0.21.3-Beta d56e1637c3a1ed660d0cadd7534e94fb3218d1c3\nAeroSpace.app server version: 0.21.3-Beta d56e\n"
        let runner = FakeRunner([["--version"]: CommandResult(stdout: out)])
        #expect(try await AeroSpaceClient(runner: runner).version() == SemVer(0, 21, 3))
        #expect(SemVer(0, 21, 3) < SemVer(1, 0, 0))
    }

    @Test func nonZeroExitMapsToFailed() async throws {
        let bad = CommandResult(stderr: "boom", exitCode: 1)
        let runner = FakeRunner([["list-monitors", "--json"]: bad])
        await #expect(throws: CLIError.failed(bad)) { try await AeroSpaceClient(runner: runner).monitors() }
    }

    @Test func serverDownMapsToNotRunning() async throws {
        let msg = "Can't connect to AeroSpace server. Is AeroSpace.app running?"
        let runner = FakeRunner([["list-monitors", "--json"]: CommandResult(stderr: msg, exitCode: 1)])
        await #expect(throws: CLIError.notRunning(msg)) { try await AeroSpaceClient(runner: runner).monitors() }
    }

    @Test func processRunnerTimesOut() async throws {
        let r = ProcessRunner(binary: fileURL("/bin/sleep"), timeout: .milliseconds(200))
        await #expect(throws: CLIError.timedOut) { try await r.run(["5"]) }
    }

    @Test func missingBinary() async throws {
        let r = ProcessRunner(binary: fileURL("/nonexistent"))
        await #expect(throws: CLIError.notInstalled) { try await r.run([]) }
    }

    @Test func processRunnerCapturesOutputAndExit() async throws {
        let r = ProcessRunner(binary: fileURL("/bin/sh"))
        let res = try await r.run(["-c", "echo out; echo err >&2; exit 3"])
        #expect(res == CommandResult(stdout: "out\n", stderr: "err\n", exitCode: 3))
    }
}
