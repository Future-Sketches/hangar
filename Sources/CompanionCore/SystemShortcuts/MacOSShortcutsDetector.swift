import Foundation

/// How an enabled macOS shortcut clashes with AeroSpace or Hangar.
public enum MacOSShortcutClash: Equatable, Hashable, Sendable {
    case aeroSpace(mode: String, bindingDisplay: String, command: String, label: String)
    case hangarHotkey(surface: String, keyDisplay: String)
}

/// Detection result for one cataloged macOS Mission Control / Spaces shortcut.
public struct MacOSShortcutItem: Equatable, Sendable, Identifiable {
    public var id: Int { definition.id }
    public let definition: MacOSShortcutDefinition
    public let isPresentInPlist: Bool
    public let isEnabled: Bool
    public let key: BindingKey?
    public let clashes: [MacOSShortcutClash]

    public init(
        definition: MacOSShortcutDefinition,
        isPresentInPlist: Bool,
        isEnabled: Bool,
        key: BindingKey?,
        clashes: [MacOSShortcutClash]
    ) {
        self.definition = definition
        self.isPresentInPlist = isPresentInPlist
        self.isEnabled = isEnabled
        self.key = key
        self.clashes = clashes
    }

    public var hasClash: Bool { !clashes.isEmpty }

    /// Enabled native Space-switching shortcut (`Move left/right a space` or `Switch to Desktop`)
    /// that does not literally share a key with AeroSpace, but can still accidentally switch macOS Spaces.
    public var isConfusingSpacesShortcut: Bool {
        isEnabled && clashes.isEmpty && (definition.category == .moveSpace || definition.category == .switchToDesktop)
    }

    public var keyDisplay: String {
        key?.display ?? "Unassigned"
    }

    /// Plain-English description, e.g.:
    /// `"macOS: ⌃1 switches to Desktop 1 — clashes with AeroSpace ⌃1 'workspace 1'"`.
    public var plainDescription: String {
        guard isEnabled else {
            return "macOS: \(definition.name) is off"
        }
        let prefix = "macOS: \(keyDisplay) \(definition.actionVerb)"
        if let first = clashes.first {
            switch first {
            case .aeroSpace(let mode, let bindingDisplay, let command, _):
                let modeNote = mode == "main" ? "" : " (in \(mode) mode)"
                return "\(prefix) — clashes with AeroSpace \(bindingDisplay) '\(command)'\(modeNote)"
            case .hangarHotkey(let surface, let hkDisplay):
                return "\(prefix) — clashes with Hangar \(surface) (\(hkDisplay))"
            }
        }
        if isConfusingSpacesShortcut {
            return "\(prefix) — can switch native macOS Spaces instead of AeroSpace"
        }
        return prefix
    }
}

/// Full read-only report of macOS desktop shortcuts and Mission Control settings.
public struct MacOSShortcutsReport: Equatable, Sendable {
    public let items: [MacOSShortcutItem]
    public let spacesSettings: MacOSSpacesSettings

    public init(items: [MacOSShortcutItem], spacesSettings: MacOSSpacesSettings = MacOSSpacesSettings()) {
        self.items = items
        self.spacesSettings = spacesSettings
    }

    public var enabledItems: [MacOSShortcutItem] { items.filter(\.isEnabled) }
    public var clashingItems: [MacOSShortcutItem] { items.filter(\.hasClash) }
    public var confusingItems: [MacOSShortcutItem] { items.filter(\.isConfusingSpacesShortcut) }

    public func item(id: Int) -> MacOSShortcutItem? {
        items.first { $0.id == id }
    }
}

