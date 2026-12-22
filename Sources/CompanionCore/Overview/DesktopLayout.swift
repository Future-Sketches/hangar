import CoreGraphics
import Foundation

/// Live window frame in top-down Quartz display coordinates (from `AXUIElement` when Accessibility
/// is granted, merged with `CGWindowListCopyWindowInfo` fallback).
public struct WindowBoundsInfo: Equatable, Sendable {
    public let windowId: Int
    public let frame: CGRect
    public let isMinimized: Bool

    public init(windowId: Int, frame: CGRect, isMinimized: Bool = false) {
        self.windowId = windowId
        self.frame = frame
        self.isMinimized = isMinimized
    }
}

/// Physical display frame in top-down Quartz coordinates (`CGDisplayBounds`).
public struct DisplayBoundsInfo: Equatable, Sendable {
    public let name: String
    public let frame: CGRect
    public let isMain: Bool

    public init(name: String, frame: CGRect, isMain: Bool = false) {
        self.name = name
        self.frame = frame
        self.isMain = isMain
    }
}

/// How accurate a desktop miniature's window rectangles are.
public enum LayoutSource: Equatable, Sendable {
    /// Measured live on a currently visible desktop.
    case live
    /// Reused from the last time this desktop was visible in the current session (same windows & root layout).
    case cached
    /// Estimated from AeroSpace's root/window layout metadata and relative window sizes (never-visited hidden desktop).
    case schematic
}

/// One window rectangle inside a desktop miniature, normalized to `(0...1, 0...1)`.
public struct MiniWindowTile: Equatable, Sendable, Identifiable {
    public var id: Int { windowId }
    public let windowId: Int
    public let rect: CGRect
    public let isFloating: Bool
    public let isAccordion: Bool
    public let isFullscreen: Bool
    public let zIndex: Int

    public init(
        windowId: Int,
        rect: CGRect,
        isFloating: Bool = false,
        isAccordion: Bool = false,
        isFullscreen: Bool = false,
        zIndex: Int = 0
    ) {
        self.windowId = windowId
        self.rect = rect
        self.isFloating = isFloating
        self.isAccordion = isAccordion
        self.isFullscreen = isFullscreen
        self.zIndex = zIndex
    }
}

/// Miniature layout for one desktop card in the Overview.
public struct DesktopMiniLayout: Equatable, Sendable {
    public let desktopId: String
    public let source: LayoutSource
    public let aspectRatio: CGFloat
    public let tiles: [MiniWindowTile]

    public init(desktopId: String, source: LayoutSource, aspectRatio: CGFloat, tiles: [MiniWindowTile]) {
        self.desktopId = desktopId
        self.source = source
        self.aspectRatio = aspectRatio
        self.tiles = tiles
    }

    public func tile(for windowId: Int) -> MiniWindowTile? {
        tiles.first { $0.windowId == windowId }
    }

    /// Returns window IDs whose text labels should be suppressed because a higher-zIndex window
    /// overlaps them in the miniature (for example, a floating window sitting over a tiled window).
    /// Adjacent non-overlapping tiles share only an edge and never occlude each other.
    public func occludedLabelWindowIds(ignoring draggedWindowId: Int? = nil) -> Set<Int> {
        let ordered = tiles
            .filter { $0.windowId != draggedWindowId }
            .sorted { $0.zIndex != $1.zIndex ? $0.zIndex < $1.zIndex : $0.windowId < $1.windowId }
        guard ordered.count > 1 else { return [] }

        var occluded = Set<Int>()
        for i in 0..<(ordered.count - 1) {
            let lower = ordered[i]
            for j in (i + 1)..<ordered.count {
                let upper = ordered[j]
                let inter = lower.rect.intersection(upper.rect)
                if !inter.isNull && inter.width > 0.01 && inter.height > 0.01 {
                    occluded.insert(lower.windowId)
                    break
                }
            }
        }
        return occluded
    }
}

/// Controls the one-time, non-modal Accessibility permission banner shown inside Overview (never at launch).
public struct AccessibilityPromptState: Equatable, Sendable {
    public static let reason =
        "Allow Accessibility so Hangar can read exact window sizes and positions across desktops."

    public private(set) var dismissed: Bool

    public init(dismissed: Bool = false) {
        self.dismissed = dismissed
    }

    public func shouldShowBanner(isTrusted: Bool) -> Bool {
        !isTrusted && !dismissed
    }

    public mutating func dismiss() {
        dismissed = true
    }
}

