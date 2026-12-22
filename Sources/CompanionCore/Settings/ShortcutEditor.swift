import Foundation

/// An AeroSpace key binding combo (`ctrl-alt-cmd-1`, `left`, `alt-shift-slash`).
/// Unlike global `HotkeySpec`, AeroSpace bindings may have zero modifiers (used in sub-modes like `split`).
public struct BindingKey: Equatable, Hashable, Sendable {
    public let modifiers: Set<HotkeyModifier>
    public let key: String

    public init(modifiers: Set<HotkeyModifier>, key: String) {
        self.modifiers = modifiers
        self.key = Self.normalizeKey(key)
    }

    public init?(parsing text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard let rawKey = parts.last, !rawKey.isEmpty else { return nil }
        let lowerKey = rawKey.lowercased()
        guard HotkeyModifier(rawValue: lowerKey) == nil else { return nil }
        var mods = Set<HotkeyModifier>()
        for part in parts.dropLast() {
            guard let m = HotkeyModifier(rawValue: part.lowercased()) else { return nil }
            mods.insert(m)
        }
        self.init(modifiers: mods, key: rawKey)
    }

    /// Always canonical `ctrl-alt-cmd-shift-<key>` order (or `<key>` with no modifiers).
    public var text: String {
        let prefix = HotkeyModifier.allCases.filter(modifiers.contains).map(\.rawValue)
        return (prefix + [key]).joined(separator: "-")
    }

    /// Human-readable keycaps via `KeySymbols`.
    public var display: String { KeySymbols.render(text) }

    /// Whether this binding uses the exact same key combo as a global `HotkeySpec`.
    public func matches(hotkey: HotkeySpec) -> Bool {
        modifiers == hotkey.modifiers && key.lowercased() == hotkey.key.lowercased()
    }

    /// Converts a macOS ANSI virtual key code (from `NSEvent.keyCode`) + modifier flags into a `BindingKey`.
    /// Returns nil for modifier-only or unmapped keys.
    public static func from(keyCode: UInt16, modifiers: Set<HotkeyModifier>) -> BindingKey? {
        guard let name = keyCodeToName[keyCode] else { return nil }
        return BindingKey(modifiers: modifiers, key: name)
    }

    private static func normalizeKey(_ raw: String) -> String {
        switch raw.lowercased() {
        case "leftsquarebracket": return "leftSquareBracket"
        case "rightsquarebracket": return "rightSquareBracket"
        default: return raw.lowercased()
        }
    }

    private static let keyCodeToName: [UInt16: String] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v",
        11: "b", 12: "q", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "equal",
        25: "9", 26: "7", 27: "minus", 28: "8", 29: "0", 30: "rightSquareBracket",
        31: "o", 32: "u", 33: "leftSquareBracket", 34: "i", 35: "p", 36: "enter",
        37: "l", 38: "j", 39: "quote", 40: "k", 41: "semicolon", 42: "backslash",
        43: "comma", 44: "slash", 45: "n", 46: "m", 47: "period", 48: "tab",
        49: "space", 50: "backtick", 51: "backspace", 53: "esc",
        96: "f5", 97: "f6", 98: "f7", 99: "f3", 100: "f8", 101: "f9",
        103: "f11", 105: "f13", 106: "f16", 107: "f14", 109: "f10", 111: "f12", 113: "f15",
        118: "f4", 120: "f2", 122: "f1", 64: "f17", 79: "f18", 80: "f19", 90: "f20",
        82: "keypad0", 83: "keypad1", 84: "keypad2", 85: "keypad3", 86: "keypad4",
        87: "keypad5", 88: "keypad6", 89: "keypad7", 91: "keypad8", 92: "keypad9",
        123: "left", 124: "right", 125: "down", 126: "up",
    ]
}

/// Plain-language preview of one pending settings change, plus exact before/after TOML lines for disclosure.
public struct SettingChangePreview: Equatable, Sendable, Identifiable {
    public let id: String
    public let summary: String
    public let beforeLines: [String]
    public let afterLines: [String]

    public init(id: String, summary: String, beforeLines: [String], afterLines: [String]) {
        self.id = id
        self.summary = summary
        self.beforeLines = beforeLines
        self.afterLines = afterLines
    }
}

