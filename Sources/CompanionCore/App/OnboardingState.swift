import Foundation

public protocol OnboardingKeyValueStore: Sendable {
    func integer(forKey key: String) -> Int
    func set(_ value: Int, forKey key: String)
    func removeObject(forKey key: String)
}

/// Thread-safe in-memory key-value store for unit tests.
public final class InMemoryOnboardingStore: OnboardingKeyValueStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Int] = [:]

    public init() {}

    public func integer(forKey key: String) -> Int {
        lock.withLock { values[key] ?? 0 }
    }

    public func set(_ value: Int, forKey key: String) {
        lock.withLock { values[key] = value }
    }

    public func removeObject(forKey key: String) {
        lock.withLock { _ = values.removeValue(forKey: key) }
    }
}

/// `UserDefaults`-backed persistence for first-run welcome state.
public final class UserDefaultsOnboardingStore: OnboardingKeyValueStore, @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func integer(forKey key: String) -> Int {
        defaults.integer(forKey: key)
    }

    public func set(_ value: Int, forKey key: String) {
        defaults.set(value, forKey: key)
    }

    public func removeObject(forKey key: String) {
        defaults.removeObject(forKey: key)
    }
}

/// Tracks whether the user has already seen the current version of the Welcome tour.
public struct OnboardingStore: Sendable {
    public static let versionKey = "onboarding.welcomeVersionSeen"
    public static let currentVersion = 1

    private let storage: any OnboardingKeyValueStore

    public init(storage: any OnboardingKeyValueStore = UserDefaultsOnboardingStore()) {
        self.storage = storage
    }

    public var shouldShowOnLaunch: Bool {
        storage.integer(forKey: Self.versionKey) < Self.currentVersion
    }

    public func markCompleted() {
        storage.set(Self.currentVersion, forKey: Self.versionKey)
    }

    public func reset() {
        storage.removeObject(forKey: Self.versionKey)
    }
}

public enum WelcomeStep: Int, CaseIterable, Sendable, Identifiable {
    case welcome = 0
    case surfaces = 1
    case modes = 2
    case safeConfig = 3

    public var id: Int { rawValue }
    public var stepNumber: Int { rawValue + 1 }
    public static var totalSteps: Int { allCases.count }
    public var isFirst: Bool { self == .welcome }
    public var isLast: Bool { self == .safeConfig }
    public var next: WelcomeStep? { WelcomeStep(rawValue: rawValue + 1) }
    public var previous: WelcomeStep? { WelcomeStep(rawValue: rawValue - 1) }
}

public struct WelcomeSurfaceItem: Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let symbol: String
    /// Live shortcut badge (e.g. "⌃⌥⌘P") or a clean fallback ("menu bar").
    public let shortcutBadge: String
    public let summary: String

    public init(id: String, title: String, symbol: String, shortcutBadge: String, summary: String) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.shortcutBadge = shortcutBadge
        self.summary = summary
    }
}

/// Pure, live-interpolated copy for all 4 Welcome screens (nothing personal hard-coded).
public struct WelcomeContent: Equatable, Sendable {
    public let headline: String
    public let tagline: String
    public let surfaces: [WelcomeSurfaceItem]
    public let modes: [ModeInfo]
    public let activeSetupSummary: String

    public var hasSubModes: Bool { modes.contains { $0.name != "main" } }

    public static func build(
        paletteHotkey: String?,
        overviewHotkey: String?,
        bindings: [ShortcutBinding],
        activeSetupName: String?
    ) -> WelcomeContent {
        let modeNames = ShortcutConfig.modes(in: bindings)
        let modeInfos = modeNames.map { ModeDescriptions.describe(mode: $0, bindings: bindings) }
        return assemble(
            paletteHotkey: paletteHotkey,
            overviewHotkey: overviewHotkey,
            modes: modeInfos,
            activeSetupName: activeSetupName
        )
    }

    public static func build(
        paletteHotkey: String?,
        overviewHotkey: String?,
        shortcuts: ShortcutIndex,
        activeSetupName: String?
    ) -> WelcomeContent {
        let modeInfos = shortcuts.modeNames.map { ModeDescriptions.describe(mode: $0, shortcuts: shortcuts) }
        return assemble(
            paletteHotkey: paletteHotkey,
            overviewHotkey: overviewHotkey,
            modes: modeInfos,
            activeSetupName: activeSetupName
        )
    }

    private static func assemble(
        paletteHotkey: String?,
        overviewHotkey: String?,
        modes: [ModeInfo],
        activeSetupName: String?
    ) -> WelcomeContent {
        let cleanedPalette = cleaned(paletteHotkey)
        let cleanedOverview = cleaned(overviewHotkey)

        let surfaces: [WelcomeSurfaceItem] = [
            WelcomeSurfaceItem(
                id: "map",
                title: "Menu-bar Map",
                symbol: "rectangle.3.group",
                shortcutBadge: "menu bar",
                summary: "Click the menu-bar icon to see your screens, drag windows between desktops, and use labeled layout controls."
            ),
            WelcomeSurfaceItem(
                id: "palette",
                title: "Command Palette",
                symbol: "magnifyingglass",
                shortcutBadge: cleanedPalette ?? "menu bar",
                summary: "Type plain words like “send to 3”, “stack”, or “undo”. Every row shows its AeroSpace shortcut so you learn as you go."
            ),
            WelcomeSurfaceItem(
                id: "overview",
                title: "Overview",
                symbol: "squares.leading.rectangle",
                shortcutBadge: cleanedOverview ?? "menu bar",
                summary: "Hold to peek across every screen (or tap to keep open). Drag onto another desktop or a window’s edge to split."
            ),
        ]

        let setupSummary: String
        if let activeSetupName, !activeSetupName.isEmpty {
            setupSummary = "Active setup: “\(activeSetupName)”. Hangar switches setups automatically when displays connect or unplug."
        } else {
            setupSummary = "Save a setup for each desk arrangement so Hangar switches automatically when displays connect or unplug."
        }

        return WelcomeContent(
            headline: "Welcome to \(AppInfo.name)",
            tagline: "See your screens, move windows without memorizing shortcuts, and edit AeroSpace safely.",
            surfaces: surfaces,
            modes: modes,
            activeSetupSummary: setupSummary
        )
    }

    private static func cleaned(_ text: String?) -> String? {
        guard let text else { return nil }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
