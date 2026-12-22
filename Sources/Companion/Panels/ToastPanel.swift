import AppKit
import SwiftUI

/// A quiet, non-activating pill at the top-centre of the screen you're working on.
@MainActor
enum ToastPanel {
    private static var panel: NSPanel?
    private static var hideTask: Task<Void, Never>?

    static func show(_ text: String, action: (title: String, run: () -> Void)? = nil) {
        hideTask?.cancel()
        panel?.orderOut(nil)

        let view = ToastView(text: text, actionTitle: action?.title) {
            action?.run()
            dismiss()
        }
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let p = FloatingPanel(size: size)
        p.contentView = host
        let screen = FloatingPanel.screenInUse()
        if let f = screen?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 14))
        }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = calm ? 0.01 : 0.18
            p.animator().alphaValue = 1
        }
        panel = p
        let seconds: Double = action == nil ? 3 : 7
        hideTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { dismiss() }
        }
    }

    static func dismiss() {
        hideTask?.cancel()
        guard let p = panel else { return }
        panel = nil
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = calm ? 0.01 : 0.2
            p.animator().alphaValue = 0
        }, completionHandler: { Task { @MainActor in p.orderOut(nil) } })
    }
}

/// Borderless, never takes focus from the app you're using.
final class FloatingPanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
    }
    /// Only the on-demand shortcut list takes keys (so Esc closes it); toasts and the mode guide never do.
    var allowsKey = false
    /// The screen under the pointer (an accessory app's `NSScreen.main` is often not the one you're on).
    static func screenInUse() -> NSScreen? {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
}

private struct ToastView: View {
    let text: String
    let actionTitle: String?
    let onAction: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle {
                Button(actionTitle, action: onAction)
                    .buttonStyle(.borderless)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 460)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.08)))
        .padding(10) // room for the shadow
    }
}