/// One parsed binding line from a `[mode.<mode>.binding]` table in `~/.aerospace.toml`.
public struct ShortcutBinding: Equatable, Sendable, Identifiable {
    public let id: String
    public let mode: String
    public let rawKey: String
    public let key: BindingKey?
    public let command: String
    public let rawValue: String
    public let label: String
    /// 0-based line range in the base text (usually single-line; spans multiple lines for multi-line arrays).
    public let lineRange: Range<Int>

    public var displayKey: String { key?.display ?? KeySymbols.render(rawKey) }

    /// Copy with a different bound key (for live clash checking while editing).
    public func withKey(_ newKey: BindingKey) -> ShortcutBinding {
        ShortcutBinding(
            id: id, mode: mode, rawKey: newKey.text, key: newKey,
            command: command, rawValue: rawValue, label: label, lineRange: lineRange
        )
    }
}

/// A clash detected for a candidate shortcut key.
public enum ShortcutClash: Equatable, Sendable {
    /// Another binding in the same AeroSpace mode already uses this key (blocks saving).
    case sameMode(mode: String, existingLabel: String, existingCommand: String)
    /// Another AeroSpace mode uses the exact same key combo (advisory).
    case otherMode(mode: String, existingLabel: String, existingCommand: String)
    /// Clashes with Hangar's global Command Palette or Overview hotkey (advisory).
    case appHotkey(surface: String, keyDisplay: String)

    public var isBlocking: Bool {
        if case .sameMode = self { return true }
        return false
    }

    public var message: String {
        switch self {
        case .sameMode(let mode, let label, _):
            return "Already used by “\(label)” in \(mode) mode."
        case .otherMode(let mode, let label, _):
            return "Also used by “\(label)” in \(mode) mode."
        case .appHotkey(let surface, let key):
            return "Clashes with Hangar’s \(surface) shortcut (\(key)). Hangar will pick another key if you save this."
        }
    }
}

public enum ShortcutEdit: Equatable, Sendable {
    case rebind(id: String, newKey: BindingKey)
    case remove(id: String)
    case add(mode: String, key: BindingKey, command: String)
}

public enum ShortcutEditError: Error, Equatable, Sendable {
    case bindingNotFound(String)
    case duplicateKey(mode: String, keyDisplay: String)

    public var message: String {
        switch self {
        case .bindingNotFound:
            return "That shortcut is no longer in your config. Reload settings and try again."
        case .duplicateKey(let mode, let key):
            return "\(key) is already assigned to another action in \(mode) mode."
        }
    }
}

