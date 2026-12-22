public enum Direction: String, Sendable, CaseIterable {
    case left, down, up, right
}

public enum AeroAction: Sendable, Equatable {
    case focusWindow(Int)
    case focusWorkspace(String)
    case focusNextWorkspace
    case focusPrevWorkspace
    case workspaceBackAndForth
    case moveWindow(Int, toWorkspace: String)
    case moveWindowToMonitor(Int, monitorId: Int)
    case moveWorkspaceToMonitor(workspace: String, monitor: String)
    case joinWith(Int, Direction)
    case swap(Int, Direction)
    case swapDFS(Int, next: Bool)
    case move(Int, Direction)
    case toggleOrientation(Int)
    case toggleAccordion(Int)
    case toggleFloating(Int)
    case toggleFullscreen(Int)
    case balanceSizes(workspace: String)
    case flatten(workspace: String)

    /// CLI arguments (binary excluded). Verified against AeroSpace 0.21.3-Beta.
    public var args: [String] {
        switch self {
        case .focusWindow(let id): ["focus", "--window-id", String(id)]
        case .focusWorkspace(let ws): ["workspace", ws]
        case .focusNextWorkspace: ["workspace", "--wrap-around", "next"]
        case .focusPrevWorkspace: ["workspace", "--wrap-around", "prev"]
        case .workspaceBackAndForth: ["workspace-back-and-forth"]
        case .moveWindow(let id, let ws): ["move-node-to-workspace", "--window-id", String(id), ws]
        case .moveWindowToMonitor(let id, let m): ["move-node-to-monitor", "--window-id", String(id), String(m)]
        case .moveWorkspaceToMonitor(let ws, let m): ["move-workspace-to-monitor", "--workspace", ws, m]
        case .joinWith(let id, let d): ["join-with", "--window-id", String(id), d.rawValue]
        case .swap(let id, let d): ["swap", "--window-id", String(id), d.rawValue]
        case .swapDFS(let id, let next): ["swap", "--window-id", String(id), "--wrap-around", next ? "dfs-next" : "dfs-prev"]
        case .move(let id, let d): ["move", "--window-id", String(id), d.rawValue]
        case .toggleOrientation(let id): ["layout", "--window-id", String(id), "tiles", "horizontal", "vertical"]
        case .toggleAccordion(let id): ["layout", "--window-id", String(id), "accordion", "horizontal", "vertical"]
        case .toggleFloating(let id): ["layout", "--window-id", String(id), "floating", "tiling"]
        case .toggleFullscreen(let id): ["fullscreen", "--window-id", String(id)]
        case .balanceSizes(let ws): ["balance-sizes", "--workspace", ws]
        case .flatten(let ws): ["flatten-workspace-tree", "--workspace", ws]
        }
    }
}

public enum ActionError: Error, Equatable {
    case windowGone
}

extension AeroSpaceClient {
    /// Throws `ActionError.windowGone` only for AeroSpace's exact complaint (0.21.3, rc 2):
    /// `Invalid <window-id> 99999999 passed to --window-id`. Any other failure stays a `CLIError`.
    public func perform(_ action: AeroAction) async throws {
        do {
            try await exec(action.args)
        } catch CLIError.failed(let result) {
            if result.stderr.contains(/Invalid <window-id> \d+ passed to --window-id/) { throw ActionError.windowGone }
            throw CLIError.failed(result)
        }
    }
}