/// Computes proportional miniature layouts for every desktop in a `Snapshot` and caches the real
/// normalized geometry of visible desktops so they stay accurate after switching away.
public struct DesktopLayoutCache: Equatable, Sendable {
    private struct Entry: Equatable, Sendable {
        let windowIds: Set<Int>
        let rootLayout: ContainerLayout?
        let tiles: [MiniWindowTile]
    }

    private var entries: [String: Entry] = [:]

    public init() {}

    public mutating func update(
        snapshot: Snapshot,
        windowBounds: [Int: WindowBoundsInfo],
        displayBounds: [DisplayBoundsInfo]
    ) -> [String: DesktopMiniLayout] {
        let monitorFrames = pairDisplays(screens: snapshot.screens, displays: displayBounds)
        var out: [String: DesktopMiniLayout] = [:]

        for screen in snapshot.screens {
            let monFrame = monitorFrames[screen.id]
            let aspect = clampedAspect(of: monFrame)
            for desktop in screen.desktops {
                if desktop.windows.isEmpty {
                    entries.removeValue(forKey: desktop.id)
                    out[desktop.id] = DesktopMiniLayout(
                        desktopId: desktop.id,
                        source: desktop.isVisible ? .live : .schematic,
                        aspectRatio: aspect,
                        tiles: []
                    )
                    continue
                }

                if desktop.isVisible, let monFrame, monFrame.width > 0, monFrame.height > 0,
                   let liveTiles = liveTiles(for: desktop, in: monFrame, bounds: windowBounds) {
                    entries[desktop.id] = Entry(
                        windowIds: Set(desktop.windows.map(\.id)),
                        rootLayout: desktop.rootLayout,
                        tiles: liveTiles
                    )
                    out[desktop.id] = DesktopMiniLayout(
                        desktopId: desktop.id,
                        source: .live,
                        aspectRatio: aspect,
                        tiles: liveTiles
                    )
                    continue
                }

                let currentIds = Set(desktop.windows.map(\.id))
                if !desktop.isVisible,
                   let cached = entries[desktop.id],
                   cached.windowIds == currentIds,
                   layoutsCompatible(cached.rootLayout, desktop.rootLayout) {
                    out[desktop.id] = DesktopMiniLayout(
                        desktopId: desktop.id,
                        source: .cached,
                        aspectRatio: aspect,
                        tiles: cached.tiles
                    )
                    continue
                }

                let schematic = synthesizeSchematic(
                    desktop: desktop,
                    aspectRatio: aspect,
                    bounds: windowBounds
                )
                out[desktop.id] = DesktopMiniLayout(
                    desktopId: desktop.id,
                    source: .schematic,
                    aspectRatio: aspect,
                    tiles: schematic
                )
            }
        }
        return out
    }

    private func layoutsCompatible(_ a: ContainerLayout?, _ b: ContainerLayout?) -> Bool {
        guard let a, let b else { return true }
        return a == b
    }

    private func clampedAspect(of frame: CGRect?) -> CGFloat {
        guard let frame, frame.width > 0, frame.height > 0 else { return 16.0 / 10.0 }
        return min(2.2, max(0.55, frame.width / frame.height))
    }

    /// Pairs AeroSpace screens to Quartz `DisplayBoundsInfo` left-to-right (matching `OverviewLayout.assign`).
    private func pairDisplays(screens: [Screen], displays: [DisplayBoundsInfo]) -> [Int: CGRect] {
        DisplayBoundsPairing.pair(screens: screens, displays: displays)
    }