/// Parses and performs targeted, comment-preserving edits on `[mode.<m>.binding]` tables.
public enum ShortcutConfig {
    /// Parses all `[mode.<name>.binding]` sections from the base TOML text.
    public static func parse(baseText: String) -> [ShortcutBinding] {
        let lines = TOMLLines.split(baseText)
        var out: [ShortcutBinding] = []
        var currentMode: String?
        var i = 0
        while i < lines.count {
            let trimmed = lines[i].content.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") {
                currentMode = modeName(fromHeader: trimmed)
                i += 1
                continue
            }
            guard let mode = currentMode else { i += 1; continue }
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            guard let kv = parseKeyValue(lines[i].content) else { i += 1; continue }

            var endLine = i + 1
            var valueText = kv.valuePart
            if startsUnclosedArray(valueText) {
                while endLine < lines.count && !isArrayClosed(valueText) {
                    valueText += "\n" + lines[endLine].content
                    endLine += 1
                }
            }
            let command = extractCommand(from: valueText)
            let binding = ShortcutBinding(
                id: "\(mode):\(i)",
                mode: mode,
                rawKey: kv.key,
                key: BindingKey(parsing: kv.key),
                command: command,
                rawValue: valueText,
                label: ActionLabels.label(forCommand: command),
                lineRange: i..<endLine
            )
            out.append(binding)
            i = endLine
        }
        return out
    }

    /// Distinct modes in order (`main` first if present, then the rest in config order).
    public static func modes(in bindings: [ShortcutBinding]) -> [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        for b in bindings where seen.insert(b.mode).inserted { ordered.append(b.mode) }
        if let idx = ordered.firstIndex(of: "main"), idx != 0 {
            ordered.remove(at: idx)
            ordered.insert("main", at: 0)
        }
        return ordered
    }

    /// Finds any clashes for `key` in `mode` against all bindings (except `excludingId`) and Hangar's own hotkeys.
    public static func clashes(
        for key: BindingKey,
        inMode mode: String,
        excludingId: String?,
        bindings: [ShortcutBinding],
        appHotkeys: [(surface: String, spec: HotkeySpec)] = []
    ) -> [ShortcutClash] {
        var out: [ShortcutClash] = []
        for b in bindings where b.id != excludingId {
            guard let existing = b.key, existing == key else { continue }
            if b.mode == mode {
                out.append(.sameMode(mode: b.mode, existingLabel: b.label, existingCommand: b.command))
            } else {
                out.append(.otherMode(mode: b.mode, existingLabel: b.label, existingCommand: b.command))
            }
        }
        for hk in appHotkeys where key.matches(hotkey: hk.spec) {
            out.append(.appHotkey(surface: hk.surface, keyDisplay: hk.spec.display))
        }
        return out
    }

    /// Applies targeted edits to `baseText`, preserving every unrelated line, comment, and line ending.
    public static func applying(_ edits: [ShortcutEdit], to baseText: String) -> Result<String, ShortcutEditError> {
        guard !edits.isEmpty else { return .success(baseText) }
        let existing = parse(baseText: baseText)
        let byId = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })

        // Compute effective key map per mode to catch duplicate keys in the same mode before touching text.
        var rebinds: [String: BindingKey] = [:]
        var removals = Set<String>()
        var additions: [(mode: String, key: BindingKey, command: String)] = []

        for edit in edits {
            switch edit {
            case .rebind(let id, let newKey):
                guard byId[id] != nil else { return .failure(.bindingNotFound(id)) }
                removals.remove(id)
                rebinds[id] = newKey
            case .remove(let id):
                guard byId[id] != nil else { return .failure(.bindingNotFound(id)) }
                rebinds.removeValue(forKey: id)
                removals.insert(id)
            case .add(let mode, let key, let command):
                additions.append((mode, key, command))
            }
        }

        // Check for duplicate keys in any mode touched by edits.
        var seenByMode: [String: Set<BindingKey>] = [:]
        for b in existing where !removals.contains(b.id) {
            guard let effectiveKey = rebinds[b.id] ?? b.key else { continue }
            if !seenByMode[b.mode, default: []].insert(effectiveKey).inserted {
                return .failure(.duplicateKey(mode: b.mode, keyDisplay: effectiveKey.display))
            }
        }
        for add in additions {
            if !seenByMode[add.mode, default: []].insert(add.key).inserted {
                return .failure(.duplicateKey(mode: add.mode, keyDisplay: add.key.display))
            }
        }

        // Perform line-level edits.
        var lines = TOMLLines.split(baseText)
        let eol = ConfigDocument.eol(of: baseText)

        // 1. Apply rebinds in-place (preserving leading whitespace, '=', RHS value, and inline comments).
        for (id, newKey) in rebinds {
            guard let binding = byId[id] else { continue }
            let idx = binding.lineRange.lowerBound
            lines[idx].content = replaceKeyToken(in: lines[idx].content, with: newKey.text)
        }

        // 2. Collect line indices to delete, removing in descending order so indices stay valid.
        var deleteIndices = Set<Int>()
        for id in removals {
            guard let binding = byId[id] else { continue }
            for idx in binding.lineRange { deleteIndices.insert(idx) }
        }
        for idx in deleteIndices.sorted(by: >) {
            lines.remove(at: idx)
        }

        // 3. Apply additions into their target `[mode.<m>.binding]` section (or append a new section).
        for add in additions {
            let formatted = "\(add.key.text) = \(tomlString(add.command))"
            if let insertAt = insertionIndex(forMode: add.mode, in: lines) {
                if insertAt > 0 && lines[insertAt - 1].term.isEmpty {
                    lines[insertAt - 1].term = eol
                }
                lines.insert((formatted, eol), at: insertAt)
            } else {
                if let last = lines.last, last.term.isEmpty { lines[lines.count - 1].term = eol }
                if let last = lines.last, !last.content.trimmingCharacters(in: .whitespaces).isEmpty {
                    lines.append(("", eol))
                }
                lines.append(("[mode.\(add.mode).binding]", eol))
                lines.append((formatted, eol))
            }
        }

        return .success(TOMLLines.join(lines))
    }

    /// Plain-language preview and exact line diff for each edit.
    public static func preview(
        edits: [ShortcutEdit],
        bindings: [ShortcutBinding],
        baseText: String
    ) -> [SettingChangePreview] {
        let byId = Dictionary(uniqueKeysWithValues: bindings.map { ($0.id, $0) })
        let lines = TOMLLines.split(baseText)
        var out: [SettingChangePreview] = []
        for (idx, edit) in edits.enumerated() {
            switch edit {
            case .rebind(let id, let newKey):
                guard let b = byId[id] else { continue }
                let oldLine = lines[b.lineRange.lowerBound].content
                let newLine = replaceKeyToken(in: oldLine, with: newKey.text)
                let modeSuffix = b.mode == "main" ? "" : " (in \(b.mode) mode)"
                out.append(SettingChangePreview(
                    id: "rebind:\(id)",
                    summary: "\(b.label): \(b.displayKey) → \(newKey.display)\(modeSuffix)",
                    beforeLines: [oldLine],
                    afterLines: [newLine]
                ))
            case .remove(let id):
                guard let b = byId[id] else { continue }
                let oldLines = b.lineRange.map { lines[$0].content }
                let modeSuffix = b.mode == "main" ? "" : " (in \(b.mode) mode)"
                out.append(SettingChangePreview(
                    id: "remove:\(id)",
                    summary: "Remove shortcut \(b.displayKey) for \(b.label)\(modeSuffix)",
                    beforeLines: oldLines,
                    afterLines: []
                ))
            case .add(let mode, let key, let command):
                let label = ActionLabels.label(forCommand: command)
                let modeSuffix = mode == "main" ? "" : " (in \(mode) mode)"
                out.append(SettingChangePreview(
                    id: "add:\(idx):\(mode):\(key.text)",
                    summary: "Assign \(key.display) to \(label)\(modeSuffix)",
                    beforeLines: [],
                    afterLines: ["\(key.text) = \(tomlString(command))"]
                ))
            }
        }
        return out
    }

    // MARK: Internals

    private static func modeName(fromHeader trimmed: String) -> String? {
        guard let m = trimmed.wholeMatch(of: /\[\s*mode\.([A-Za-z0-9_-]+)\.binding\s*\]\s*(?:#.*)?/) else { return nil }
        return String(m.1)
    }

    private struct KeyValue {
        let key: String
        let valuePart: String
    }

    private static func parseKeyValue(_ line: String) -> KeyValue? {
        guard let eqIdx = findAssignmentIndex(in: line) else { return nil }
        let lhs = line[..<eqIdx].trimmingCharacters(in: .whitespaces)
        guard !lhs.isEmpty else { return nil }
        let key = unquoteTOMLKey(lhs)
        guard !key.isEmpty else { return nil }
        let rhs = String(line[line.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
        return KeyValue(key: key, valuePart: rhs)
    }

    private static func findAssignmentIndex(in line: String) -> String.Index? {
        var inSingle = false
        var inDouble = false
        var escaped = false
        for i in line.indices {
            let ch = line[i]
            if escaped { escaped = false; continue }
            if inDouble {
                if ch == "\\" { escaped = true }
                else if ch == "\"" { inDouble = false }
                continue
            }
            if inSingle {
                if ch == "'" { inSingle = false }
                continue
            }
            if ch == "#" { return nil }
            if ch == "'" { inSingle = true }
            else if ch == "\"" { inDouble = true }
            else if ch == "=" { return i }
        }
        return nil
    }

    private static func unquoteTOMLKey(_ raw: String) -> String {
        if raw.count >= 2 && ((raw.hasPrefix("'") && raw.hasSuffix("'")) || (raw.hasPrefix("\"") && raw.hasSuffix("\""))) {
            return String(raw.dropFirst().dropLast())
        }
        return raw
    }

    private static func replaceKeyToken(in line: String, with newKey: String) -> String {
        guard let eqIdx = findAssignmentIndex(in: line) else { return line }
        let lhs = line[..<eqIdx]
        let leadingWS = lhs.prefix(while: { $0 == " " || $0 == "\t" })
        let trailingWS = lhs.reversed().prefix(while: { $0 == " " || $0 == "\t" }).reversed()
        return String(leadingWS) + newKey + String(trailingWS) + String(line[eqIdx...])
    }

    private static func startsUnclosedArray(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("[") && !isArrayClosed(trimmed)
    }

    private static func isArrayClosed(_ value: String) -> Bool {
        var depth = 0
        var inSingle = false
        var inDouble = false
        var escaped = false
        var inComment = false
        for ch in value {
            if inComment {
                if ch == "\n" { inComment = false }
                continue
            }
            if escaped { escaped = false; continue }
            if inDouble {
                if ch == "\\" { escaped = true }
                else if ch == "\"" { inDouble = false }
                continue
            }
            if inSingle {
                if ch == "'" { inSingle = false }
                continue
            }
            if ch == "#" { inComment = true; continue }
            if ch == "'" { inSingle = true }
            else if ch == "\"" { inDouble = true }
            else if ch == "[" { depth += 1 }
            else if ch == "]" { depth -= 1; if depth <= 0 { return true } }
        }
        return false
    }

    /// Extracts the normalized command text (`'workspace 1'` → `"workspace 1"`, `['a', 'b']` → `"a; b"`).
    private static func extractCommand(from value: String) -> String {
        let strings = extractTOMLStrings(from: value)
        if !strings.isEmpty { return strings.joined(separator: "; ") }
        return stripInlineComment(value).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extractTOMLStrings(from value: String) -> [String] {
        var out: [String] = []
        var i = value.startIndex
        while i < value.endIndex {
            let ch = value[i]
            if ch == "#" {
                while i < value.endIndex && value[i] != "\n" { i = value.index(after: i) }
                continue
            }
            if ch == "'" {
                i = value.index(after: i)
                var buf = ""
                while i < value.endIndex && value[i] != "'" {
                    buf.append(value[i])
                    i = value.index(after: i)
                }
                if i < value.endIndex { i = value.index(after: i) }
                out.append(buf)
                continue
            }
            if ch == "\"" {
                i = value.index(after: i)
                var buf = ""
                var escaped = false
                while i < value.endIndex {
                    let c = value[i]
                    i = value.index(after: i)
                    if escaped {
                        switch c {
                        case "n": buf.append("\n")
                        case "t": buf.append("\t")
                        case "\"": buf.append("\"")
                        case "\\": buf.append("\\")
                        default: buf.append(c)
                        }
                        escaped = false
                    } else if c == "\\" {
                        escaped = true
                    } else if c == "\"" {
                        break
                    } else {
                        buf.append(c)
                    }
                }
                out.append(buf)
                continue
            }
            i = value.index(after: i)
        }
        return out
    }

    static func stripInlineComment(_ value: String) -> String {
        var inSingle = false
        var inDouble = false
        var escaped = false
        for i in value.indices {
            let ch = value[i]
            if escaped { escaped = false; continue }
            if inDouble {
                if ch == "\\" { escaped = true }
                else if ch == "\"" { inDouble = false }
                continue
            }
            if inSingle {
                if ch == "'" { inSingle = false }
                continue
            }
            if ch == "#" { return String(value[..<i]) }
            if ch == "'" { inSingle = true }
            else if ch == "\"" { inDouble = true }
        }
        return value
    }

    static func tomlString(_ s: String) -> String {
        if !s.contains("'") && !s.contains("\n") && !s.contains("\r") {
            return "'\(s)'"
        }
        let escaped = s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }

    private static func insertionIndex(forMode mode: String, in lines: [(content: String, term: String)]) -> Int? {
        guard let headerIdx = lines.firstIndex(where: { modeName(fromHeader: $0.content.trimmingCharacters(in: .whitespaces)) == mode }) else {
            return nil
        }
        var end = headerIdx + 1
        while end < lines.count && !lines[end].content.trimmingCharacters(in: .whitespaces).hasPrefix("[") {
            end += 1
        }
        // Walk back past trailing blank lines and comments that describe the next section.
        var at = end
        while at > headerIdx + 1 {
            let t = lines[at - 1].content.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") { at -= 1 } else { break }
        }
        return at
    }
}

/// Shared line-splitting helper that preserves exact per-line terminators (`\n`, `\r\n`, or `""`).
enum TOMLLines {
    static func split(_ text: String) -> [(content: String, term: String)] {
        var out: [(String, String)] = []
        let bytes = Array(text.utf8)
        var from = 0
        for i in bytes.indices where bytes[i] == 0x0A {
            let crlf = i > from && bytes[i - 1] == 0x0D
            out.append((String(decoding: bytes[from..<(crlf ? i - 1 : i)], as: UTF8.self), crlf ? "\r\n" : "\n"))
            from = i + 1
        }
        if from < bytes.count {
            out.append((String(decoding: bytes[from...], as: UTF8.self), ""))
        }
        return out
    }

    static func join(_ lines: [(content: String, term: String)]) -> String {
        lines.map { $0.content + $0.term }.joined()
    }
}

/// Groups AeroSpace shortcuts into scannable task sections in Settings → Shortcuts.
public enum ShortcutCategory: String, CaseIterable, Identifiable, Sendable {
    case desktops = "Desktops"
    case moveWindows = "Move Windows"
    case focus = "Focus"
    case layoutAndSplits = "Layout & Splits"
    case modes = "Modes"
    case other = "Other"

    public var id: String { rawValue }

    public static func classify(command: String) -> ShortcutCategory {
        let parts = command.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let kept = parts.count > 1 ? parts.filter { $0 != "mode main" } : parts
        guard let first = kept.first, let cmd = first.split(separator: " ").first.map(String.init) else {
            return .other
        }
        switch cmd {
        case "workspace", "workspace-back-and-forth", "move-workspace-to-monitor":
            return .desktops
        case "move", "move-node-to-workspace", "move-node-to-monitor":
            return .moveWindows
        case "focus", "focus-monitor":
            return .focus
        case "layout", "join-with", "balance-sizes", "flatten-workspace-tree", "fullscreen", "resize":
            return .layoutAndSplits
        case "mode":
            return .modes
        default:
            return .other
        }
    }

    public static func grouped(_ bindings: [ShortcutBinding]) -> [(category: ShortcutCategory, bindings: [ShortcutBinding])] {
        let byCategory = Dictionary(grouping: bindings) { classify(command: $0.command) }
        return allCases.compactMap { cat in
            guard let items = byCategory[cat], !items.isEmpty else { return nil }
            return (cat, items)
        }
    }
}

/// Result of validating a candidate global Hangar shortcut (Command Palette or Overview).
public enum AppHotkeyValidation: Equatable, Sendable {
    case valid
    case needsModifier
    case unsupportedKey
    case clashesWithAeroSpace(mode: String, label: String)
    case clashesWithOtherSurface(surface: String)

    public var isValid: Bool { self == .valid }

    public var message: String? {
        switch self {
        case .valid:
            return nil
        case .needsModifier:
            return "Global shortcuts need at least one modifier key (⌃, ⌥, ⇧, or ⌘)."
        case .unsupportedKey:
            return "That key can’t be registered as a global shortcut."
        case .clashesWithAeroSpace(let mode, let label):
            return "Already used by “\(label)” in \(mode) mode."
        case .clashesWithOtherSurface(let surface):
            return "Already used by Hangar’s \(surface) shortcut."
        }
    }
}

/// Validates Hangar's own global hotkeys against all AeroSpace modes and against each other.
public enum AppHotkeyValidator {
    public static func validate(
        _ key: BindingKey,
        bindings: [ShortcutBinding],
        otherSurface: (name: String, spec: HotkeySpec)?
    ) -> AppHotkeyValidation {
        validate(key, bindings: bindings, otherHotkeys: otherSurface.map { [$0] } ?? [])
    }

    public static func validate(
        _ key: BindingKey,
        bindings: [ShortcutBinding],
        otherHotkeys: [(name: String, spec: HotkeySpec)]
    ) -> AppHotkeyValidation {
        guard !key.modifiers.isEmpty else { return .needsModifier }
        let spec = HotkeySpec(modifiers: key.modifiers, key: key.key)
        guard spec.keyCode != nil else { return .unsupportedKey }
        for other in otherHotkeys where key.matches(hotkey: other.spec) {
            return .clashesWithOtherSurface(surface: other.name)
        }
        if let match = bindings.first(where: { $0.key == key }) {
            return .clashesWithAeroSpace(mode: match.mode, label: match.label)
        }
        return .valid
    }
}
