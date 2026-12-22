import Foundation

public enum MacOSShortcutCategory: String, CaseIterable, Equatable, Hashable, Sendable {
    case switchToDesktop = "Switch to Desktop"
    case moveSpace = "Move Spaces"
    case missionControl = "Mission Control"
}

/// One cataloged macOS Mission Control / Spaces entry in `com.apple.symbolichotkeys` (`AppleSymbolicHotKeys`).
public struct MacOSShortcutDefinition: Equatable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    /// Verb phrase for plain-English clash sentences, e.g. `"switches to Desktop 1"`.
    public let actionVerb: String
    public let category: MacOSShortcutCategory
    /// Whether macOS treats this shortcut as active when the key is absent from `AppleSymbolicHotKeys`.
    public let defaultEnabled: Bool
    /// Factory-default `[charCode, virtualKeyCode, modifierFlags]`.
    public let defaultParameters: [Int]
    public let isSlowVariant: Bool
    public let desktopNumber: Int?

    public var keyString: String { String(id) }

    public var defaultKey: BindingKey? {
        SymbolicHotKeyPlist.bindingKey(fromParameters: defaultParameters)
    }

    /// Standard macOS modifier flags + system Fn flag for arrow/function defaults.
    private static let ctrl = 262_144          // 0x040000
    private static let shift = 131_072         // 0x020000
    private static let fn = 8_388_608          // 0x800000
    private static let ctrlFn = ctrl | fn      // 8_650_752
    private static let ctrlShiftFn = ctrl | shift | fn // 8_781_824
    private static let shiftFn = shift | fn    // 8_519_680

    public static let all: [MacOSShortcutDefinition] = {
        var defs: [MacOSShortcutDefinition] = [
            // Switch to Desktop 1–16 (IDs 118–133)
            MacOSShortcutDefinition(id: 118, name: "Switch to Desktop 1", actionVerb: "switches to Desktop 1", category: .switchToDesktop, defaultEnabled: false, defaultParameters: [49, 18, ctrl], isSlowVariant: false, desktopNumber: 1),
            MacOSShortcutDefinition(id: 119, name: "Switch to Desktop 2", actionVerb: "switches to Desktop 2", category: .switchToDesktop, defaultEnabled: false, defaultParameters: [50, 19, ctrl], isSlowVariant: false, desktopNumber: 2),
            MacOSShortcutDefinition(id: 120, name: "Switch to Desktop 3", actionVerb: "switches to Desktop 3", category: .switchToDesktop, defaultEnabled: false, defaultParameters: [51, 20, ctrl], isSlowVariant: false, desktopNumber: 3),
            MacOSShortcutDefinition(id: 121, name: "Switch to Desktop 4", actionVerb: "switches to Desktop 4", category: .switchToDesktop, defaultEnabled: false, defaultParameters: [52, 21, ctrl], isSlowVariant: false, desktopNumber: 4),
            MacOSShortcutDefinition(id: 122, name: "Switch to Desktop 5", actionVerb: "switches to Desktop 5", category: .switchToDesktop, defaultEnabled: false, defaultParameters: [53, 23, ctrl], isSlowVariant: false, desktopNumber: 5),
            MacOSShortcutDefinition(id: 123, name: "Switch to Desktop 6", actionVerb: "switches to Desktop 6", category: .switchToDesktop, defaultEnabled: false, defaultParameters: [54, 22, ctrl], isSlowVariant: false, desktopNumber: 6),
            MacOSShortcutDefinition(id: 124, name: "Switch to Desktop 7", actionVerb: "switches to Desktop 7", category: .switchToDesktop, defaultEnabled: false, defaultParameters: [55, 26, ctrl], isSlowVariant: false, desktopNumber: 7),
            MacOSShortcutDefinition(id: 125, name: "Switch to Desktop 8", actionVerb: "switches to Desktop 8", category: .switchToDesktop, defaultEnabled: false, defaultParameters: [56, 28, ctrl], isSlowVariant: false, desktopNumber: 8),
            MacOSShortcutDefinition(id: 126, name: "Switch to Desktop 9", actionVerb: "switches to Desktop 9", category: .switchToDesktop, defaultEnabled: false, defaultParameters: [57, 25, ctrl], isSlowVariant: false, desktopNumber: 9),
            MacOSShortcutDefinition(id: 127, name: "Switch to Desktop 10", actionVerb: "switches to Desktop 10", category: .switchToDesktop, defaultEnabled: false, defaultParameters: [48, 29, ctrl], isSlowVariant: false, desktopNumber: 10),
        ]
        for n in 11...16 {
            defs.append(MacOSShortcutDefinition(
                id: 117 + n,
                name: "Switch to Desktop \(n)",
                actionVerb: "switches to Desktop \(n)",
                category: .switchToDesktop,
                defaultEnabled: false,
                defaultParameters: [65_535, 65_535, ctrl],
                isSlowVariant: false,
                desktopNumber: n
            ))
        }
        // Move left / right a space (IDs 79–82)
        defs.append(contentsOf: [
            MacOSShortcutDefinition(id: 79, name: "Move left a space", actionVerb: "moves left a space", category: .moveSpace, defaultEnabled: true, defaultParameters: [65_535, 123, ctrlFn], isSlowVariant: false, desktopNumber: nil),
            MacOSShortcutDefinition(id: 80, name: "Move left a space (slow)", actionVerb: "moves left a space (slow)", category: .moveSpace, defaultEnabled: true, defaultParameters: [65_535, 123, ctrlShiftFn], isSlowVariant: true, desktopNumber: nil),
            MacOSShortcutDefinition(id: 81, name: "Move right a space", actionVerb: "moves right a space", category: .moveSpace, defaultEnabled: true, defaultParameters: [65_535, 124, ctrlFn], isSlowVariant: false, desktopNumber: nil),
            MacOSShortcutDefinition(id: 82, name: "Move right a space (slow)", actionVerb: "moves right a space (slow)", category: .moveSpace, defaultEnabled: true, defaultParameters: [65_535, 124, ctrlShiftFn], isSlowVariant: true, desktopNumber: nil),
        ])
        // Mission Control, Application windows, Show Desktop (IDs 32–37)
        defs.append(contentsOf: [
            MacOSShortcutDefinition(id: 32, name: "Mission Control", actionVerb: "opens Mission Control", category: .missionControl, defaultEnabled: true, defaultParameters: [65_535, 126, ctrlFn], isSlowVariant: false, desktopNumber: nil),
            MacOSShortcutDefinition(id: 34, name: "Mission Control (slow)", actionVerb: "opens Mission Control (slow)", category: .missionControl, defaultEnabled: true, defaultParameters: [65_535, 126, ctrlShiftFn], isSlowVariant: true, desktopNumber: nil),
            MacOSShortcutDefinition(id: 33, name: "Application windows", actionVerb: "shows Application windows", category: .missionControl, defaultEnabled: true, defaultParameters: [65_535, 125, ctrlFn], isSlowVariant: false, desktopNumber: nil),
            MacOSShortcutDefinition(id: 35, name: "Application windows (slow)", actionVerb: "shows Application windows (slow)", category: .missionControl, defaultEnabled: true, defaultParameters: [65_535, 125, ctrlShiftFn], isSlowVariant: true, desktopNumber: nil),
            MacOSShortcutDefinition(id: 36, name: "Show Desktop", actionVerb: "shows the Desktop", category: .missionControl, defaultEnabled: true, defaultParameters: [65_535, 103, fn], isSlowVariant: false, desktopNumber: nil),
            MacOSShortcutDefinition(id: 37, name: "Show Desktop (slow)", actionVerb: "shows the Desktop (slow)", category: .missionControl, defaultEnabled: true, defaultParameters: [65_535, 103, shiftFn], isSlowVariant: true, desktopNumber: nil),
        ])
        return defs
    }()

    public static let byId: [Int: MacOSShortcutDefinition] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
}