    /// Extracts normalized on-screen tiles for a visible desktop; returns nil if no window has valid
    /// on-screen bounds inside `monitorFrame` (e.g. off-screen hide corner or empty bounds map).
    private func liveTiles(
        for desktop: Desktop,
        in monitorFrame: CGRect,
        bounds: [Int: WindowBoundsInfo]
    ) -> [MiniWindowTile]? {
        var measured: [(window: Window, rect: CGRect)] = []
        var missing: [Window] = []

        for w in desktop.windows {
            guard let info = bounds[w.id], !info.isMinimized, info.frame.width > 1, info.frame.height > 1 else {
                missing.append(w)
                continue
            }
            let inter = info.frame.intersection(monitorFrame)
            let area = info.frame.width * info.frame.height
            let interArea = inter.isNull ? 0 : inter.width * inter.height
            guard !inter.isNull, inter.width >= 20, inter.height >= 20, interArea / max(1, area) >= 0.25 else {
                missing.append(w)
                continue
            }
            let nx = clamp((inter.minX - monitorFrame.minX) / monitorFrame.width, 0, 0.94)
            let ny = clamp((inter.minY - monitorFrame.minY) / monitorFrame.height, 0, 0.94)
            let nw = clamp(inter.width / monitorFrame.width, 0.06, 1 - nx)
            let nh = clamp(inter.height / monitorFrame.height, 0.06, 1 - ny)
            measured.append((w, CGRect(x: nx, y: ny, width: nw, height: nh)))
        }

        guard !measured.isEmpty else { return nil }

        // Stable order: tiled top-left to bottom-right, then fullscreen, then floating on top.
        let tiledMeasured = measured
            .filter { $0.window.layout?.isFloating != true && !$0.window.isFullscreen }
            .sorted { ($0.rect.minY, $0.rect.minX, $0.window.id) < ($1.rect.minY, $1.rect.minX, $1.window.id) }
        let fullMeasured = measured.filter { $0.window.isFullscreen }
        let floatMeasured = measured
            .filter { $0.window.layout?.isFloating == true && !$0.window.isFullscreen }
            .sorted { $0.window.id < $1.window.id }

        var tiles: [MiniWindowTile] = []
        for (i, item) in tiledMeasured.enumerated() {
            tiles.append(MiniWindowTile(
                windowId: item.window.id,
                rect: item.rect,
                isFloating: false,
                isAccordion: item.window.layout?.isAccordion == true,
                isFullscreen: false,
                zIndex: i
            ))
        }
        for (i, item) in fullMeasured.enumerated() {
            tiles.append(MiniWindowTile(
                windowId: item.window.id,
                rect: item.rect,
                isFloating: false,
                isAccordion: false,
                isFullscreen: true,
                zIndex: 50 + i
            ))
        }
        for (i, item) in floatMeasured.enumerated() {
            tiles.append(MiniWindowTile(
                windowId: item.window.id,
                rect: item.rect,
                isFloating: true,
                isAccordion: false,
                isFullscreen: false,
                zIndex: 100 + i
            ))
        }

        // Any unmeasured windows (e.g. minimized) appear as compact floating badges in the bottom-right.
        for (i, w) in missing.enumerated() {
            let offset = CGFloat(i) * 0.04
            tiles.append(MiniWindowTile(
                windowId: w.id,
                rect: CGRect(x: max(0.08, 0.62 - offset), y: max(0.08, 0.66 - offset), width: 0.32, height: 0.26),
                isFloating: w.layout?.isFloating == true,
                isAccordion: w.layout?.isAccordion == true,
                isFullscreen: w.isFullscreen,
                zIndex: 150 + i
            ))
        }
        return tiles
    }

