import AppKit
import CompanionCore
import SwiftUI

/// Proportional miniature canvas of a desktop's real (or cached/schematic) window layout.
/// Each window is drawn in its normalized rectangle inside a recessed display bezel frame.
struct OverviewMiniCanvas: View {
    let desktop: Desktop
    let layout: DesktopMiniLayout
    let panelFrame: CGRect
    let model: OverviewModel

    private var windowById: [Int: AeroWindow] {
        Dictionary(uniqueKeysWithValues: desktop.windows.map { ($0.id, $0) })
    }

    private var orderedTiles: [MiniWindowTile] {
        layout.tiles.sorted {
            $0.zIndex != $1.zIndex ? $0.zIndex < $1.zIndex : $0.windowId < $1.windowId
        }
    }

    var body: some View {
        let occludedLabels = layout.occludedLabelWindowIds(ignoring: model.drag.windowId)
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let gutter: CGFloat = 3

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.24))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                    )

                ForEach(orderedTiles) { tile in
                    if let window = windowById[tile.windowId] {
                        let rawW = tile.rect.width * w
                        let rawH = tile.rect.height * h
                        let insetX = min(gutter, max(0, (rawW - 24) / 2))
                        let insetY = min(gutter, max(0, (rawH - 22) / 2))
                        let tileW = max(24, rawW - insetX * 2)
                        let tileH = max(22, rawH - insetY * 2)
                        let tileX = tile.rect.minX * w + insetX
                        let tileY = tile.rect.minY * h + insetY

                        OverviewMiniWindowPane(
                            window: window,
                            tile: tile,
                            desktopId: desktop.id,
                            size: CGSize(width: tileW, height: tileH),
                            isFocused: window.id == model.focusedWindowId,
                            hideLabels: occludedLabels.contains(tile.windowId),
                            panelFrame: panelFrame,
                            model: model
                        )
                        .frame(width: tileW, height: tileH)
                        .offset(x: tileX, y: tileY)
                        .zIndex(Double(tile.zIndex))
                    }
                }
            }
            .padding(4)
            .frame(width: w, height: h, alignment: .topLeading)
        }
        .aspectRatio(layout.aspectRatio, contentMode: .fit)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .center)
    }
}

/// One proportional window pane inside `OverviewMiniCanvas`.
/// Supports click-to-focus, drag-to-swap (center on same desktop), drag-to-split (outer edge),
/// and drag across desktops/screens.
private struct OverviewMiniWindowPane: View {
    let window: AeroWindow
    let tile: MiniWindowTile
    let desktopId: String
    let size: CGSize
    let isFocused: Bool
    let hideLabels: Bool
    let panelFrame: CGRect
    let model: OverviewModel

    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var edgeTarget: Direction? {
        guard case .windowEdge(let id, _, let edge) = model.drag.target, id == window.id else { return nil }
        return edge
    }

    private var isSwapTarget: Bool {
        if case .windowSwap(let id, _) = model.drag.target, id == window.id { return true }
        return false
    }

