/// «alt-shift-left» → «⌥⇧←».
public enum KeySymbols {
    private static let names: [String: String] = [
        "left": "←", "right": "→", "up": "↑", "down": "↓",
        "slash": "/", "comma": ",", "period": ".", "esc": "esc", "enter": "↩", "space": "space",
        "tab": "⇥", "backspace": "⌫", "minus": "-", "equal": "=", "semicolon": ";", "quote": "'",
        "backtick": "`", "backslash": "\\", "leftSquareBracket": "[", "rightSquareBracket": "]",
    ]

    public static func render(_ binding: String) -> String {
        let parts = binding.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        // A literal "-" key arrives as the trailing empty piece, e.g. "alt--"; AeroSpace spells it `minus`.
        guard let key = parts.last, !key.isEmpty else { return binding }
        let mods = Set(parts.dropLast())
        let symbol = names[key] ?? (key.count <= 3 && key.first == "f" && Int(key.dropFirst()) != nil ? key.uppercased()
                                    : key.count == 1 ? key.uppercased() : key)
        if mods.isSuperset(of: ["cmd", "ctrl", "alt", "shift"]) { return "Hyper \(symbol)" }
        var prefix = ""
        for (name, sym) in [("ctrl", "⌃"), ("alt", "⌥"), ("shift", "⇧"), ("cmd", "⌘")] where mods.contains(name) { prefix += sym }
        return prefix + symbol
    }
}

/// Finds the keys behind a command, for tooltips.
public struct ShortcutIndex: Sendable {
    private let modes: [String: [String: String]]

    public init(modes: [String: [String: String]]) { self.modes = modes }

    /// «⌥H», or «Hyper S, then ←» when it lives in a sub-mode. Nil when nothing is bound.
    public func shortcut(forCommand command: String) -> String? {
        if let k = binding(in: "main", for: command) { return KeySymbols.render(k) }
        for mode in modes.keys.sorted() where mode != "main" {
            guard let k = binding(in: mode, for: command) else { continue }
            let rendered = KeySymbols.render(k)
            if let entry = binding(in: "main", for: "mode \(mode)") {
                return "\(KeySymbols.render(entry)), then \(rendered)"
            }
            return "\(rendered) (in \(mode) mode)"
        }
        return nil
    }

    /// Modes present in this index (`main` first if present, then the rest alphabetically).
    public var modeNames: [String] {
        var names = modes.keys.sorted()
        if let idx = names.firstIndex(of: "main"), idx != 0 {
            names.remove(at: idx)
            names.insert("main", at: 0)
        }
        return names
    }

    /// Rendered key bound in `main` mode for `command`, or nil when `main` doesn't bind it.
    public func bindingInMain(forCommand command: String) -> String? {
        binding(in: "main", for: command).map(KeySymbols.render)
    }

    private func binding(in mode: String, for command: String) -> String? {
        let wanted = Self.plain(command)
        return modes[mode]?.filter { Self.plain(first(of: $0.value)) == wanted }.keys.sorted().first
    }

    /// Flags (`--focus-follows-window`) don't change what a key is for.
    private static func plain(_ command: String) -> String {
        command.split(separator: " ").filter { !$0.hasPrefix("--") }.joined(separator: " ")
    }

    private func first(of text: String) -> String {
        (text.split(separator: ";").first.map(String.init) ?? text).trimmingCharacters(in: .whitespaces)
    }
}

public struct KeyGuideRow: Equatable, Sendable {
    public let keys: [String]
    public let label: String
}

public enum KeyGuide {
    /// One row per label; keys that do the same thing share a row («esc ↩ → Close»).
    /// Arrows first, then the rest A–Z, «Close» last.
    public static func rows(bindings: [String: String]) -> [KeyGuideRow] {
        var byLabel: [String: [String]] = [:]
        for key in bindings.keys.sorted(by: { rank($0) < rank($1) }) {
            byLabel[ActionLabels.label(forCommand: bindings[key] ?? ""), default: []].append(key)
        }
        return byLabel
            .sorted { rank($0.value[0]) < rank($1.value[0]) }
            .map { KeyGuideRow(keys: $0.value.map(KeySymbols.render), label: $0.key) }
    }

