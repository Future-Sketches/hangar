import AppKit
@preconcurrency import ApplicationServices
import CompanionCore
import CoreGraphics

@_silgen_name("_AXUIElementGetWindow")
private func axUIElementGetWindow(_ element: AXUIElement, _ windowId: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Reads live macOS window & display bounds in unified top-down Quartz coordinates.
/// Uses `AXUIElement` when Accessibility is granted (never prompting automatically) and merges with
/// `CGWindowListCopyWindowInfo` so denying Accessibility degrades gracefully with zero broken UX.
@MainActor
enum WindowBoundsProvider {
    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Prompts macOS for Accessibility permission. Called ONLY when the user explicitly clicks
    /// "Allow…" on the inline Overview banner — never at app launch.
    @discardableResult
    static func requestAccessibility() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func captureDisplayBounds() -> [DisplayBoundsInfo] {
        NSScreen.screens.compactMap { screen in
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let id = CGDirectDisplayID(num.uint32Value)
            let bounds = CGDisplayBounds(id)
            guard bounds.width > 0, bounds.height > 0 else { return nil }
            return DisplayBoundsInfo(
                name: screen.localizedName,
                frame: bounds,
                isMain: CGDisplayIsMain(id) != 0
            )
        }
    }

    static func captureWindowBounds(for snapshot: Snapshot) -> [Int: WindowBoundsInfo] {
        var result = captureCoreGraphicsBounds()
        guard AXIsProcessTrusted() else { return result }
        let axBounds = captureAccessibilityBounds(for: snapshot)
        for (id, info) in axBounds {
            result[id] = info
        }
        return result
    }

    // MARK: CoreGraphics fallback (zero permissions)

    private static func captureCoreGraphicsBounds() -> [Int: WindowBoundsInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]
        else { return [:] }

        var out: [Int: WindowBoundsInfo] = [:]
        for entry in list {
            let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            guard layer == 0 else { continue }
            guard let wid = (entry[kCGWindowNumber as String] as? NSNumber)?.intValue,
                  let dict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict),
                  rect.width > 1, rect.height > 1
            else { continue }
            out[wid] = WindowBoundsInfo(windowId: wid, frame: rect, isMinimized: false)
        }
        return out
    }

    // MARK: Accessibility enrichment (when trusted)

    private static func captureAccessibilityBounds(for snapshot: Snapshot) -> [Int: WindowBoundsInfo] {
        let windows = snapshot.screens.flatMap(\.desktops).flatMap(\.windows)
        guard !windows.isEmpty else { return [:] }
        let wantedBundleIds = Set(windows.compactMap(\.bundleId).filter { !$0.isEmpty })
        let wantedNames = Set(windows.map(\.appName).filter { !$0.isEmpty })
        let wantedWindowIds = Set(windows.map(\.id))

        let running = NSWorkspace.shared.runningApplications.filter { app in
            if let bid = app.bundleIdentifier, wantedBundleIds.contains(bid) { return true }
            if let name = app.localizedName, wantedNames.contains(name) { return true }
            return false
        }

        var out: [Int: WindowBoundsInfo] = [:]
        for app in running {
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) == .success,
                  let axWindows = value as? [AXUIElement]
            else { continue }

            for axWin in axWindows {
                var cgId: CGWindowID = 0
                guard axUIElementGetWindow(axWin, &cgId) == .success else { continue }
                let wid = Int(cgId)
                guard wantedWindowIds.contains(wid) else { continue }
                guard let pos = readPoint(axWin, kAXPositionAttribute),
                      let size = readSize(axWin, kAXSizeAttribute),
                      size.width > 1, size.height > 1
                else { continue }
                let minimized = readBool(axWin, kAXMinimizedAttribute) ?? false
                out[wid] = WindowBoundsInfo(
                    windowId: wid,
                    frame: CGRect(origin: pos, size: size),
                    isMinimized: minimized
                )
            }
        }
        return out
    }

    private static func readPoint(_ element: AXUIElement, _ attr: String) -> CGPoint? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXValueGetTypeID()
        else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(ref as! AXValue, .cgPoint, &point) ? point : nil
    }

    private static func readSize(_ element: AXUIElement, _ attr: String) -> CGSize? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXValueGetTypeID()
        else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(ref as! AXValue, .cgSize, &size) ? size : nil
    }

    private static func readBool(_ element: AXUIElement, _ attr: String) -> Bool? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &ref) == .success else { return nil }
        return (ref as? NSNumber)?.boolValue
    }
}
