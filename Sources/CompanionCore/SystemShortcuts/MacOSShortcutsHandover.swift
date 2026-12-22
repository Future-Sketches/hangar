import Foundation

/// Pure translator from macOS `AppleSymbolicHotKeys` parameters (`[charCode, virtualKeyCode, modifierFlags]`)
/// into AeroSpace key notation (`ctrl-left`, `ctrl-right`, `ctrl-1`, etc.).
public enum SymbolicHotKeyTranslator {
    /// Standard user modifier bits: Shift (0x020000) | Control (0x040000) | Option (0x080000) | Command (0x100000).
    /// Non-modifier system bits such as Fn (0x800000) and NumericPad (0x200000) on arrow/function keys are masked off.
    public static let modifierMask: Int = 0x1E0000

    public static func bindingKey(keyCode: Int, modifierFlags: Int) -> BindingKey? {
        guard keyCode >= 0 && keyCode < 65_535 && keyCode <= Int(UInt16.max) else { return nil }
        let masked = modifierFlags & modifierMask
        var mods = Set<HotkeyModifier>()
        if (masked & 0x020000) != 0 { mods.insert(.shift) }
        if (masked & 0x040000) != 0 { mods.insert(.ctrl) }
        if (masked & 0x080000) != 0 { mods.insert(.alt) }
        if (masked & 0x100000) != 0 { mods.insert(.cmd) }
        return BindingKey.from(keyCode: UInt16(keyCode), modifiers: mods)
    }

    public static func bindingKey(fromParameters parameters: [Int]) -> BindingKey? {
        guard parameters.count >= 3 else { return nil }
        return bindingKey(keyCode: parameters[1], modifierFlags: parameters[2])
    }

    public static func aeroSpaceKey(keyCode: Int, modifierFlags: Int) -> String? {
        bindingKey(keyCode: keyCode, modifierFlags: modifierFlags)?.text
    }

    public static func aeroSpaceKey(fromParameters parameters: [Int]) -> String? {
        bindingKey(fromParameters: parameters)?.text
    }
}

/// One AeroSpace binding that Hangar added during a macOS shortcut handover, persisted inside
/// `MacOSShortcutsBackup` so Restore can remove it cleanly (and detect post-handover user edits).
public struct MacOSAddedAeroSpaceBinding: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(mode):\(key)" }
    public let mode: String
    /// Canonical AeroSpace key notation (`BindingKey.text`, e.g. `"ctrl-left"`).
    public let key: String
    /// Exact AeroSpace command Hangar wrote (e.g. `"workspace --wrap-around prev"`).
    public let command: String
    /// Symbolic hotkey IDs that produced this binding (e.g. `[79, 80]` or `[118]`).
    public let sourceHotkeyIds: [Int]

    public init(mode: String = "main", key: String, command: String, sourceHotkeyIds: [Int]) {
        self.mode = mode
        self.key = key
        self.command = command
        self.sourceHotkeyIds = sourceHotkeyIds
    }

    public var keyDisplay: String { KeySymbols.render(key) }
    public var label: String { ActionLabels.label(forCommand: command) }
}

/// One AeroSpace binding planned to be added to `[mode.main.binding]`.
public struct MacOSHandoverPlannedBinding: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(mode):\(key.text)" }
    public let mode: String
    public let key: BindingKey
    public let command: String
    public let sourceHotkeyIds: [Int]
    public let sourceName: String
    /// Plain-English description of what pressing this key will do after the handover.
    public let afterEffect: String

    public init(
        mode: String = "main",
        key: BindingKey,
        command: String,
        sourceHotkeyIds: [Int],
        sourceName: String,
        afterEffect: String
    ) {
        self.mode = mode
        self.key = key
        self.command = command
        self.sourceHotkeyIds = sourceHotkeyIds
        self.sourceName = sourceName
        self.afterEffect = afterEffect
    }

    public var keyDisplay: String { key.display }

    public var tomlLine: String {
        "\(key.text) = \(ShortcutConfig.tomlString(command))"
    }

    public var backupRecord: MacOSAddedAeroSpaceBinding {
        MacOSAddedAeroSpaceBinding(
            mode: mode,
            key: key.text,
            command: command,
            sourceHotkeyIds: sourceHotkeyIds
        )
    }
}

