import Foundation

public enum AeroEvent: Sendable, Equatable {
    case focusChanged(windowId: Int?, workspace: String)
    case focusedMonitorChanged(monitorId: Int, workspace: String)
    case focusedWorkspaceChanged(workspace: String, previous: String?)
    case modeChanged(String)
    case windowDetected(windowId: Int, workspace: String?, bundleId: String?, appName: String?)
    case bindingTriggered(binding: String, mode: String)

    /// Parses one JSON line of `aerospace subscribe`. Garbage and unknown events give nil.
    public static func parse(line: String) -> AeroEvent? {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = obj["_event"] as? String
        else { return nil }
        func str(_ k: String) -> String? { obj[k] as? String }
        func int(_ k: String) -> Int? { obj[k] as? Int }
        switch name {
        case "focus-changed":
            guard let ws = str("workspace") else { return nil }
            return .focusChanged(windowId: int("windowId"), workspace: ws)
        case "focused-monitor-changed":
            guard let m = int("monitorId"), let ws = str("workspace") else { return nil }
            return .focusedMonitorChanged(monitorId: m, workspace: ws)
        case "focused-workspace-changed":
            guard let ws = str("workspace") else { return nil }
            return .focusedWorkspaceChanged(workspace: ws, previous: str("prevWorkspace"))
        case "mode-changed":
            guard let m = str("mode") else { return nil }
            return .modeChanged(m)
        case "window-detected":
            guard let id = int("windowId") else { return nil }
            return .windowDetected(windowId: id, workspace: str("workspace"),
                                   bundleId: str("appBundleId"), appName: str("appName"))
        case "binding-triggered":
            guard let b = str("binding"), let m = str("mode") else { return nil }
            return .bindingTriggered(binding: b, mode: m)
        default:
            return nil
        }
    }
}
