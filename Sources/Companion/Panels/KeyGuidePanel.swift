import AppKit
import CompanionCore
import SwiftUI

/// Floating list of keys: follows AeroSpace's modes, or shows the main shortcuts on demand.
@MainActor
enum KeyGuidePanel {
    private static var panel: FloatingPanel?
    private static var monitors: [Any] = []

    /// `interactive`: closes on Esc or a click anywhere else. Otherwise the caller hides it.
    static func show(title: String, subtitle: String? = nil, rows: [KeyGuideRow], interactive: Bool) {
        hide()
        guard !rows.isEmpty else { return }
        let host = NSHostingView(rootView: KeyGuideView(title: title, subtitle: subtitle, rows: rows))
        let size = host.fittingSize
        let p = FloatingPanel(size: size)
        p.allowsKey = interactive
        p.contentView = host
        if let f = FloatingPanel.screenInUse()?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.minY + 24))
        }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        p.alphaValue = 0
        if interactive { p.makeKeyAndOrderFront(nil) } else { p.orderFrontRegardless() }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = calm ? 0.01 : 0.15
            p.animator().alphaValue = 1
        }
        panel = p
        if interactive { watchForDismissal() }
    }

    static func hide() {
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors = []
        guard let p = panel else { return }
        panel = nil
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = calm ? 0.01 : 0.15
            p.animator().alphaValue = 0
        }, completionHandler: { Task { @MainActor in p.orderOut(nil) } })
    }

    private static func watchForDismissal() {
        let close: @Sendable () -> Void = { Task { @MainActor in hide() } }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown], handler: { event in
            if event.type == .keyDown {
                if event.keyCode == 53 { close(); return nil } // esc
                return event
            }
            close()
            return event
        }) { monitors.append(m) }
        // Clicks in other apps don't reach a local monitor (and need no permission here).
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { _ in close() }) {
            monitors.append(m)
        }
    }
}

private struct KeyGuideView: View {
    let title: String
    let subtitle: String?
    let rows: [KeyGuideRow]

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), alignment: .leading), count: rows.count > 12 ? 2 : 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                ForEach(rows, id: \.label) { row in
                    HStack(spacing: 8) {
                        HStack(spacing: 4) { ForEach(row.keys, id: \.self) { KeyCap(text: $0) } }
                            .frame(minWidth: 52, alignment: .trailing)
                        Text(row.label).font(.system(size: 12)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(16)
        .fixedSize()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary.opacity(0.08)))
        .padding(12) // room for the shadow
    }
}

private struct KeyCap: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .frame(minWidth: 22)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
    }
}