/// Decoded entry from `AppleSymbolicHotKeys[id]`.
public struct SymbolicHotKeyEntry: Equatable, Sendable {
    public let enabled: Bool
    public let parameters: [Int]?
    public let type: String?

    public init(enabled: Bool, parameters: [Int]?, type: String?) {
        self.enabled = enabled
        self.parameters = parameters
        self.type = type
    }
}

/// Read-only Mission Control / Spaces preference flags (`com.apple.spaces`, `com.apple.dock`).
public struct MacOSSpacesSettings: Equatable, Sendable {
    /// `com.apple.spaces` `spans-displays == false` (macOS default: true = separate spaces per display).
    public let displaysHaveSeparateSpaces: Bool
    /// `com.apple.dock` `mru-spaces` (macOS default: true).
    public let automaticallyRearrangeSpaces: Bool

    public init(spansDisplays: Bool = false, mruSpaces: Bool = true) {
        self.displaysHaveSeparateSpaces = !spansDisplays
        self.automaticallyRearrangeSpaces = mruSpaces
    }

    public init(displaysHaveSeparateSpaces: Bool, automaticallyRearrangeSpaces: Bool) {
        self.displaysHaveSeparateSpaces = displaysHaveSeparateSpaces
        self.automaticallyRearrangeSpaces = automaticallyRearrangeSpaces
    }
}

