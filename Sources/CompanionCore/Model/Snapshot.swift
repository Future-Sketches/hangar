import Foundation

public struct Desktop: Sendable, Equatable, Identifiable {
    public let id: String
    public let isVisible: Bool
    public let isStray: Bool
    public let windows: [Window]
    public let rootLayout: ContainerLayout?

    public init(id: String, isVisible: Bool, isStray: Bool, windows: [Window], rootLayout: ContainerLayout? = nil) {
        self.id = id
        self.isVisible = isVisible
        self.isStray = isStray
        self.windows = windows
        self.rootLayout = rootLayout
    }
}

public struct Screen: Sendable, Equatable, Identifiable {
    public let id: Int
    public let name: String
    public let desktops: [Desktop]

    public init(id: Int, name: String, desktops: [Desktop]) {
        self.id = id
        self.name = name
        self.desktops = desktops
    }
}

/// What the map shows: screens → desktops → windows.
public struct Snapshot: Sendable, Equatable {
    public let screens: [Screen]

    public init(screens: [Screen]) { self.screens = screens }

    /// A desktop is stray when `persistent` is non-empty and does not contain it.
    /// Empty, non-visible stray desktops are left out.
    public static func build(
        monitors: [Monitor], workspaces: [Workspace], windows: [Window], persistent: Set<String>
    ) -> Snapshot {
        let byWorkspace = Dictionary(grouping: windows, by: \.workspace)
        let screens = monitors.map { monitor -> Screen in
            let desktops = workspaces
                .filter { $0.monitorId == monitor.id }
                .sorted { $0.name.compare($1.name, options: .numeric) == .orderedAscending }
                .compactMap { ws -> Desktop? in
                    let stray = !persistent.isEmpty && !persistent.contains(ws.name)
                    let wins = byWorkspace[ws.name] ?? []
                    if stray && wins.isEmpty && !ws.isVisible { return nil }
                    return Desktop(
                        id: ws.name,
                        isVisible: ws.isVisible,
                        isStray: stray,
                        windows: wins,
                        rootLayout: ws.rootLayout
                    )
                }
            return Screen(id: monitor.id, name: monitor.name, desktops: desktops)
        }
        return Snapshot(screens: screens)
    }
}

public enum PersistentWorkspaces {
    /// Reads `persistent-workspaces = [...]` (one or several lines, ' or " quotes). Missing → empty.
    public static func parse(configText: String) -> Set<String> {
        let live = configText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            .joined(separator: "\n")
        guard let match = live.firstMatch(of: /persistent-workspaces\s*=\s*\[([^\]]*)\]/) else { return [] }
        let body = match.1.split(separator: "\n").map { line -> String in
            // Drop trailing comments (names are plain, so a # inside quotes is not a concern here).
            line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        }.joined(separator: "\n")
        return Set(body.matches(of: /['"]([^'"]*)['"]/).map { String($0.1) })
    }
}