    /// Synthesizes a clean proportional layout from AeroSpace's root/window layout metadata plus
    /// relative window sizes (available from AXSize/CG bounds even when hidden off-screen).
    private func synthesizeSchematic(
        desktop: Desktop,
        aspectRatio: CGFloat,
        bounds: [Int: WindowBoundsInfo]
    ) -> [MiniWindowTile] {
        let fullscreen = desktop.windows.filter(\.isFullscreen)
        let floating = desktop.windows.filter { $0.layout?.isFloating == true && !$0.isFullscreen }
        let tiled = desktop.windows.filter { $0.layout?.isFloating != true && !$0.isFullscreen }

        var tiles: [MiniWindowTile] = []

        if !tiled.isEmpty {
            let layout = effectiveLayout(for: desktop, tiled: tiled, aspectRatio: aspectRatio)
            switch layout {
            case .hTiles:
                let weights = normalizedWeights(for: tiled, horizontal: true, bounds: bounds)
                var x: CGFloat = 0
                for (i, (w, share)) in zip(tiled, weights).enumerated() {
                    let width = (i == tiled.count - 1) ? max(0.05, 1 - x) : share
                    tiles.append(MiniWindowTile(
                        windowId: w.id,
                        rect: CGRect(x: x, y: 0, width: width, height: 1),
                        isAccordion: w.layout?.isAccordion == true,
                        zIndex: i
                    ))
                    x += width
                }
            case .vTiles:
                let weights = normalizedWeights(for: tiled, horizontal: false, bounds: bounds)
                var y: CGFloat = 0
                for (i, (w, share)) in zip(tiled, weights).enumerated() {
                    let height = (i == tiled.count - 1) ? max(0.05, 1 - y) : share
                    tiles.append(MiniWindowTile(
                        windowId: w.id,
                        rect: CGRect(x: 0, y: y, width: 1, height: height),
                        isAccordion: w.layout?.isAccordion == true,
                        zIndex: i
                    ))
                    y += height
                }
            case .hAccordion:
                let n = tiled.count
                let step: CGFloat = n > 1 ? min(0.08, 0.36 / CGFloat(n - 1)) : 0
                let cardW = max(0.4, 1 - step * CGFloat(n - 1))
                for (i, w) in tiled.enumerated() {
                    tiles.append(MiniWindowTile(
                        windowId: w.id,
                        rect: CGRect(x: step * CGFloat(i), y: 0, width: cardW, height: 1),
                        isAccordion: true,
                        zIndex: i
                    ))
                }
            case .vAccordion:
                let n = tiled.count
                let step: CGFloat = n > 1 ? min(0.10, 0.40 / CGFloat(n - 1)) : 0
                let cardH = max(0.4, 1 - step * CGFloat(n - 1))
                for (i, w) in tiled.enumerated() {
                    tiles.append(MiniWindowTile(
                        windowId: w.id,
                        rect: CGRect(x: 0, y: step * CGFloat(i), width: 1, height: cardH),
                        isAccordion: true,
                        zIndex: i
                    ))
                }
            case .other:
                let share = 1.0 / CGFloat(tiled.count)
                for (i, w) in tiled.enumerated() {
                    tiles.append(MiniWindowTile(
                        windowId: w.id,
                        rect: CGRect(x: share * CGFloat(i), y: 0, width: share, height: 1),
                        zIndex: i
                    ))
                }
            }
        }

        for (i, w) in fullscreen.enumerated() {
            tiles.append(MiniWindowTile(
                windowId: w.id,
                rect: CGRect(x: 0, y: 0, width: 1, height: 1),
                isFullscreen: true,
                zIndex: 50 + i
            ))
        }

        for (i, w) in floating.enumerated() {
            let (fw, fh) = floatingSize(for: w, bounds: bounds, aspectRatio: aspectRatio)
            let shift = CGFloat(i % 4) * 0.05
            let x = clamp((1 - fw) / 2 + shift - 0.025, 0.06, 0.94 - fw)
            let y = clamp((1 - fh) / 2 + shift - 0.025, 0.06, 0.94 - fh)
            tiles.append(MiniWindowTile(
                windowId: w.id,
                rect: CGRect(x: x, y: y, width: fw, height: fh),
                isFloating: true,
                zIndex: 100 + i
            ))
        }

        return tiles
    }

    private func effectiveLayout(for desktop: Desktop, tiled: [Window], aspectRatio: CGFloat) -> ContainerLayout {
        if let root = desktop.rootLayout { return root }
        if let first = tiled.compactMap(\.layout).first {
            switch first {
            case .hTiles: return .hTiles
            case .vTiles: return .vTiles
            case .hAccordion: return .hAccordion
            case .vAccordion: return .vAccordion
            case .floating, .other: break
            }
        }
        return aspectRatio < 1.0 ? .vTiles : .hTiles
    }

    private func normalizedWeights(
        for windows: [Window],
        horizontal: Bool,
        bounds: [Int: WindowBoundsInfo]
    ) -> [CGFloat] {
        guard windows.count > 1 else { return [1] }
        let raw: [CGFloat] = windows.map { w in
            guard let frame = bounds[w.id]?.frame else { return 1 }
            let dim = horizontal ? frame.width : frame.height
            return dim > 20 ? dim : 1
        }
        let total = raw.reduce(0, +)
        guard total > 0 else { return Array(repeating: 1 / CGFloat(windows.count), count: windows.count) }
        let minShare = min(0.20, 0.72 / CGFloat(windows.count))
        let floored = raw.map { max(minShare, $0 / total) }
        let sum = floored.reduce(0, +)
        return floored.map { $0 / sum }
    }

    private func floatingSize(
        for w: Window,
        bounds: [Int: WindowBoundsInfo],
        aspectRatio: CGFloat
    ) -> (CGFloat, CGFloat) {
        if let frame = bounds[w.id]?.frame, frame.width > 40, frame.height > 40 {
            let winAspect = frame.width / frame.height
            let rel = winAspect / max(0.5, aspectRatio)
            let base: CGFloat = 0.50
            let fw = clamp(base * sqrt(rel), 0.34, 0.68)
            let fh = clamp(base / sqrt(rel), 0.30, 0.64)
            return (fw, fh)
        }
        return (0.54, 0.48)
    }

    private func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        min(hi, max(lo, v))
    }
}