/// Canonical XML-plist helpers for individual `AppleSymbolicHotKeys` entry dictionaries.
/// XML plist serialization sorts dictionary keys deterministically, enabling reliable byte-for-byte
/// equality checks for hand-edit detection and lossless round-trip restoration.
public enum SymbolicHotKeyPlist {
    public static func encodeObject(_ object: Any) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
    }

    public static func decodeObject(from data: Data) throws -> Any {
        var format = PropertyListSerialization.PropertyListFormat.xml
        return try PropertyListSerialization.propertyList(from: data, options: [], format: &format)
    }

    public static func canonicalize(_ data: Data) -> Data {
        guard let obj = try? decodeObject(from: data),
              let xml = try? encodeObject(obj)
        else { return data }
        return xml
    }

    public static func encodeEntry(enabled: Bool, parameters: [Int], type: String = "standard") throws -> Data {
        let dict: [String: Any] = [
            "enabled": enabled,
            "value": [
                "type": type,
                "parameters": parameters,
            ],
        ]
        return try encodeObject(dict)
    }

    public static func encodeEntryBytes(enabled: Bool, parameters: [Int], type: String = "standard") throws -> [UInt8] {
        Array(try encodeEntry(enabled: enabled, parameters: parameters, type: type))
    }

    public static func decodeEntry(from data: Data) -> SymbolicHotKeyEntry? {
        guard let dict = (try? decodeObject(from: data)) as? [String: Any] else { return nil }
        let enabled: Bool
        if let b = dict["enabled"] as? Bool {
            enabled = b
        } else if let n = dict["enabled"] as? NSNumber {
            enabled = n.boolValue
        } else {
            return nil
        }
        let value = dict["value"] as? [String: Any]
        let type = value?["type"] as? String
        let params: [Int]?
        if let rawParams = value?["parameters"] as? [NSNumber] {
            params = rawParams.map(\.intValue)
        } else if let rawInts = value?["parameters"] as? [Int] {
            params = rawInts
        } else {
            params = nil
        }
        return SymbolicHotKeyEntry(enabled: enabled, parameters: params, type: type)
    }

    /// Produces a disabled copy of an existing entry dictionary (preserving every existing key/value
    /// including `value` and any unknown macOS fields), or creates one using `fallback.defaultParameters`
    /// when the key was absent before.
    public static func disablingEntry(existingData: Data?, fallback: MacOSShortcutDefinition) throws -> Data {
        if let existingData,
           var dict = (try? decodeObject(from: existingData)) as? [String: Any] {
            dict["enabled"] = false
            return try encodeObject(dict)
        }
        return try encodeEntry(enabled: false, parameters: fallback.defaultParameters, type: "standard")
    }

    /// Converts macOS `value.parameters` (`[charCode, virtualKeyCode, modifierFlags]`) into a `BindingKey`.
    /// Masks modifier flags to `Shift | Control | Option | Command` (`0x1E0000`), ignoring system flags
    /// such as `Fn` (`0x800000`) and `NumericPad` (`0x200000`).
    public static func bindingKey(fromParameters parameters: [Int]) -> BindingKey? {
        SymbolicHotKeyTranslator.bindingKey(fromParameters: parameters)
    }
}