    private static let arrows = ["left", "down", "up", "right"]
    private static func rank(_ k: String) -> String {
        if let i = arrows.firstIndex(of: k) { return "0\(i)" }
        if k == "esc" { return "91" }
        if k == "enter" { return "92" }
        return "5" + k
    }
}

/// Words for the quiet toasts.
public struct ToastCopy: Equatable, Sendable {
    public let text: String
    /// Set when the toast should offer «Save as new setup» for these screens.
    public let saveFingerprint: ScreenFingerprint?

    public static func make(for notice: SwitchNotice) -> ToastCopy? {
        switch notice {
        case .switched(let name): return ToastCopy(text: "Switched to \(name)", saveFingerprint: nil)
        case .usingClosest(let setup, let newName, let fp):
            return ToastCopy(text: "New setup: \(newName) · using \(setup)", saveFingerprint: fp)
        case .importedHandEdit: return ToastCopy(text: "Picked up your edit", saveFingerprint: nil)
        case .firstRunImported(let name):
            return ToastCopy(text: "Saved your current layout as \(name)", saveFingerprint: nil)
        case .rejected(let reason): return ToastCopy(text: failure("save", reason), saveFingerprint: nil)
        case .readOnly(let v):
            return ToastCopy(text: "AeroSpace \(v) is newer than this app knows. Nothing was changed.", saveFingerprint: nil)
        case .movedTables(let name): return ToastCopy(text: "Moved your tables into \(name)", saveFingerprint: nil)
        case .notConfirmed(let name):
            return ToastCopy(text: "Saved \(name), but AeroSpace didn't confirm it loaded. Reload its config to be sure.", saveFingerprint: nil)
        case .notResponding: return ToastCopy(text: notRespondingText, saveFingerprint: nil)
        case .none: return nil
        }
    }

    public static let notRespondingText = "AeroSpace isn't responding, so nothing was changed. This clears by itself when it answers again."

    public static func undo(_ result: UndoResult) -> String {
        switch result {
        case .write(let outcome): return undo(outcome)
        case .readOnly(let v): return "AeroSpace \(v) is newer than this app knows. Nothing was changed."
        case .notResponding: return notRespondingText
        case .editedSince:
            return "You edited the config since the app's last change, so Undo left it alone. Older versions are in the backups folder."
        }
    }

    public static func undo(_ outcome: WriteOutcome) -> String {
        switch outcome {
        case .applied: return "Undid the last change"
        case .unchanged: return "Nothing to undo"
        case .rejected(let reason): return failure("undo", reason)
        case .changedOnDisk: return "The config changed while undoing. Nothing was changed."
        case .aeroSpaceUnavailable: return "AeroSpace isn't running. Nothing was changed."
        case .notResponding: return notRespondingText
        case .appliedNotConfirmed: return "Undid the last change, but AeroSpace didn't confirm it loaded. Reload its config to be sure."
        }
    }

    public static func baseEdit(_ result: BaseEditResult, saved: String) -> String {
        switch result {
        case .applied: return saved
        case .unchanged: return "Nothing to save"
        case .notConfirmed: return "\(saved), but AeroSpace didn't confirm it loaded. Reload its config to be sure."
        case .rejected(let reason): return failure("save", reason)
        case .readOnly(let v): return "AeroSpace \(v) is newer than this app knows. Nothing was changed."
        case .notResponding: return notRespondingText
        }
    }

    private static func failure(_ verb: String, _ reason: String) -> String {
        let r = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        if r.hasSuffix("Nothing was changed.") { return r }
        return "Couldn't \(verb): \(r). Nothing changed."
    }
}
