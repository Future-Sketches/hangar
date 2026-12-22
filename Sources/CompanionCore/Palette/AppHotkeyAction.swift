import Foundation

/// Every Hangar-owned action that can be bound to a global macOS shortcut (Carbon `RegisterEventHotKey`,
/// requiring no Accessibility permission).
///
/// `palette` and `overview` automatically pick a free default candidate key; every other action stays
/// unset until the user explicitly records a shortcut (e.g., to assign to a Logi Options+ button or gesture).
public enum AppHotkeyAction: String, CaseIterable, Identifiable, Hashable, Sendable {
    case palette
    case overview
    case nextDesktop
    case previousDesktop
    case backAndForthDesktop
    case settings
    case showShortcuts
    case tips
    case undoLastChange

    public var id: String { rawValue }

    /// Stable Carbon `EventHotKeyID.id` slot.
    public var slotId: UInt32 {
        switch self {
        case .palette: 1
        case .overview: 2
        case .nextDesktop: 3
        case .previousDesktop: 4
        case .backAndForthDesktop: 5
        case .settings: 6
        case .showShortcuts: 7
        case .tips: 8
        case .undoLastChange: 9
        }
    }

    /// `UserDefaults` key storing the user's preferred hotkey text (e.g. `"ctrl-alt-cmd-p"`).
    /// `paletteHotkey` and `overviewHotkey` are pinned for upgrade compatibility.
    public var defaultsKey: String {
        switch self {
        case .palette: "paletteHotkey"
        case .overview: "overviewHotkey"
        case .nextDesktop: "hotkey.nextDesktop"
        case .previousDesktop: "hotkey.previousDesktop"
        case .backAndForthDesktop: "hotkey.backAndForthDesktop"
        case .settings: "hotkey.settings"
        case .showShortcuts: "hotkey.showShortcuts"
        case .tips: "hotkey.tips"
        case .undoLastChange: "hotkey.undoLastChange"
        }
    }

    public var title: String {
        switch self {
        case .palette: "Command Palette"
        case .overview: "Overview"
        case .nextDesktop: "Next Desktop"
        case .previousDesktop: "Previous Desktop"
        case .backAndForthDesktop: "Last Used Desktop"
        case .settings: "Open Settings"
        case .showShortcuts: "Show Shortcuts"
        case .tips: "Show Tips"
        case .undoLastChange: "Undo Last Change"
        }
    }

    public var description: String {
        switch self {
        case .palette: "Search desktops, windows, and layout actions from any app."
        case .overview: "Hold to peek across every screen, or quick-tap to keep open."
        case .nextDesktop: "Switch to the next desktop (wraps around)."
        case .previousDesktop: "Switch to the previous desktop (wraps around)."
        case .backAndForthDesktop: "Jump back to the desktop you were just on."
        case .settings: "Open Hangar Settings for shortcuts, app rules, and Logitech."
        case .showShortcuts: "Show your main AeroSpace key bindings in plain words."
        case .tips: "Open the Welcome tour and AeroSpace mode guide."
        case .undoLastChange: "Restore the previous AeroSpace config backup and reload."
        }
    }

    /// Candidate fallback keys when unset. `nil` means optional (never claimed until recorded by the user).
    public var defaultCandidates: [HotkeySpec]? {
        switch self {
        case .palette: HotkeyChooser.candidates
        case .overview: HotkeyChooser.overviewCandidates
        default: nil
        }
    }

    public var urlAction: HangarURLAction {
        switch self {
        case .palette: .palette
        case .overview: .overview
        case .nextDesktop: .nextDesktop
        case .previousDesktop: .previousDesktop
        case .backAndForthDesktop: .backAndForthDesktop
        case .settings: .settings(nil)
        case .showShortcuts: .shortcuts
        case .tips: .tips
        case .undoLastChange: .undo
        }
    }

    public static let primaryActions: [AppHotkeyAction] = [.palette, .overview]
    public static let optionalActions: [AppHotkeyAction] = allCases.filter { $0.defaultCandidates == nil }
}

/// Pure resolver deciding which `HotkeySpec` an `AppHotkeyAction` should register given taken keys.
public enum AppHotkeyResolver {
    public static func resolve(
        action: AppHotkeyAction,
        preferred: HotkeySpec?,
        taken: [String]
    ) -> (spec: HotkeySpec, usedPreferred: Bool)? {
        if let candidates = action.defaultCandidates {
            return HotkeyChooser.choose(preferred: preferred, taken: taken, candidates: candidates)
        }
        guard let preferred, preferred.keyCode != nil else { return nil }
        let used = Set(taken.compactMap { HotkeySpec(parsing: $0) })
        guard !used.contains(preferred) else { return nil }
        return (preferred, true)
    }
}