public enum MacOSHandoverSkipReason: Equatable, Hashable, Sendable {
    case existingDifferentBinding(existingCommand: String, existingLabel: String)
    case workspaceNotConfigured(desktopNumber: Int)
    case noAeroSpaceEquivalent
    case unmappedKey
    case duplicateInPlan(existingCommand: String)
}

/// One disabled macOS shortcut for which Hangar will NOT add an AeroSpace binding (and why).
public struct MacOSHandoverSkippedBinding: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(hotkeyId):\(key?.text ?? "none")" }
    public let hotkeyId: Int
    public let sourceName: String
    public let key: BindingKey?
    public let desiredCommand: String?
    public let reason: MacOSHandoverSkipReason
    public let detail: String
    public let afterEffect: String

    public init(
        hotkeyId: Int,
        sourceName: String,
        key: BindingKey?,
        desiredCommand: String?,
        reason: MacOSHandoverSkipReason,
        detail: String,
        afterEffect: String
    ) {
        self.hotkeyId = hotkeyId
        self.sourceName = sourceName
        self.key = key
        self.desiredCommand = desiredCommand
        self.reason = reason
        self.detail = detail
        self.afterEffect = afterEffect
    }

    public var keyDisplay: String { key?.display ?? "Unassigned" }
}

/// One key that already has the exact desired AeroSpace binding in `[mode.main.binding]`.
public struct MacOSHandoverAlreadyBound: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(hotkeyId):\(key.text)" }
    public let hotkeyId: Int
    public let sourceName: String
    public let key: BindingKey
    public let command: String
    public let afterEffect: String

    public init(
        hotkeyId: Int,
        sourceName: String,
        key: BindingKey,
        command: String,
        afterEffect: String
    ) {
        self.hotkeyId = hotkeyId
        self.sourceName = sourceName
        self.key = key
        self.command = command
        self.afterEffect = afterEffect
    }

    public var keyDisplay: String { key.display }
}

/// One Hangar-added AeroSpace binding that is unchanged in `[mode.main.binding]` and safe to remove on Restore.
public struct MacOSRestorePlannedBinding: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(mode):\(key)" }
    public let mode: String
    public let key: String
    public let keyDisplay: String
    public let command: String
    public let label: String
    public let bindingId: String

    public init(
        mode: String,
        key: String,
        keyDisplay: String,
        command: String,
        label: String,
        bindingId: String
    ) {
        self.mode = mode
        self.key = key
        self.keyDisplay = keyDisplay
        self.command = command
        self.label = label
        self.bindingId = bindingId
    }
}

/// One Hangar-added AeroSpace binding that the user edited or removed since handover (never overwritten on Restore).
public struct MacOSRestoreHandEditedBinding: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(mode):\(key)" }
    public let mode: String
    public let key: String
    public let keyDisplay: String
    public let originalCommand: String
    public let detail: String

    public init(
        mode: String,
        key: String,
        keyDisplay: String,
        originalCommand: String,
        detail: String
    ) {
        self.mode = mode
        self.key = key
        self.keyDisplay = keyDisplay
        self.originalCommand = originalCommand
        self.detail = detail
    }
}

/// Pure planning & restore classification for AeroSpace bindings paired with a macOS shortcut handover.
public enum MacOSHandoverPlanner {
    public struct Candidate: Equatable, Sendable {
        public let definition: MacOSShortcutDefinition
        public let key: BindingKey?

        public init(definition: MacOSShortcutDefinition, key: BindingKey?) {
            self.definition = definition
            self.key = key
        }
    }

    public struct BindingPlan: Equatable, Sendable {
        public let bindingsToAdd: [MacOSHandoverPlannedBinding]
        public let skippedBindings: [MacOSHandoverSkippedBinding]
        public let alreadyBound: [MacOSHandoverAlreadyBound]

        public init(
            bindingsToAdd: [MacOSHandoverPlannedBinding] = [],
            skippedBindings: [MacOSHandoverSkippedBinding] = [],
            alreadyBound: [MacOSHandoverAlreadyBound] = []
        ) {
            self.bindingsToAdd = bindingsToAdd
            self.skippedBindings = skippedBindings
            self.alreadyBound = alreadyBound
        }
    }

