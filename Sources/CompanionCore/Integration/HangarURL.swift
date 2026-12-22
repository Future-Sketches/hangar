import Foundation

/// Settings sections addressable via `hangar://settings/<section>`.
public enum HangarSettingsSection: String, Equatable, Hashable, Sendable, CaseIterable {
    case general
    case shortcuts
    case appRules = "app-rules"
    case logitech
    case macOSShortcuts = "macos-shortcuts"
    case about

    init?(urlToken: String) {
        switch urlToken.lowercased() {
        case "general": self = .general
        case "shortcuts": self = .shortcuts
        case "app-rules", "apprules", "rules": self = .appRules
        case "logitech": self = .logitech
        case "macos-shortcuts", "macos", "spaces": self = .macOSShortcuts
        case "about": self = .about
        default: return nil
        }
    }
}

/// Layout actions addressable via `hangar://layout/<command>`.
public enum HangarLayoutCommand: String, Equatable, Hashable, Sendable, CaseIterable {
    case tiles
    case accordion
    case float
    case fullscreen
    case balance
    case flatten
    case joinLeft = "join-left"
    case joinRight = "join-right"
    case joinUp = "join-up"
    case joinDown = "join-down"
    case swapLeft = "swap-left"
    case swapRight = "swap-right"
    case swapUp = "swap-up"
    case swapDown = "swap-down"

    init?(urlToken: String) {
        switch urlToken.lowercased() {
        case "tiles", "toggle-orientation", "orientation": self = .tiles
        case "accordion", "tabs": self = .accordion
        case "float", "floating": self = .float
        case "fullscreen": self = .fullscreen
        case "balance", "balance-sizes": self = .balance
        case "flatten", "reset": self = .flatten
        case "join-left": self = .joinLeft
        case "join-right": self = .joinRight
        case "join-up": self = .joinUp
        case "join-down": self = .joinDown
        case "swap-left": self = .swapLeft
        case "swap-right": self = .swapRight
        case "swap-up": self = .swapUp
        case "swap-down": self = .swapDown
        default: return nil
        }
    }

    /// Matching AeroSpace binding command so live shortcuts can be looked up.
    public var configCommand: String {
        switch self {
        case .tiles: "layout tiles horizontal vertical"
        case .accordion: "layout accordion horizontal vertical"
        case .float: "layout floating tiling"
        case .fullscreen: "fullscreen"
        case .balance: "balance-sizes"
        case .flatten: "flatten-workspace-tree"
        case .joinLeft: "join-with left"
        case .joinRight: "join-with right"
        case .joinUp: "join-with up"
        case .joinDown: "join-with down"
        case .swapLeft: "swap left"
        case .swapRight: "swap right"
        case .swapUp: "swap up"
        case .swapDown: "swap down"
        }
    }

    public var label: String { ActionLabels.label(forCommand: configCommand) }
}

/// Every action reachable through Hangar's `hangar://` URL scheme.
public enum HangarURLAction: Equatable, Hashable, Sendable {
    case overview
    case palette
    case settings(HangarSettingsSection?)
    case tips
    case shortcuts
    case undo
    case desktop(String)
    case nextDesktop
    case previousDesktop
    case backAndForthDesktop
    case sendWindow(desktop: String)
    case layout(HangarLayoutCommand)
    case setup(String)
    case restoreMacOSShortcuts
}

/// Safe parser and formatter for Hangar's `hangar://` custom URL scheme.
/// Unknown, malformed, or unsafe URLs always parse to `nil`.
public enum HangarURL {
    public static let scheme = "hangar"

    public static func parse(_ url: URL, labels: DesktopLabels = .empty) -> HangarURLAction? {
        parse(url.absoluteString, labels: labels)
    }

