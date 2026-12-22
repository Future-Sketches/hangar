import AppKit
import CompanionCore
import Observation
import SwiftUI

@MainActor @Observable
final class WelcomeModel {
    var step: WelcomeStep
    let appModel: AppModel
    @ObservationIgnored let onDismiss: () -> Void
    @ObservationIgnored let onOpenSettings: () -> Void

    init(
        initialStep: WelcomeStep,
        appModel: AppModel,
        onDismiss: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.step = initialStep
        self.appModel = appModel
        self.onDismiss = onDismiss
        self.onOpenSettings = onOpenSettings
    }

    var content: WelcomeContent {
        if !appModel.shortcutBindings.isEmpty {
            return WelcomeContent.build(
                paletteHotkey: appModel.paletteHotkeyText,
                overviewHotkey: appModel.overviewHotkeyText,
                bindings: appModel.shortcutBindings,
                activeSetupName: appModel.activeSetupName
            )
        }
        return WelcomeContent.build(
            paletteHotkey: appModel.paletteHotkeyText,
            overviewHotkey: appModel.overviewHotkeyText,
            shortcuts: appModel.shortcuts,
            activeSetupName: appModel.activeSetupName
        )
    }

    var canContinue: Bool {
        AeroSpaceHealth.canContinueWelcome(from: step, status: appModel.status)
    }

    func goNext() {
        guard canContinue else { return }
        if let next = step.next {
            step = next
        } else {
            onDismiss()
        }
    }

    func goBack() {
        if let prev = step.previous {
            step = prev
        }
    }
}

/// Centered native macOS Welcome & Tips window (`640×460`). Always skippable via Skip, Esc, or close button.
@MainActor
enum WelcomeWindow {
    private static var window: NSWindow?
    private static var delegate: WindowCloseDelegate?
    private static var welcomeModel: WelcomeModel?
    private static var keyMonitor: Any?

    static var isOpen: Bool { window?.isVisible == true }

    static func show(
        model appModel: AppModel,
        initialStep: WelcomeStep = .welcome,
        onFinished: @escaping () -> Void
    ) {
        PalettePanel.hide(animated: false)
        appModel.closeOverview()
        removeKeyMonitor()

        let dismissAction: () -> Void = {
            onFinished()
            close()
        }
        let settingsAction: () -> Void = {
            onFinished()
            close()
            appModel.openSettings(tab: .general)
        }

        let wm = WelcomeModel(
            initialStep: initialStep,
            appModel: appModel,
            onDismiss: dismissAction,
            onOpenSettings: settingsAction
        )
        welcomeModel = wm

        let rootView = WelcomeView(model: wm)

        if let existing = window {
            existing.contentView = NSHostingView(rootView: rootView)
            delegate?.onClose = {
                onFinished()
                removeKeyMonitor()
            }
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            DispatchQueue.main.async { existing.makeFirstResponder(nil) }
        } else {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 640, height: 460),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            win.title = "\(AppInfo.name) Guide"
            win.isReleasedWhenClosed = false
            win.contentView = NSHostingView(rootView: rootView)
            if let f = FloatingPanel.screenInUse()?.visibleFrame {
                win.setFrameOrigin(NSPoint(x: f.midX - 320, y: f.midY - 230))
            } else {
                win.center()
            }
            let closeDelegate = WindowCloseDelegate {
                onFinished()
                removeKeyMonitor()
            }
            win.delegate = closeDelegate
            delegate = closeDelegate
            window = win
            NSApp.activate(ignoringOtherApps: true)
            win.makeKeyAndOrderFront(nil)
            DispatchQueue.main.async { win.makeFirstResponder(nil) }
        }

        installKeyMonitor()
    }

    static func close() {
        removeKeyMonitor()
        window?.orderOut(nil)
        welcomeModel = nil
    }

    private static func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let win = window, win.isVisible, event.window == win else { return event }
            let mods = event.modifierFlags.intersection([.command, .control, .option])
            guard mods.isEmpty else { return event }
            switch event.keyCode {
            case 53: // Esc
                MainActor.assumeIsolated { welcomeModel?.onDismiss() }
                return nil
            case 123: // Left arrow
                MainActor.assumeIsolated { welcomeModel?.goBack() }
                return nil
            case 124: // Right arrow
                MainActor.assumeIsolated { welcomeModel?.goNext() }
                return nil
            case 36, 76: // Return / Enter
                MainActor.assumeIsolated { welcomeModel?.goNext() }
                return nil
            default:
                return event
            }
        }
    }

    private static func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private final class WindowCloseDelegate: NSObject, NSWindowDelegate {
        var onClose: @MainActor () -> Void
        init(onClose: @escaping @MainActor () -> Void) { self.onClose = onClose }

        func windowWillClose(_ notification: Notification) {
            MainActor.assumeIsolated { onClose() }
        }
    }
}
