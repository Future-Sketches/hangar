import CoreGraphics
import Foundation

/// One desktop indicator pill/dot in the desktop-switch HUD for the active screen.
public struct DesktopSwitchHUDItem: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let label: String?
    public let isCurrent: Bool
    public let windowCount: Int

    public var hasWindows: Bool { windowCount > 0 }

    public init(id: String, label: String? = nil, isCurrent: Bool, windowCount: Int) {
        self.id = id
        self.label = label
        self.isCurrent = isCurrent
        self.windowCount = windowCount
    }
}

/// One deduplicated app icon displayed for the active desktop in the desktop-switch HUD.
public struct DesktopSwitchHUDApp: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let bundleId: String?
    public let appName: String

    public init(id: String, bundleId: String?, appName: String) {
        self.id = id
        self.bundleId = bundleId
        self.appName = appName
    }
}

/// Complete, pure render model for the desktop-switch HUD on the screen showing the active desktop.
public struct DesktopSwitchHUDState: Equatable, Sendable {
    public let screenId: Int?
    public let screenName: String?
    public let currentDesktopId: String
    public let title: String
    public let desktops: [DesktopSwitchHUDItem]
    public let apps: [DesktopSwitchHUDApp]
    public let overflowAppCount: Int

    public init(
        screenId: Int?,
        screenName: String?,
        currentDesktopId: String,
        title: String,
        desktops: [DesktopSwitchHUDItem],
        apps: [DesktopSwitchHUDApp],
        overflowAppCount: Int = 0
    ) {
        self.screenId = screenId
        self.screenName = screenName
        self.currentDesktopId = currentDesktopId
        self.title = title
        self.desktops = desktops
        self.apps = apps
        self.overflowAppCount = overflowAppCount
    }

    public var totalAppCount: Int { apps.count + overflowAppCount }

    public var debugLogMessage: String {
        let whereText = screenName.map { " on \($0)" } ?? ""
        return "show \(title)\(whereText) (\(desktops.count) desktops, \(totalAppCount) apps)"
    }
}

/// Pure model for the non-activating desktop-switch HUD (which desktops belong to the target
/// screen, their order, the active desktop, its deduplicated apps, display pairing, and visibility).
public enum DesktopSwitchHUD {
    public static let defaultsKey = "showDesktopSwitchHUD"
    public static let defaultEnabled = true
    public static let displayDurationSeconds: Double = 0.8
    public static let defaultMaxVisibleApps = 6

    /// Visibility gate: suppressed when disabled, when Overview is open, or on a no-op switch.
    public static func shouldShow(
        enabled: Bool,
        isOverviewOpen: Bool,
        workspace: String,
        previousWorkspace: String?
    ) -> Bool {
        guard enabled, !isOverviewOpen else { return false }
        let trimmed = workspace.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let previousWorkspace, previousWorkspace == trimmed { return false }
        return true
    }

    /// Builds the HUD state for `workspace` from `snapshot`, scoped to the single screen that holds
    /// `workspace`, with that screen's desktops sorted numerically and unique app icons on `workspace`.
    public static func state(
        forWorkspace workspace: String,
        in snapshot: Snapshot?,
        labels: DesktopLabels = .empty,
        maxVisibleApps: Int = defaultMaxVisibleApps
    ) -> DesktopSwitchHUDState {
        let cap = max(0, maxVisibleApps)
        let title = desktopTitle(for: workspace, labels: labels)

        guard let snapshot,
              let screen = snapshot.screens.first(where: { $0.desktops.contains { $0.id == workspace } })
        else {
            return DesktopSwitchHUDState(
                screenId: nil,
                screenName: nil,
                currentDesktopId: workspace,
                title: title,
                desktops: [DesktopSwitchHUDItem(id: workspace, label: labels.label(for: workspace), isCurrent: true, windowCount: 0)],
                apps: [],
                overflowAppCount: 0
            )
        }

        let ordered = screen.desktops
            .filter { !$0.isStray || $0.id == workspace || !$0.windows.isEmpty }
            .sorted { $0.id.compare($1.id, options: .numeric) == .orderedAscending }

        let items = ordered.map { desktop in
            DesktopSwitchHUDItem(
                id: desktop.id,
                label: labels.label(for: desktop.id),
                isCurrent: desktop.id == workspace,
                windowCount: desktop.windows.count
            )
        }

        let currentDesktop = ordered.first { $0.id == workspace }
        var seenApps = Set<String>()
        var allApps: [DesktopSwitchHUDApp] = []
        for win in currentDesktop?.windows ?? [] {
            let trimmedBid = win.bundleId?.trimmingCharacters(in: .whitespacesAndNewlines)
            let bid = (trimmedBid?.isEmpty == false) ? trimmedBid : nil
            let key = bid ?? win.appName
            guard !key.isEmpty, seenApps.insert(key).inserted else { continue }
            allApps.append(DesktopSwitchHUDApp(id: key, bundleId: bid, appName: win.appName))
        }

        let visibleApps = Array(allApps.prefix(cap))
        let overflow = max(0, allApps.count - visibleApps.count)

        return DesktopSwitchHUDState(
            screenId: screen.id,
            screenName: screen.name,
            currentDesktopId: workspace,
            title: title,
            desktops: items,
            apps: visibleApps,
            overflowAppCount: overflow
        )
    }

    /// Maps the AeroSpace screen showing the switched-to desktop onto the matching `NSScreen` index
    /// using the same display-assignment logic as Overview, falling back cleanly when unavailable.
    public static func targetDisplayIndex(
        forScreenId screenId: Int?,
        screens: [Screen],
        displays: [ScreenFrame],
        fallbackIndex: Int = 0
    ) -> Int? {
        guard !displays.isEmpty else { return nil }
        let safeFallback = min(max(0, fallbackIndex), displays.count - 1)
        guard let screenId else { return safeFallback }
        let assigned = OverviewLayout.assign(screens, to: displays, primaryIndex: safeFallback)
        if let hit = assigned.first(where: { display in display.screens.contains { $0.id == screenId } }) {
            return hit.index
        }
        return safeFallback
    }

    public static func desktopTitle(for workspace: String, labels: DesktopLabels = .empty) -> String {
        labels.hudTitle(for: workspace)
    }
}
