import Foundation

/// Settings for "Follow an app to its desktop" stored in Hangar (never in `~/.aerospace.toml`).
/// Off by default globally so Hangar never switches desktops unexpectedly.
public struct AppRuleFollowSettings: Codable, Equatable, Sendable {
    public var globalEnabled: Bool
    /// Per-rule overrides keyed by bundle ID. When omitted, inherits `true` once `globalEnabled` is turned on.
    public var perRuleEnabled: [String: Bool]

    public init(globalEnabled: Bool = false, perRuleEnabled: [String: Bool] = [:]) {
        self.globalEnabled = globalEnabled
        self.perRuleEnabled = perRuleEnabled
    }

    public func isRuleEnabled(for bundleId: String) -> Bool {
        perRuleEnabled[bundleId] ?? true
    }

    public func shouldFollow(bundleId: String) -> Bool {
        globalEnabled && isRuleEnabled(for: bundleId)
    }

    public mutating func setRuleEnabled(_ enabled: Bool, for bundleId: String) {
        let trimmed = bundleId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        perRuleEnabled[trimmed] = enabled
    }
}

/// Atomic JSON persistence for follow-to-desktop settings (`<supportDir>/app-rule-follow.json`).
public struct AppRuleFollowStore: Sendable {
    public static let filename = "app-rule-follow.json"
    private let file: URL

    public init(directory: URL) {
        self.file = directory.appendingPathComponent(Self.filename)
    }

    public func load() -> AppRuleFollowSettings {
        guard FileManager.default.fileExists(atPath: file.path),
              let data = try? Data(contentsOf: file),
              let decoded = try? JSONDecoder().decode(AppRuleFollowSettings.self, from: data)
        else { return AppRuleFollowSettings() }
        return decoded
    }

    public func save(_ settings: AppRuleFollowSettings) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(settings).write(to: file, options: .atomic)
    }
}

public enum AppRuleFollowIgnoreReason: Equatable, Sendable {
    case readOnly
    case overviewOpen
    case missingBundleId
    case noDesktopRule
    case disabledGlobally
    case disabledForRule
    case noRecentUserAction
    case userActionExpired
    case alreadyOnTargetDesktop
    case duplicateWithinBurst
}

public enum AppRuleFollowOutcome: Equatable, Sendable {
    case follow(workspace: String, bundleId: String)
    case ignore(AppRuleFollowIgnoreReason)
}

/// Pure decision engine for following a newly detected window of a ruled app to its desktop.
/// Only follows when the user explicitly launched or activated that app within `windowSeconds` (~2 s);
/// never follows background windows or notifications appearing without user action.
public struct AppRuleFollowTracker: Equatable, Sendable {
    public static let defaultWindowSeconds: TimeInterval = 2.0

    private var recentUserActions: [String: Date] = [:]
    private var lastFollowedAction: [String: Date] = [:]

    public init() {}

    /// Records a user-initiated `NSWorkspace` launch or activation for `bundleId`.
    public mutating func recordUserAction(bundleId: String?, at date: Date = Date()) {
        guard let bundleId else { return }
        let trimmed = bundleId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentUserActions[trimmed] = date
    }

    /// Evaluates whether Hangar should switch to the ruled app's target desktop for a `window-detected` event.
    public mutating func evaluate(
        bundleId rawBundleId: String?,
        rules: [AppRuleEntry],
        settings: AppRuleFollowSettings,
        currentFocusedWorkspace: String?,
        isOverviewOpen: Bool = false,
        isReadOnly: Bool = false,
        now: Date = Date(),
        windowSeconds: TimeInterval = defaultWindowSeconds
    ) -> AppRuleFollowOutcome {
        guard !isReadOnly else { return .ignore(.readOnly) }
        guard !isOverviewOpen else { return .ignore(.overviewOpen) }

        guard let rawBundleId else { return .ignore(.missingBundleId) }
        let bundleId = rawBundleId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleId.isEmpty else { return .ignore(.missingBundleId) }

        guard let targetWorkspace = targetDesktop(for: bundleId, in: rules) else {
            return .ignore(.noDesktopRule)
        }

        guard settings.globalEnabled else { return .ignore(.disabledGlobally) }
        guard settings.isRuleEnabled(for: bundleId) else { return .ignore(.disabledForRule) }

        guard let lastAction = recentUserActions[bundleId] else {
            return .ignore(.noRecentUserAction)
        }

        let elapsed = now.timeIntervalSince(lastAction)
        guard elapsed >= 0 && elapsed <= windowSeconds else {
            return .ignore(.userActionExpired)
        }

        if currentFocusedWorkspace == targetWorkspace {
            return .ignore(.alreadyOnTargetDesktop)
        }

        if lastFollowedAction[bundleId] == lastAction {
            return .ignore(.duplicateWithinBurst)
        }

        lastFollowedAction[bundleId] = lastAction
        return .follow(workspace: targetWorkspace, bundleId: bundleId)
    }

    private func targetDesktop(for bundleId: String, in rules: [AppRuleEntry]) -> String? {
        for entry in rules {
            guard case .managed(let rule) = entry,
                  rule.bundleId == bundleId,
                  case .desktop(let ws) = rule.action
            else { continue }
            return ws
        }
        return nil
    }
}