    public static let prevWorkspaceCommand = "workspace --wrap-around prev"
    public static let nextWorkspaceCommand = "workspace --wrap-around next"

    /// Maps a slow-animation macOS symbolic hotkey ID to its primary shortcut ID.
    public static func primaryHotkeyId(forSlowVariant id: Int) -> Int? {
        switch id {
        case 80: 79
        case 82: 81
        case 34: 32
        case 35: 33
        case 37: 36
        default: nil
        }
    }

    /// Collects workspace names configured in `persistent-workspaces`, referenced in bindings or
    /// `[workspace-to-monitor-force-assignment]`, or currently live in AeroSpace.
    public static func knownWorkspaces(
        baseText: String,
        managedText: String? = nil,
        liveWorkspaceNames: [String] = []
    ) -> Set<String> {
        var names = Set(DesktopConfig.parsePersistentWorkspaces(in: baseText))
        for live in liveWorkspaceNames where isValidWorkspaceName(live) {
            names.insert(live)
        }
        for binding in ShortcutConfig.parse(baseText: baseText) {
            for ws in workspaceNamesReferenced(inCommand: binding.command) {
                names.insert(ws)
            }
        }
        for ws in forceAssignmentKeys(in: baseText) {
            names.insert(ws)
        }
        if let managedText {
            for ws in forceAssignmentKeys(in: managedText) {
                names.insert(ws)
            }
        }
        return names
    }