/// Pure, read-only detector comparing `com.apple.symbolichotkeys` against every live AeroSpace mode
/// and Hangar's own active global hotkeys.
public enum MacOSShortcutsDetector {
    /// Convenience overload accepting `[UInt8]` arrays (handy in tests without importing Foundation).
    public static func detect(
        plistBytesById: [String: [UInt8]],
        aeroSpaceModes: [String: [String: String]],
        appHotkeys: [(surface: String, spec: HotkeySpec)] = [],
        spacesSettings: MacOSSpacesSettings = MacOSSpacesSettings()
    ) -> MacOSShortcutsReport {
        let dataMap = plistBytesById.mapValues { Data($0) }
        return detect(
            plistDataById: dataMap,
            aeroSpaceModes: aeroSpaceModes,
            appHotkeys: appHotkeys,
            spacesSettings: spacesSettings
        )
    }

    /// Detects clashes using live AeroSpace `mode -> [bindingKey: command]` maps.
    public static func detect(
        plistDataById: [String: Data],
        aeroSpaceModes: [String: [String: String]],
        appHotkeys: [(surface: String, spec: HotkeySpec)] = [],
        spacesSettings: MacOSSpacesSettings = MacOSSpacesSettings()
    ) -> MacOSShortcutsReport {
        var modeOrder = aeroSpaceModes.keys.sorted()
        if let idx = modeOrder.firstIndex(of: "main"), idx != 0 {
            modeOrder.remove(at: idx)
            modeOrder.insert("main", at: 0)
        }
        var bindings: [(mode: String, key: BindingKey, command: String, label: String)] = []
        for mode in modeOrder {
            guard let map = aeroSpaceModes[mode] else { continue }
            for rawKey in map.keys.sorted() {
                guard let key = BindingKey(parsing: rawKey), let cmd = map[rawKey] else { continue }
                bindings.append((mode, key, cmd, ActionLabels.label(forCommand: cmd)))
            }
        }
        return evaluate(
            plistDataById: plistDataById,
            bindings: bindings,
            appHotkeys: appHotkeys,
            spacesSettings: spacesSettings
        )
    }

    /// Detects clashes using parsed `ShortcutBinding`s from `~/.aerospace.toml`.
    public static func detect(
        plistDataById: [String: Data],
        shortcutBindings: [ShortcutBinding],
        appHotkeys: [(surface: String, spec: HotkeySpec)] = [],
        spacesSettings: MacOSSpacesSettings = MacOSSpacesSettings()
    ) -> MacOSShortcutsReport {
        let bindings = shortcutBindings.compactMap { b -> (mode: String, key: BindingKey, command: String, label: String)? in
            guard let key = b.key else { return nil }
            return (b.mode, key, b.command, b.label)
        }
        return evaluate(
            plistDataById: plistDataById,
            bindings: bindings,
            appHotkeys: appHotkeys,
            spacesSettings: spacesSettings
        )
    }

    private static func evaluate(
        plistDataById: [String: Data],
        bindings: [(mode: String, key: BindingKey, command: String, label: String)],
        appHotkeys: [(surface: String, spec: HotkeySpec)],
        spacesSettings: MacOSSpacesSettings
    ) -> MacOSShortcutsReport {
        let items: [MacOSShortcutItem] = MacOSShortcutDefinition.all.map { def in
            let raw = plistDataById[def.keyString]
            let decoded = raw.flatMap(SymbolicHotKeyPlist.decodeEntry(from:))
            let present = raw != nil
            let enabled = decoded?.enabled ?? def.defaultEnabled
            let params = decoded?.parameters ?? def.defaultParameters
            let key = SymbolicHotKeyPlist.bindingKey(fromParameters: params)

            var clashes: [MacOSShortcutClash] = []
            if enabled, let key {
                for b in bindings where b.key == key {
                    clashes.append(.aeroSpace(
                        mode: b.mode,
                        bindingDisplay: b.key.display,
                        command: b.command,
                        label: b.label
                    ))
                }
                for hk in appHotkeys where key.matches(hotkey: hk.spec) {
                    clashes.append(.hangarHotkey(surface: hk.surface, keyDisplay: hk.spec.display))
                }
            }

            return MacOSShortcutItem(
                definition: def,
                isPresentInPlist: present,
                isEnabled: enabled,
                key: key,
                clashes: clashes
            )
        }

        return MacOSShortcutsReport(items: items, spacesSettings: spacesSettings)
    }
}