    private var isBeingDragged: Bool { model.drag.windowId == window.id }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 7, style: .continuous) }

    private var fillColor: Color {
        if tile.isFloating {
            return Color(nsColor: .windowBackgroundColor)
        }
        if isSwapTarget { return Color.accentColor.opacity(0.26) }
        if isFocused { return Color.accentColor.opacity(0.22) }
        return Color(nsColor: .controlBackgroundColor).opacity(hovering ? 0.90 : 0.78)
    }

    private var floatingTintOverlay: Color {
        guard tile.isFloating else { return .clear }
        if isSwapTarget { return Color.accentColor.opacity(0.22) }
        if isFocused { return Color.accentColor.opacity(0.16) }
        return hovering ? Color.primary.opacity(0.05) : .clear
    }

    private var borderColor: Color {
        if isSwapTarget { return Color.accentColor }
        if isFocused { return Color.accentColor.opacity(0.85) }
        if tile.isFloating { return Color.white.opacity(0.32) }
        return Color.primary.opacity(hovering ? 0.28 : 0.16)
    }

    private var borderWidth: CGFloat {
        if isSwapTarget { return 2 }
        if isFocused { return 1.5 }
        return 1
    }

    var body: some View {
        ZStack {
            paneContent
                .padding(.horizontal, size.width < 90 ? 5 : 8)
                .padding(.vertical, size.height < 48 ? 4 : 7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if isSwapTarget {
                swapBadge
            }

            if let edge = edgeTarget {
                SplitEdgePreview(edge: edge)
                    .clipShape(shape)
            }
        }
        .background(shape.fill(fillColor))
        .overlay(shape.fill(floatingTintOverlay).allowsHitTesting(false))
        .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))
        .shadow(
            color: .black.opacity(tile.isFloating ? 0.34 : (hovering && !isBeingDragged ? 0.22 : 0.10)),
            radius: tile.isFloating ? 7 : (hovering ? 5 : 2),
            x: 0,
            y: tile.isFloating ? 3 : 1
        )
        .opacity(isBeingDragged ? 0.32 : 1)
        .scaleEffect(isSwapTarget ? 0.985 : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovering)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: edgeTarget)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isSwapTarget)
        .onHover { hovering = $0 }
        .contentShape(shape)
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(OverviewDrag.space))
                .onChanged { value in
                    model.drag.changed(
                        window: window.id,
                        desktop: desktopId,
                        isFloating: tile.isFloating,
                        startLocal: value.startLocation,
                        toLocal: value.location,
                        panelFrame: panelFrame
                    )
                }
                .onEnded { value in
                    switch model.drag.ended(atLocal: value.location, panelFrame: panelFrame) {
                    case .tapped:
                        if !NSEvent.modifierFlags.contains(.control) { model.onFocusWindow(window.id) }
                    case .dropped(let hit):
                        if let hit { model.onDrop(window.id, hit) }
                    case .none:
                        break
                    }
                }
        )
        .reportsOverviewFrame {
            model.drag.setWindowFrame(
                $0,
                windowId: window.id,
                desktop: desktopId,
                isFloating: tile.isFloating,
                panelFrame: panelFrame
            )
        }
        .help("\(window.appName)\(window.title.isEmpty ? "" : " — \(window.title)")\(tile.isFloating ? " (Floating)" : "")")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(window.appName)\(window.title.isEmpty ? "" : ", \(window.title)")")
        .accessibilityHint("Click to focus. Drag onto another window's center to swap, onto its edge to split, or onto another desktop to move.")
    }

    @ViewBuilder
    private var paneContent: some View {
        let iconSize: CGFloat = size.height < 48 || size.width < 92 ? 18 : (size.height >= 96 && size.width >= 140 ? 28 : 22)
        let showTitle = !hideLabels && size.height >= 66 && size.width >= 108 && !window.title.isEmpty
        let showBadges = size.width >= 88 && size.height >= 42

        if size.height >= 80 && size.width >= 100 {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Spacer(minLength: 0)
                    if showBadges { layoutBadges }
                }
                .frame(height: showBadges && hasBadge ? 14 : 0)

                Spacer(minLength: 0)
                if !hideLabels {
                    Image(nsImage: AppIcons.icon(bundleId: window.bundleId))
                        .resizable()
                        .frame(width: iconSize, height: iconSize)
                    Text(window.appName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if showTitle {
                        Text(window.title)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        } else {
            HStack(spacing: 6) {
                if !hideLabels {
                    Image(nsImage: AppIcons.icon(bundleId: window.bundleId))
                        .resizable()
                        .frame(width: iconSize, height: iconSize)
                    if size.width >= 58 {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(window.appName)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if showTitle {
                                Text(window.title)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                if showBadges { layoutBadges }
            }
        }
    }

    private var hasBadge: Bool {
        tile.isFloating || tile.isAccordion || tile.isFullscreen
    }

    @ViewBuilder
    private var layoutBadges: some View {
        if tile.isFloating {
            Image(systemName: "macwindow.on.rectangle")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .help("Floating window")
        } else if tile.isFullscreen {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .help("Fullscreen window")
        } else if tile.isAccordion {
            Image(systemName: "square.stack")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .help("Tabbed (accordion) stack")
        }
    }

    private var swapBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: 10, weight: .bold))
            if size.width >= 82 {
                Text("Swap")
                    .font(.system(size: 10.5, weight: .semibold))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.accentColor))
        .shadow(color: .black.opacity(0.28), radius: 4, y: 2)
        .allowsHitTesting(false)
    }
}

/// Proportional interior split-preview zone drawn inside a pane when hovering an outer edge for `join-with`.
/// Uses a clean half-pane highlight plus an interior hairline divider (never a one-sided border bar).
private struct SplitEdgePreview: View {
    let edge: Direction

    var body: some View {
        GeometryReader { geo in
            let horizontalSplit = (edge == .left || edge == .right)
            let w = horizontalSplit ? geo.size.width * 0.48 : geo.size.width
            let h = horizontalSplit ? geo.size.height : geo.size.height * 0.48

            ZStack(alignment: alignment) {
                Rectangle()
                    .fill(Color.accentColor.opacity(0.28))
                    .frame(width: w, height: h)
                    .overlay(alignment: innerDividerAlignment) {
                        Rectangle()
                            .fill(Color.accentColor)
                            .frame(width: horizontalSplit ? 2 : w, height: horizontalSplit ? h : 2)
                    }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: alignment)
        }
        .allowsHitTesting(false)
    }

    private var alignment: Alignment {
        switch edge {
        case .left: .leading
        case .right: .trailing
        case .up: .top
        case .down: .bottom
        }
    }

    private var innerDividerAlignment: Alignment {
        switch edge {
        case .left: .trailing
        case .right: .leading
        case .up: .bottom
        case .down: .top
        }
    }
}
