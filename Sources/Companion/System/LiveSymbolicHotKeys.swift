import CompanionCore
import CoreFoundation
import Foundation

/// Live `com.apple.symbolichotkeys` backend using `CFPreferences` so changes stay in sync with
/// `cfprefsd` and only touch explicitly targeted keys.
struct LiveSymbolicHotKeysBackend: SymbolicHotKeysBackend {
    private static let domain = "com.apple.symbolichotkeys"
    private static let dictKey = "AppleSymbolicHotKeys"
    private static let spacesDomain = "com.apple.spaces"
    private static let dockDomain = "com.apple.dock"

    func readAllEntries() throws -> [String: Data] {
        let domain = Self.domain as CFString
        let dictKey = Self.dictKey as CFString
        CFPreferencesAppSynchronize(domain)
        guard let raw = CFPreferencesCopyAppValue(dictKey, domain) as? [String: Any] else {
            return [:]
        }
        var out: [String: Data] = [:]
        for (key, value) in raw {
            if let data = try? SymbolicHotKeyPlist.encodeObject(value) {
                out[key] = data
            }
        }
        return out
    }

    func applyMutations(_ mutations: [String: SymbolicHotKeyMutation]) throws {
        guard !mutations.isEmpty else { return }
        let domain = Self.domain as CFString
        let dictKey = Self.dictKey as CFString
        CFPreferencesAppSynchronize(domain)
        var dict = (CFPreferencesCopyAppValue(dictKey, domain) as? [String: Any]) ?? [:]
        for (key, mutation) in mutations {
            switch mutation {
            case .set(let data):
                let obj = try SymbolicHotKeyPlist.decodeObject(from: data)
                dict[key] = obj
            case .remove:
                dict.removeValue(forKey: key)
            }
        }
        CFPreferencesSetAppValue(dictKey, dict as CFDictionary, domain)
        guard CFPreferencesAppSynchronize(domain) else {
            throw MacOSShortcutsError.backendWriteFailed("macOS refused to synchronize com.apple.symbolichotkeys.")
        }
    }

    func readSpacesSettings() -> MacOSSpacesSettings {
        let spacesDomain = Self.spacesDomain as CFString
        let dockDomain = Self.dockDomain as CFString
        CFPreferencesAppSynchronize(spacesDomain)
        CFPreferencesAppSynchronize(dockDomain)
        let spans = (CFPreferencesCopyAppValue("spans-displays" as CFString, spacesDomain) as? Bool) ?? false
        let mru = (CFPreferencesCopyAppValue("mru-spaces" as CFString, dockDomain) as? Bool) ?? true
        return MacOSSpacesSettings(spansDisplays: spans, mruSpaces: mru)
    }
}

/// Live activator calling Apple's `activateSettings -u` helper to push `com.apple.symbolichotkeys`
/// into WindowServer without logging out, falling back honestly to `.needsLogout` if unavailable or non-zero.
struct LiveSymbolicHotKeysActivator: SymbolicHotKeysActivator {
    static let helperPath = "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"

    func activate() async -> MacOSShortcutsActivationResult {
        let path = Self.helperPath
        guard FileManager.default.isExecutableFile(atPath: path) else {
            return .needsLogout(reason: "macOS’s live shortcut activator isn’t available on this version.")
        }
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: path)
                proc.arguments = ["-u"]
                proc.standardOutput = Pipe()
                proc.standardError = Pipe()
                do {
                    try proc.run()
                } catch {
                    cont.resume(returning: .needsLogout(reason: "Couldn’t run activateSettings: \(error.localizedDescription)"))
                    return
                }
                let deadline = Date().addingTimeInterval(5)
                while proc.isRunning && Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.05)
                }
                if proc.isRunning {
                    proc.terminate()
                    cont.resume(returning: .needsLogout(reason: "macOS shortcut reload timed out."))
                    return
                }
                if proc.terminationStatus == 0 {
                    cont.resume(returning: .activated)
                } else {
                    cont.resume(returning: .needsLogout(reason: "activateSettings exited with status \(proc.terminationStatus)."))
                }
            }
        }
    }
}
