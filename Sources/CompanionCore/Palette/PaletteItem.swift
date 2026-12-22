import Foundation

/// What picking a palette row does. The app maps each case onto the model; the palette never calls the CLI itself.
public enum PaletteCommand: Sendable, Equatable {
    case aero(AeroAction)
    case chooseSetup(UUID)
    case undoLastChange
    case showShortcuts
    case openOverview
    case openSettings
    case openLogitechSettings
    case openMacOSShortcuts
    case restoreMacOSShortcuts
    case showTips
    case tidyUp(desktop: String)
    case putWindowsBack
}

public enum PaletteCategory: String, CaseIterable, Sendable, Equatable, Identifiable {
    case recent = "Recent"
    case desktops = "Desktops"
    case windows = "Windows"
    case layout = "Layout"
    case setups = "Setups"
    case app = "Hangar"

    public var id: String { rawValue }
}

public struct PaletteItem: Sendable, Equatable, Identifiable {
    public let id: String
    /// What history remembers it by: stable across launches (window ids are not).
    public let memoryKey: String
    public let title: String
    public let subtitle: String?
    /// SF Symbol name.
    public let symbol: String
    /// Plain words that should find it («move» finds «Send …»). Not shown.
    public let keywords: [String]
    /// «⌥H» or «Hyper S, then ←»; nil when nothing is bound.
    public let shortcut: String?
    public let category: PaletteCategory
    public let bundleId: String?
    public let command: PaletteCommand

    public init(
        id: String,
        memoryKey: String? = nil,
        title: String,
        subtitle: String? = nil,
        symbol: String,
        keywords: [String] = [],
        shortcut: String? = nil,
        category: PaletteCategory = .app,
        bundleId: String? = nil,
        command: PaletteCommand
    ) {
        self.id = id
        self.memoryKey = memoryKey ?? id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.keywords = keywords
        self.shortcut = shortcut
        self.category = category
        self.bundleId = bundleId
        self.command = command
    }
}

extension AeroAction {
    /// The command a key binding for this action would hold, to look its shortcut up. Nil when a binding
    /// can't mean the same thing (an action on one specific window, or a move to a screen by number).
    public var configCommand: String? {
        switch self {
        case .focusWorkspace(let ws): "workspace \(ws)"
        case .focusNextWorkspace: "workspace next"
        case .focusPrevWorkspace: "workspace prev"
        case .workspaceBackAndForth: "workspace-back-and-forth"
        case .moveWindow(_, let ws): "move-node-to-workspace \(ws)"
        case .joinWith(_, let d): "join-with \(d.rawValue)"
        case .swap(_, let d): "swap \(d.rawValue)"
        case .move(_, let d): "move \(d.rawValue)"
        case .toggleOrientation: "layout tiles horizontal vertical"
        case .toggleAccordion: "layout accordion horizontal vertical"
        case .toggleFloating: "layout floating tiling"
        case .toggleFullscreen: "fullscreen"
        case .balanceSizes: "balance-sizes"
        case .flatten: "flatten-workspace-tree"
        case .focusWindow, .moveWindowToMonitor, .moveWorkspaceToMonitor, .swapDFS: nil
        }
    }
}
