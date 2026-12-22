import Foundation

public enum HotkeyModifier: String, CaseIterable, Sendable, Hashable {
    case ctrl, alt, cmd, shift
}

/// A key combo written the way AeroSpace writes bindings («ctrl-alt-cmd-p»).
public struct HotkeySpec: Equatable, Hashable, Sendable {
    public let modifiers: Set<HotkeyModifier>
    public let key: String

    public init(modifiers: Set<HotkeyModifier>, key: String) {
        self.modifiers = modifiers
        self.key = key
    }

    /// Nil unless there is at least one modifier and a key. The key word is not checked here: a binding
    /// we only need to compare against may use keys we can't register.
    public init?(parsing text: String) {
        let parts = text.lowercased().split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, let key = parts.last, !key.isEmpty, HotkeyModifier(rawValue: key) == nil else { return nil }
        var mods = Set<HotkeyModifier>()
        for p in parts.dropLast() {
            guard let m = HotkeyModifier(rawValue: p) else { return nil }
            mods.insert(m)
        }
        self.init(modifiers: mods, key: key)
    }

    /// Always ctrl-alt-cmd-shift order.
    public var text: String {
        (HotkeyModifier.allCases.filter(modifiers.contains).map(\.rawValue) + [key]).joined(separator: "-")
    }

    public var display: String { KeySymbols.render(text) }

    /// macOS virtual key code (ANSI layout), for the keys we can register.
    public var keyCode: UInt32? { Self.codes[key] }

    private static let codes: [String: UInt32] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "equal": 24,
        "9": 25, "7": 26, "minus": 27, "8": 28, "0": 29, "rightSquareBracket": 30, "rightsquarebracket": 30,
        "o": 31, "u": 32, "leftSquareBracket": 33, "leftsquarebracket": 33, "i": 34, "p": 35, "enter": 36,
        "l": 37, "j": 38, "quote": 39, "k": 40, "semicolon": 41, "backslash": 42, "comma": 43, "slash": 44,
        "n": 45, "m": 46, "period": 47, "tab": 48, "space": 49, "backtick": 50, "backspace": 51, "esc": 53,
        "f5": 96, "f6": 97, "f7": 98, "f3": 99, "f8": 100, "f9": 101, "f11": 103, "f10": 109, "f12": 111,
        "f4": 118, "f2": 120, "f1": 122,
        "left": 123, "right": 124, "down": 125, "up": 126,
    ]
}

public enum HotkeyChooser {
    /// Tried in this order for the command palette. None of them is a macOS system shortcut.
    public static let candidates: [HotkeySpec] = ["ctrl-alt-cmd-p", "ctrl-alt-cmd-space", "ctrl-alt-cmd-k", "ctrl-alt-cmd-o"]
        .compactMap { HotkeySpec(parsing: $0) }

    /// Tried in this order for the overview. None of them is a macOS system shortcut.
    public static let overviewCandidates: [HotkeySpec] = ["ctrl-alt-cmd-o", "ctrl-alt-cmd-g", "ctrl-alt-cmd-space", "ctrl-alt-cmd-e"]
        .compactMap { HotkeySpec(parsing: $0) }

    /// The user's own choice when it is free and registrable, else the first candidate no binding uses.
    /// `taken` is every binding key of every mode (plus any key already claimed by another surface).
    public static func choose(
        preferred: HotkeySpec?,
        taken: [String],
        candidates: [HotkeySpec] = Self.candidates
    ) -> (spec: HotkeySpec, usedPreferred: Bool)? {
        let used = Set(taken.compactMap { HotkeySpec(parsing: $0) })
        if let p = preferred, p.keyCode != nil, !used.contains(p) { return (p, true) }
        guard let first = candidates.first(where: { !used.contains($0) }) else { return nil }
        return (first, false)
    }
}