    /// Plans AeroSpace `[mode.main.binding]` additions for the given macOS shortcut candidates.
    /// Never overwrites an existing main-mode binding with a different command.
    public static func planBindings(
        candidates: [Candidate],
        existingBindings: [ShortcutBinding],
        knownWorkspaces: Set<String>
    ) -> BindingPlan {
        let presentIds = Set(candidates.map(\.definition.id))
        var pairedSlowIds: [Int: [Int]] = [:]
        for c in candidates {
            if let primary = primaryHotkeyId(forSlowVariant: c.definition.id), presentIds.contains(primary) {
                pairedSlowIds[primary, default: []].append(c.definition.id)
            }
        }

        var existingMainByKey: [BindingKey: ShortcutBinding] = [:]
        for b in existingBindings where b.mode == "main" {
            if let k = b.key, existingMainByKey[k] == nil {
                existingMainByKey[k] = b
            }
        }

        var bindingsToAdd: [MacOSHandoverPlannedBinding] = []
        var skippedBindings: [MacOSHandoverSkippedBinding] = []
        var alreadyBound: [MacOSHandoverAlreadyBound] = []
        var plannedIndexByKey: [BindingKey: Int] = [:]

        for c in candidates {
            let def = c.definition
            // Slow-animation variants (e.g. 80/82 for 79/81, 34/35 for 32/33) fold into their primary shortcut.
            if let primary = primaryHotkeyId(forSlowVariant: def.id), presentIds.contains(primary) {
                continue
            }
            let sourceIds = ([def.id] + (pairedSlowIds[def.id] ?? [])).sorted()

            // Determine desired AeroSpace command for this macOS shortcut.
            let desiredCommand: String?
            if def.id == 79 {
                desiredCommand = prevWorkspaceCommand
            } else if def.id == 81 {
                desiredCommand = nextWorkspaceCommand
            } else if let n = def.desktopNumber {
                let name = String(n)
                if knownWorkspaces.contains(name) {
                    desiredCommand = "workspace \(name)"
                } else {
                    let keyLabel = c.key?.display ?? "This key"
                    skippedBindings.append(MacOSHandoverSkippedBinding(
                        hotkeyId: def.id,
                        sourceName: def.name,
                        key: c.key,
                        desiredCommand: "workspace \(name)",
                        reason: .workspaceNotConfigured(desktopNumber: n),
                        detail: "Desktop \(n) isn’t in persistent-workspaces or active workspaces — no AeroSpace binding added.",
                        afterEffect: "\(keyLabel) will be turned off in macOS (no AeroSpace binding added because Desktop \(n) isn’t configured)."
                    ))
                    continue
                }
            } else {
                // Mission Control (32–35), Show Desktop (36–37), or standalone slow variant.
                let keyLabel = c.key?.display ?? "This key"
                let detail: String
                if def.category == .missionControl {
                    detail = "No AeroSpace binding added (AeroSpace has no \(def.name) action; use Hangar Overview instead)."
                } else {
                    detail = "No separate AeroSpace binding added for slow-animation variant."
                }
                skippedBindings.append(MacOSHandoverSkippedBinding(
                    hotkeyId: def.id,
                    sourceName: def.name,
                    key: c.key,
                    desiredCommand: nil,
                    reason: .noAeroSpaceEquivalent,
                    detail: detail,
                    afterEffect: "\(keyLabel) will be turned off in macOS (no AeroSpace binding added)."
                ))
                continue
            }

            guard let command = desiredCommand else { continue }
            guard let key = c.key else {
                skippedBindings.append(MacOSHandoverSkippedBinding(
                    hotkeyId: def.id,
                    sourceName: def.name,
                    key: nil,
                    desiredCommand: command,
                    reason: .unmappedKey,
                    detail: "Couldn’t translate this shortcut’s key to AeroSpace notation — skipped.",
                    afterEffect: "Turned off in macOS only (key couldn’t be mapped to an AeroSpace binding)."
                ))
                continue
            }

            // Check existing [mode.main.binding] entry.
            if let existing = existingMainByKey[key] {
                if normalizedCommand(existing.command) == normalizedCommand(command) {
                    alreadyBound.append(MacOSHandoverAlreadyBound(
                        hotkeyId: def.id,
                        sourceName: def.name,
                        key: key,
                        command: command,
                        afterEffect: afterEffect(forKey: key, command: command)
                    ))
                } else {
                    skippedBindings.append(MacOSHandoverSkippedBinding(
                        hotkeyId: def.id,
                        sourceName: def.name,
                        key: key,
                        desiredCommand: command,
                        reason: .existingDifferentBinding(existingCommand: existing.command, existingLabel: existing.label),
                        detail: "Skipped: \(key.display) already runs “\(existing.label)” ('\(existing.command)') in AeroSpace.",
                        afterEffect: "\(key.display) keeps your existing AeroSpace action: \(existing.label)."
                    ))
                }
                continue
            }

            // Deduplicate within the same handover plan.
            if let idx = plannedIndexByKey[key] {
                let prior = bindingsToAdd[idx]
                if normalizedCommand(prior.command) == normalizedCommand(command) {
                    let mergedIds = Array(Set(prior.sourceHotkeyIds + sourceIds)).sorted()
                    bindingsToAdd[idx] = MacOSHandoverPlannedBinding(
                        mode: prior.mode,
                        key: prior.key,
                        command: prior.command,
                        sourceHotkeyIds: mergedIds,
                        sourceName: prior.sourceName,
                        afterEffect: prior.afterEffect
                    )
                } else {
                    skippedBindings.append(MacOSHandoverSkippedBinding(
                        hotkeyId: def.id,
                        sourceName: def.name,
                        key: key,
                        desiredCommand: command,
                        reason: .duplicateInPlan(existingCommand: prior.command),
                        detail: "Skipped: \(key.display) is already being assigned to '\(prior.command)' in this handover.",
                        afterEffect: prior.afterEffect
                    ))
                }
                continue
            }

            let planned = MacOSHandoverPlannedBinding(
                mode: "main",
                key: key,
                command: command,
                sourceHotkeyIds: sourceIds,
                sourceName: def.name,
                afterEffect: afterEffect(forKey: key, command: command)
            )
            plannedIndexByKey[key] = bindingsToAdd.count
            bindingsToAdd.append(planned)
        }

        return BindingPlan(
            bindingsToAdd: bindingsToAdd,
            skippedBindings: skippedBindings,
            alreadyBound: alreadyBound
        )
    }

