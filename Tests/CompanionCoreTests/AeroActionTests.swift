import Testing
@testable import CompanionCore

@Suite struct AeroActionTests {
    @Test(arguments: [
        (AeroAction.moveWindow(7, toWorkspace: "3"), ["move-node-to-workspace", "--window-id", "7", "3"]),
        (.moveWindowToMonitor(7, monitorId: 2), ["move-node-to-monitor", "--window-id", "7", "2"]),
        (.moveWorkspaceToMonitor(workspace: "3", monitor: "2"), ["move-workspace-to-monitor", "--workspace", "3", "2"]),
        (.joinWith(7, .left), ["join-with", "--window-id", "7", "left"]),
        (.swap(7, .right), ["swap", "--window-id", "7", "right"]),
        (.swapDFS(7, next: true), ["swap", "--window-id", "7", "--wrap-around", "dfs-next"]),
        (.swapDFS(7, next: false), ["swap", "--window-id", "7", "--wrap-around", "dfs-prev"]),
        (.move(7, .up), ["move", "--window-id", "7", "up"]),
        (.toggleOrientation(7), ["layout", "--window-id", "7", "tiles", "horizontal", "vertical"]),
        (.toggleAccordion(7), ["layout", "--window-id", "7", "accordion", "horizontal", "vertical"]),
        (.toggleFloating(7), ["layout", "--window-id", "7", "floating", "tiling"]),
        (.focusWindow(7), ["focus", "--window-id", "7"]),
        (.focusWorkspace("3"), ["workspace", "3"]),
        (.focusNextWorkspace, ["workspace", "--wrap-around", "next"]),
        (.focusPrevWorkspace, ["workspace", "--wrap-around", "prev"]),
        (.workspaceBackAndForth, ["workspace-back-and-forth"]),
        (.toggleFullscreen(7), ["fullscreen", "--window-id", "7"]),
        (.balanceSizes(workspace: "3"), ["balance-sizes", "--workspace", "3"]),
        (.flatten(workspace: "3"), ["flatten-workspace-tree", "--workspace", "3"]),
    ])
    func args(action: AeroAction, expected: [String]) {
        #expect(action.args == expected)
    }

    @Test func performSendsArgs() async throws {
        let runner = FakeRunner()
        try await AeroSpaceClient(runner: runner).perform(.focusWindow(7))
        #expect(runner.calls == [["focus", "--window-id", "7"]])
    }

    @Test func windowGone() async throws {
        let runner = FakeRunner()
        runner.setFallback(.success(CommandResult(stderr: "Invalid <window-id> 99999999 passed to --window-id", exitCode: 2)))
        await #expect(throws: ActionError.windowGone) {
            try await AeroSpaceClient(runner: runner).perform(.moveWindow(99999999, toWorkspace: "3"))
        }
    }

    @Test func otherWindowComplaintIsNotWindowGone() async throws {
        let bad = CommandResult(stderr: "Can't move: window is in a different mode", exitCode: 1)
        let runner = FakeRunner()
        runner.setFallback(.success(bad))
        await #expect(throws: CLIError.failed(bad)) {
            try await AeroSpaceClient(runner: runner).perform(.moveWindow(7, toWorkspace: "3"))
        }
    }

    @Test func otherFailureStaysCLIError() async throws {
        let bad = CommandResult(stderr: "something else", exitCode: 1)
        let runner = FakeRunner()
        runner.setFallback(.success(bad))
        await #expect(throws: CLIError.failed(bad)) {
            try await AeroSpaceClient(runner: runner).perform(.focusWorkspace("3"))
        }
    }

    @Test func serverDownStaysNotRunning() async throws {
        let msg = "Can't connect to AeroSpace server. Is AeroSpace.app running?"
        let runner = FakeRunner()
        runner.setFallback(.success(CommandResult(stderr: msg, exitCode: 1)))
        await #expect(throws: CLIError.notRunning(msg)) {
            try await AeroSpaceClient(runner: runner).perform(.focusWindow(7))
        }
    }
}
