import AppKit
import CompanionCore
import CoreGraphics

@MainActor
final class DisplayWatcher {
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    /// Fires on every screen-parameter change, with the new fingerprint. No debounce here:
    /// unplugging sends a burst, and the switcher waits for silence (Review Focus 1).
    init(onChange: @escaping @MainActor (String, ScreenFingerprint) -> Void) {
        // macOS sends several of these, in no fixed order, after a plug or a wake. All of them only say
        // «look again»; the switcher waits for quiet and reads the screens then.
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        for (nc, name) in [(center, NSApplication.didChangeScreenParametersNotification),
                           (workspace, NSWorkspace.didWakeNotification),
                           (workspace, NSWorkspace.screensDidWakeNotification)] {
            tokens.append((nc, nc.addObserver(forName: name, object: nil, queue: .main) { note in
                let name = note.name.rawValue
                MainActor.assumeIsolated { onChange(name, DisplayWatcher.currentFingerprint()) }
            }))
        }
    }

    func stop() {
        for (nc, token) in tokens { nc.removeObserver(token) }
        tokens = []
    }

    isolated deinit { stop() }

    /// Who is plugged in right now, by vendor, model and serial (names are for people only).
    static func currentFingerprint() -> ScreenFingerprint {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        let names: [CGDirectDisplayID: String] = Dictionary(
            NSScreen.screens.compactMap { s in
                (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
                    .map { (CGDirectDisplayID($0.uint32Value), s.localizedName) }
            }, uniquingKeysWith: { a, _ in a })
        let displays = ids.prefix(Int(count)).map { id in
            DisplayIdentity(
                vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                serial: CGDisplaySerialNumber(id),
                name: names[id] ?? (CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : "Display \(id)"))
        }
        return ScreenFingerprint(displays: displays)
    }
}