    /// Classifies Hangar-added AeroSpace bindings for Restore: unchanged bindings are scheduled for
    /// removal; bindings edited or already removed by the user are reported and left untouched.
    public static func classifyRestore(
        addedBindings: [MacOSAddedAeroSpaceBinding],
        liveBindings: [ShortcutBinding]
    ) -> (toRemove: [MacOSRestorePlannedBinding], handEdited: [MacOSRestoreHandEditedBinding]) {
        var toRemove: [MacOSRestorePlannedBinding] = []
        var handEdited: [MacOSRestoreHandEditedBinding] = []

        for added in addedBindings {
            guard let targetKey = BindingKey(parsing: added.key) else {
                handEdited.append(MacOSRestoreHandEditedBinding(
                    mode: added.mode,
                    key: added.key,
                    keyDisplay: added.keyDisplay,
                    originalCommand: added.command,
                    detail: "Saved binding key \(added.key) couldn’t be parsed — left untouched."
                ))
                continue
            }

            if let match = liveBindings.first(where: { $0.mode == added.mode && $0.key == targetKey }) {
                if normalizedCommand(match.command) == normalizedCommand(added.command) {
                    toRemove.append(MacOSRestorePlannedBinding(
                        mode: added.mode,
                        key: added.key,
                        keyDisplay: targetKey.display,
                        command: added.command,
                        label: ActionLabels.label(forCommand: added.command),
                        bindingId: match.id
                    ))
                } else {
                    handEdited.append(MacOSRestoreHandEditedBinding(
                        mode: added.mode,
                        key: added.key,
                        keyDisplay: targetKey.display,
                        originalCommand: added.command,
                        detail: "\(targetKey.display) now runs “\(match.label)” ('\(match.command)') instead of '\(added.command)' — left untouched."
                    ))
                }
            } else {
                handEdited.append(MacOSRestoreHandEditedBinding(
                    mode: added.mode,
                    key: added.key,
                    keyDisplay: targetKey.display,
                    originalCommand: added.command,
                    detail: "\(targetKey.display) was already removed or rebound in AeroSpace — left untouched."
                ))
            }
        }

        return (toRemove, handEdited)
    }

    /// Plain-English explanation of what pressing `key` will do after the handover.
    public static func afterEffect(forKey key: BindingKey, command: String) -> String {
        switch normalizedCommand(command) {
        case prevWorkspaceCommand:
            return "\(key.display) switches to the previous AeroSpace desktop on the focused screen (wraps around)."
        case nextWorkspaceCommand:
            return "\(key.display) switches to the next AeroSpace desktop on the focused screen (wraps around)."
        default:
            let tokens = command.split(whereSeparator: \.isWhitespace).map(String.init)
            if tokens.count == 2, tokens[0] == "workspace" {
                return "\(key.display) switches to AeroSpace Desktop \(tokens[1])."
            }
            return "\(key.display) runs “\(ActionLabels.label(forCommand: command))” in AeroSpace."
        }
    }

    public static func normalizedCommand(_ command: String) -> String {
        command.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: Internals

    private static func isValidWorkspaceName(_ raw: String) -> Bool {
        if case .success = DesktopConfig.validateName(raw, existing: []) { return true }
        return false
    }

    private static func workspaceNamesReferenced(inCommand command: String) -> [String] {
        var out: [String] = []
        for part in command.split(separator: ";") {
            let tokens = part.split(whereSeparator: \.isWhitespace).map(String.init)
            guard tokens.count >= 2 else { continue }
            if tokens[0] == "workspace" || tokens[0] == "move-node-to-workspace" {
                if let last = tokens.last, !last.hasPrefix("-"), isValidWorkspaceName(last) {
                    out.append(last)
                }
            }
        }
        return out
    }

    private static func forceAssignmentKeys(in text: String) -> [String] {
        let lines = TOMLLines.split(text)
        var inTable = false
        var out: [String] = []
        for line in lines {
            let trimmed = line.content.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") {
                inTable = trimmed.wholeMatch(of: /\[\s*workspace-to-monitor-force-assignment\s*\]\s*(?:#.*)?/) != nil
                continue
            }
            guard inTable, !trimmed.isEmpty, !trimmed.hasPrefix("#"), let eq = trimmed.firstIndex(of: "=") else {
                continue
            }
            var rawKey = trimmed[..<eq].trimmingCharacters(in: .whitespaces)
            if rawKey.count >= 2 && ((rawKey.hasPrefix("'") && rawKey.hasSuffix("'")) || (rawKey.hasPrefix("\"") && rawKey.hasSuffix("\""))) {
                rawKey = String(rawKey.dropFirst().dropLast())
            }
            if isValidWorkspaceName(rawKey) {
                out.append(rawKey)
            }
        }
        return out
    }
}
