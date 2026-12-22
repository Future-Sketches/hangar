/// Plain-English explanation of an AeroSpace mode, including how to enter and leave it.
public struct ModeInfo: Equatable, Sendable {
    public let name: String
    public let title: String
    public let summary: String
    public let entryShortcut: String?
    public let exitHint: String?

    public init(name: String, title: String, summary: String, entryShortcut: String?, exitHint: String?) {
        self.name = name
        self.title = title
        self.summary = summary
        self.entryShortcut = entryShortcut
        self.exitHint = exitHint
    }
}

/// Builds plain-English mode descriptions using live bindings so entry shortcuts are never hard-coded.
public enum ModeDescriptions {
    public static func describe(mode: String, bindings: [ShortcutBinding]) -> ModeInfo {
        let entry: String?
        if mode == "main" {
            entry = nil
        } else {
            entry = bindings
                .first { $0.mode == "main" && entersMode($0.command, target: mode) }
                .map(\.displayKey)
        }
        return makeInfo(mode: mode, entryShortcut: entry)
    }

    public static func describe(mode: String, shortcuts: ShortcutIndex) -> ModeInfo {
        let entry = mode == "main" ? nil : shortcuts.bindingInMain(forCommand: "mode \(mode)")
        return makeInfo(mode: mode, entryShortcut: entry)
    }

    private static func makeInfo(mode: String, entryShortcut: String?) -> ModeInfo {
        let title = "\(mode.prefix(1).uppercased() + mode.dropFirst()) mode"
        switch mode {
        case "main":
            return ModeInfo(
                name: mode,
                title: title,
                summary: "Always active. Your everyday shortcuts for switching desktops, moving windows, and opening other modes.",
                entryShortcut: nil,
                exitHint: nil
            )
        case "split":
            return ModeInfo(
                name: mode,
                title: title,
                summary: "Temporary mode for splitting, joining, and rearranging windows.",
                entryShortcut: entryShortcut,
                exitHint: "Press Esc to return to Main"
            )
        case "service":
            return ModeInfo(
                name: mode,
                title: title,
                summary: "Temporary maintenance mode for reloading AeroSpace, resetting layouts, or closing other windows.",
                entryShortcut: entryShortcut,
                exitHint: "Press Esc to return to Main"
            )
        default:
            return ModeInfo(
                name: mode,
                title: title,
                summary: "Custom AeroSpace mode.",
                entryShortcut: entryShortcut,
                exitHint: "Press Esc to return to Main"
            )
        }
    }

    private static func entersMode(_ command: String, target: String) -> Bool {
        let parts = command.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.contains { part in
            let tokens = part.split(separator: " ").filter { !$0.hasPrefix("--") }.map(String.init)
            return tokens == ["mode", target]
        }
    }
}