    public static func parse(_ raw: String, labels: DesktopLabels = .empty) -> HangarURLAction? {
        guard !raw.isEmpty,
              !raw.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              let components = URLComponents(string: raw),
              components.scheme?.lowercased() == scheme,
              components.user == nil,
              components.password == nil,
              components.port == nil,
              let rawHost = components.host,
              !rawHost.isEmpty
        else {
            return nil
        }

        guard let segments = decodePathSegments(components.percentEncodedPath) else {
            return nil
        }

        let host = rawHost.lowercased()
        switch host {
        case "overview":
            return segments.isEmpty ? .overview : nil
        case "palette":
            return segments.isEmpty ? .palette : nil
        case "tips":
            return segments.isEmpty ? .tips : nil
        case "shortcuts":
            return segments.isEmpty ? .shortcuts : nil
        case "undo":
            return segments.isEmpty ? .undo : nil
        case "next-desktop":
            return segments.isEmpty ? .nextDesktop : nil
        case "prev-desktop", "previous-desktop":
            return segments.isEmpty ? .previousDesktop : nil
        case "settings":
            if segments.isEmpty { return .settings(nil) }
            guard segments.count == 1, let section = HangarSettingsSection(urlToken: segments[0]) else {
                return nil
            }
            return .settings(section)
        case "desktop":
            guard segments.count == 1 else { return nil }
            let token = segments[0]
            switch token.lowercased() {
            case "next": return .nextDesktop
            case "prev", "previous": return .previousDesktop
            case "back", "back-and-forth": return .backAndForthDesktop
            default:
                if let matchedId = labels.desktopId(matchingLabel: token) {
                    return .desktop(matchedId)
                }
                guard isValidDesktopName(token) else { return nil }
                return .desktop(token)
            }
        case "send-window":
            guard segments.count == 1 else { return nil }
            let token = segments[0]
            if let matchedId = labels.desktopId(matchingLabel: token) {
                return .sendWindow(desktop: matchedId)
            }
            guard isValidDesktopName(token) else { return nil }
            return .sendWindow(desktop: token)
        case "layout":
            guard segments.count == 1, let cmd = HangarLayoutCommand(urlToken: segments[0]) else {
                return nil
            }
            return .layout(cmd)
        case "setup":
            guard segments.count == 1, let name = validatedSetupTarget(segments[0]) else {
                return nil
            }
            return .setup(name)
        case "macos-shortcuts":
            if segments.isEmpty { return .settings(.macOSShortcuts) }
            guard segments.count == 1, segments[0].lowercased() == "restore" else { return nil }
            return .restoreMacOSShortcuts
        case "restore-macos-shortcuts":
            return segments.isEmpty ? .restoreMacOSShortcuts : nil
        default:
            return nil
        }
    }

    public static func format(_ action: HangarURLAction) -> String {
        switch action {
        case .overview:
            return "\(scheme)://overview"
        case .palette:
            return "\(scheme)://palette"
        case .settings(nil):
            return "\(scheme)://settings"
        case .settings(let section?):
            return "\(scheme)://settings/\(section.rawValue)"
        case .tips:
            return "\(scheme)://tips"
        case .shortcuts:
            return "\(scheme)://shortcuts"
        case .undo:
            return "\(scheme)://undo"
        case .desktop(let name):
            return "\(scheme)://desktop/\(encodeSegment(name))"
        case .nextDesktop:
            return "\(scheme)://desktop/next"
        case .previousDesktop:
            return "\(scheme)://desktop/prev"
        case .backAndForthDesktop:
            return "\(scheme)://desktop/back"
        case .sendWindow(let desktop):
            return "\(scheme)://send-window/\(encodeSegment(desktop))"
        case .layout(let cmd):
            return "\(scheme)://layout/\(cmd.rawValue)"
        case .setup(let target):
            return "\(scheme)://setup/\(encodeSegment(target))"
        case .restoreMacOSShortcuts:
            return "\(scheme)://macos-shortcuts/restore"
        }
    }

    // MARK: Internals

    private static let segmentAllowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))

    private static func encodeSegment(_ segment: String) -> String {
        segment.addingPercentEncoding(withAllowedCharacters: segmentAllowed) ?? segment
    }

    private static func decodePathSegments(_ encodedPath: String) -> [String]? {
        if encodedPath.isEmpty || encodedPath == "/" { return [] }
        guard encodedPath.hasPrefix("/") else { return nil }
        var trimmed = String(encodedPath.dropFirst())
        if trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.isEmpty { return [] }
        let rawParts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        var out: [String] = []
        for part in rawParts {
            guard !part.isEmpty, let decoded = String(part).removingPercentEncoding else { return nil }
            guard !decoded.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                return nil
            }
            out.append(decoded)
        }
        return out
    }

    private static func isValidDesktopName(_ name: String) -> Bool {
        guard name.count <= 64 else { return false }
        if case .success = DesktopConfig.validateName(name, existing: []) { return true }
        return false
    }

    private static func validatedSetupTarget(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120, !trimmed.contains("/") else { return nil }
        return trimmed
    }
}
