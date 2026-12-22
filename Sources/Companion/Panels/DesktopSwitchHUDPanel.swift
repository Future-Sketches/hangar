import AppKit
import CompanionCore
import SwiftUI

/// Small, non-activating, click-through HUD centred near the bottom of the screen that now shows
/// the switched-to desktop. Replaces itself on rapid switches (never stacks), holds for ~0.8 s,
/// never takes focus or keyboard, and respects macOS Reduce Motion.
@MainActor
enum DesktopSwitchHUDPanel {
    private static var panel: FloatingPanel?
    private static var hideTask: Task<Void, Never>?

    static func show(state: DesktopSwitchHUDState, screens: [Screen]) {
        hideTask?.cancel()
        hideTask = nil

        let nsScreens = NSScreen.screens
        guard !nsScreens.isEmpty else { return }

        let fallbackScreen = FloatingPanel.screenInUse()
        let fallbackIdx = nsScreens.firstIndex(where: { $0 == fallbackScreen }) ?? 0
        let displays = nsScreens.map { ScreenFrame(name: $0.localizedName, frame: $0.frame) }
        let targetIdx = DesktopSwitchHUD.targetDisplayIndex(
            forScreenId: state.screenId,
            screens: screens,
            displays: displays,
            fallbackIndex: fallbackIdx
        ) ?? fallbackIdx
        let targetScreen = nsScreens[min(max(0, targetIdx), nsScreens.count - 1)]

        let host = NSHostingView(rootView: DesktopSwitchHUDView(state: state))
        let size = host.fittingSize
        let origin = panelOrigin(for: size, on: targetScreen)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        let p: FloatingPanel
        let alreadyVisible: Bool
        if let existing = panel {
            p = existing
            alreadyVisible = p.isVisible && p.alphaValue > 0.05
            p.contentView = host
            p.setFrame(NSRect(origin: origin, size: size), display: true)
        } else {
            p = FloatingPanel(size: size)
            p.allowsKey = false
            p.ignoresMouseEvents = true
            p.contentView = host
            p.setFrame(NSRect(origin: origin, size: size), display: false)
            panel = p
            alreadyVisible = false
        }

        if reduceMotion || alreadyVisible {
            p.alphaValue = 1
            p.orderFrontRegardless()
        } else {
            p.alphaValue = 0
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                p.animator().alphaValue = 1
            }
        }

        DiagLog.shared.debug("hud", state.debugLogMessage)

        let holdMs = Int(DesktopSwitchHUD.displayDurationSeconds * 1000)
        hideTask = Task {
            try? await Task.sleep(for: .milliseconds(holdMs))
            guard !Task.isCancelled else { return }
            hide(animated: true)
        }
    }

    static func hide(animated: Bool = true) {
        hideTask?.cancel()
        hideTask = nil
        guard let p = panel else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !animated || reduceMotion {
            panel = nil
            p.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            p.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in
                // Only order out if a new switch hasn't revived the panel during the fade.
                guard hideTask == nil else { return }
                p.orderOut(nil)
                if panel === p { panel = nil }
            }
        })
    }

    private static func panelOrigin(for size: NSSize, on screen: NSScreen) -> NSPoint {
        let f = screen.visibleFrame
        return NSPoint(
            x: round(f.midX - size.width / 2),
            y: round(f.minY + 34)
        )
    }
}

private struct DesktopSwitchHUDView: View {
    let state: DesktopSwitchHUDState

    private var useCompactDots: Bool {
        state.desktops.count > 10
    }

    var body: some View {
        VStack(spacing: 8) {
            if state.desktops.count > 1 {
                HStack(spacing: useCompactDots ? 6 : 5) {
                    ForEach(state.desktops) { item in
                        desktopIndicator(item)
                    }
                }
            }

            HStack(spacing: 10) {
                Text(state.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if state.apps.isEmpty {
                    Text("Empty")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 5) {
                        ForEach(state.apps) { app in
                            Image(nsImage: AppIcons.icon(bundleId: app.bundleId))
                                .resizable()
                                .interpolation(.high)
                                .frame(width: 18, height: 18)
                        }
                        if state.overflowAppCount > 0 {
                            Text("+\(state.overflowAppCount)")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.08)))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .fixedSize()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.primary.opacity(0.10), lineWidth: 1)
        )
        .padding(12) // room for the soft window shadow
    }

    @ViewBuilder
    private func desktopIndicator(_ item: DesktopSwitchHUDItem) -> some View {
        if useCompactDots {
            Circle()
                .fill(item.isCurrent ? Color.accentColor : Color.primary.opacity(item.hasWindows ? 0.35 : 0.16))
                .frame(width: item.isCurrent ? 9 : 7, height: item.isCurrent ? 9 : 7)
        } else {
            Text(item.id)
                .font(.system(size: 11, weight: item.isCurrent ? .semibold : .medium, design: .rounded))
                .foregroundStyle(item.isCurrent ? Color.white : (item.hasWindows ? Color.primary : Color.secondary))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .frame(minWidth: 22)
                .background(
                    Capsule().fill(
                        item.isCurrent
                            ? Color.accentColor
                            : Color.primary.opacity(item.hasWindows ? 0.11 : 0.05)
                    )
                )
        }
    }
}
