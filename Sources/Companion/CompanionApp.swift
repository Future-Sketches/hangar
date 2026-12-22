import AppKit
import CompanionCore
import SwiftUI

/// Owns the model so it starts at launch, not when the popover is first opened.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var didLaunch = false
    private var pendingURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        didLaunch = true
        let queued = pendingURLs
        pendingURLs.removeAll()
        for url in queued {
            model.handle(url: url)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if !didLaunch {
            pendingURLs.append(contentsOf: urls)
            return
        }
        for url in urls {
            model.handle(url: url)
        }
    }
}

/// `Hangar --selftest` runs the read-only checks and exits without any UI.
@main
enum Entry {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--selftest") {
            SelfTestCommand.run()
        } else {
            CompanionApp.main()
        }
    }
}

struct CompanionApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MapView(model: delegate.model)
        } label: {
            if !delegate.model.isReachable {
                Image(systemName: "exclamationmark.triangle")
            } else if let icon = Self.menuBarIcon {
                Image(nsImage: icon)
            } else {
                Image(systemName: "rectangle.3.group")
            }
        }
        .menuBarExtraStyle(.window)
    }

    /// The hangar glyph from the app bundle, as a template so macOS tints it for light and dark menu bars.
    /// Missing when run with `swift run` (no bundle), which falls back to an SF Symbol.
    private static let menuBarIcon: NSImage? = {
        guard let image = Bundle.main.image(forResource: "MenuBarIcon") else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 18, height: 18)
        return image
    }()
}
