import AppKit
import CompanionCore
import SwiftUI

/// SwiftUI has its own `Window`.
typealias AeroWindow = CompanionCore.Window

@MainActor
enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(bundleId: String?) -> NSImage {
        guard let bundleId else { return generic }
        if let hit = cache[bundleId] { return hit }
        let image: NSImage
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            image = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            image = generic
        }
        cache[bundleId] = image
        return image
    }

    private static let generic = NSWorkspace.shared.icon(for: .applicationBundle)
}

/// One window: app icon, name, title. Click focuses it; drag moves it.
struct WindowChip: View {
    let window: AeroWindow
    let compact: Bool
    let isFocused: Bool
    let onFocus: () -> Void
    let onDrop: (DropHit) -> Void
    /// Where the right-click menu can send this window; nil for the preview that follows a drag.
    var targets: MoveTargets?

    @Environment(MapDrag.self) private var drag

    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .padding(.horizontal, compact ? 3 : 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(stroke, lineWidth: isFocused ? 1 : 0.5)
            )
            .scaleEffect(hovering ? 1.03 : 1)
            .shadow(color: .black.opacity(hovering ? 0.20 : 0), radius: hovering ? 4 : 0, y: hovering ? 2 : 0)
            .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.3), value: hovering)
            .onHover { hovering = $0 }
            .opacity(drag.windowId == window.id ? 0.35 : 1)
            .contentShape(Rectangle())
            // One gesture for click and drag: DragTracker tells them apart (a few points of jitter is a click).
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(MapDrag.space))
                    .onChanged { drag.changed(window: window.id, start: $0.startLocation, to: $0.location) }
                    .onEnded { value in
                        switch drag.ended(at: value.location) {
                        // A control-click opens the context menu; it is not a click on the window.
                        case .tapped: if !NSEvent.modifierFlags.contains(.control) { onFocus() }
                        case .dropped(let hit): if let hit { onDrop(hit) }
                        case .none: break
                        }
                    }
            )
            .contextMenu {
                if let targets, !targets.isEmpty { MoveMenuItems(targets: targets, onPick: onDrop) }
            }
            .accessibilityAction { onFocus() }
            .modifier(MoveAccessibilityActions(targets: targets, onPick: onDrop))
            .help("\(window.appName) — \(window.title)")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(window.appName), \(window.title)")
            .accessibilityHint("Click to go to this window. Drag to another desktop to move it, or use the actions to move it.")
    }

    private var fill: Color {
        if isFocused { return Color.accentColor.opacity(0.22) }
        return Color.primary.opacity(hovering ? 0.11 : 0.06)
    }

    private var stroke: Color {
        if isFocused { return Color.accentColor.opacity(0.55) }
        return Color.primary.opacity(hovering ? 0.14 : 0.07)
    }

    @ViewBuilder private var content: some View {
        if compact {
            Image(nsImage: AppIcons.icon(bundleId: window.bundleId))
                .resizable().frame(width: 18, height: 18)
        } else {
            HStack(spacing: 6) {
                Image(nsImage: AppIcons.icon(bundleId: window.bundleId))
                    .resizable().frame(width: 16, height: 16)
                Text(window.appName).font(.system(size: 11, weight: .medium)).lineLimit(1)
                if !window.title.isEmpty {
                    Text(window.title).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
    }

    var preview: some View {
        HStack(spacing: 6) {
            Image(nsImage: AppIcons.icon(bundleId: window.bundleId)).resizable().frame(width: 20, height: 20)
            Text(window.appName).font(.system(size: 12, weight: .medium))
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(radius: 8, y: 4)
    }
}
