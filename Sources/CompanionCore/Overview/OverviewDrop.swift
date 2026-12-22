import CoreGraphics

public extension Direction {
    var opposite: Direction {
        switch self {
        case .left: .right
        case .right: .left
        case .up: .down
        case .down: .up
        }
    }
}

/// Where a dragged window would land in the overview.
/// - Same desktop: another tiled window's center swaps with it; its outer edge joins/splits with it.
/// - Cross desktop: another window's outer edge moves + joins; its center falls through to its desktop card.
public enum OverviewDropHit: Equatable, Sendable {
    case windowSwap(windowId: Int, desktop: String)
    case windowEdge(windowId: Int, desktop: String, edge: Direction)
    case desktop(String)
    case screen(Int)
}

public struct WindowDropBox: Equatable, Sendable {
    public let windowId: Int
    public let desktop: String
    public let rect: CGRect
    public let isFloating: Bool

    public init(windowId: Int, desktop: String, rect: CGRect, isFloating: Bool = false) {
        self.windowId = windowId
        self.desktop = desktop
        self.rect = rect
        self.isFloating = isFloating
    }
}

public enum OverviewHitTest {
    /// Returns which outer edge band of `rect` contains `point`, or nil when `point` is outside `rect`
    /// or inside its center interior.
    public static func edge(
        of point: CGPoint,
        in rect: CGRect,
        bandFraction: CGFloat = 0.28,
        minBand: CGFloat = 12,
        maxBand: CGFloat = 44
    ) -> Direction? {
        guard rect.width > 0, rect.height > 0, rect.contains(point) else { return nil }
        let bx = min(rect.width / 2, min(maxBand, max(minBand, rect.width * bandFraction)))
        let by = min(rect.height / 2, min(maxBand, max(minBand, rect.height * bandFraction)))

        let dLeft = point.x - rect.minX
        let dRight = rect.maxX - point.x
        let dTop = point.y - rect.minY
        let dBottom = rect.maxY - point.y

        var candidates: [(Direction, CGFloat)] = []
        if dLeft <= bx { candidates.append((.left, dLeft / rect.width)) }
        if dRight <= bx { candidates.append((.right, dRight / rect.width)) }
        if dTop <= by { candidates.append((.up, dTop / rect.height)) }
        if dBottom <= by { candidates.append((.down, dBottom / rect.height)) }
        return candidates.min(by: { $0.1 < $1.1 })?.0
    }

    /// Hit-tests unified global coordinates:
    /// - Another tiled window's outer edge → `.windowEdge`
    /// - Another tiled window's center on the same desktop (when `draggingDesktop` is set) → `.windowSwap`
    /// - Otherwise desktop card beats screen backdrop. The dragged window's own box is ignored.
    public static func hit(
        at point: CGPoint,
        dragging windowId: Int,
        draggingDesktop: String? = nil,
        draggingIsFloating: Bool = false,
        windows: [WindowDropBox],
        desktops: [String: CGRect],
        screens: [Int: CGRect]
    ) -> OverviewDropHit? {
        if !draggingIsFloating {
            for box in windows where box.windowId != windowId && !box.isFloating && box.rect.contains(point) {
                if let dir = edge(of: point, in: box.rect) {
                    return .windowEdge(windowId: box.windowId, desktop: box.desktop, edge: dir)
                }
                if let draggingDesktop, box.desktop == draggingDesktop {
                    return .windowSwap(windowId: box.windowId, desktop: box.desktop)
                }
            }
        }
        if let d = desktops.first(where: { $0.value.contains(point) }) { return .desktop(d.key) }
        if let s = screens.first(where: { $0.value.contains(point) }) { return .screen(s.key) }
        return nil
    }
}

/// Turns an overview drop into AeroSpace CLI actions, and describes the drop in plain English.
public enum OverviewDropPlanner {
    public static func actions(
        windowId: Int,
        onto hit: OverviewDropHit,
        in snapshot: Snapshot,
        layouts: [String: DesktopMiniLayout] = [:]
    ) -> [AeroAction] {
        switch hit {
        case .desktop(let d):
            return DropPlanner.action(payload: String(windowId), onDesktop: d, in: snapshot).map { [$0] } ?? []
        case .screen(let s):
            return DropPlanner.action(payload: String(windowId), onScreen: s, in: snapshot).map { [$0] } ?? []
        case .windowSwap(let targetId, let desktop):
            guard windowId != targetId, currentDesktop(of: windowId, in: snapshot) == desktop else { return [] }
            return planSwap(windowId: windowId, targetId: targetId, layout: layouts[desktop])
        case .windowEdge(let targetId, let desktop, let edge):
            guard windowId != targetId else { return [] }
            if currentDesktop(of: windowId, in: snapshot) == desktop {
                return planSameDesktopEdge(windowId: windowId, targetId: targetId, edge: edge, layout: layouts[desktop])
            }
            return [.moveWindow(windowId, toWorkspace: desktop), .joinWith(windowId, edge.opposite)]
        }
    }

    public static func label(for hit: OverviewDropHit, in snapshot: Snapshot) -> String? {
        switch hit {
        case .desktop(let d):
            return "Move to Desktop \(d)"
        case .screen(let s):
            let name = MoveTargets.screenTitles(snapshot.screens)[s] ?? "screen \(s)"
            return "Move to \(name)"
        case .windowSwap(let targetId, _):
            let app = window(id: targetId, in: snapshot)?.appName
            return app.map { "Swap with \($0)" } ?? "Swap windows"
        case .windowEdge(let targetId, _, let edge):
            let app = window(id: targetId, in: snapshot)?.appName
            switch edge {
            case .left: return app.map { "Put on the left of \($0)" } ?? "Put on the left"
            case .right: return app.map { "Put on the right of \($0)" } ?? "Put on the right"
            case .up: return app.map { "Put above \($0)" } ?? "Put above"
            case .down: return app.map { "Put below \($0)" } ?? "Put below"
            }
        }
    }

    private static func planSwap(
        windowId: Int,
        targetId: Int,
        layout: DesktopMiniLayout?
    ) -> [AeroAction] {
        guard let layout,
              let src = layout.tile(for: windowId),
              let dst = layout.tile(for: targetId),
              !src.isFloating, !dst.isFloating
        else {
            return [.swapDFS(windowId, next: true)]
        }

        let tiled = layout.tiles.filter { !$0.isFloating && !$0.isFullscreen }
        if tiled.count == 2 && layout.source == .schematic {
            return [.swapDFS(windowId, next: true)]
        }

        let dir = cardinalDirection(from: src.rect, to: dst.rect)
        let between = min(4, intermediateCount(from: src.rect, to: dst.rect, along: dir, in: tiled, excluding: [windowId, targetId]))
        if between == 0 {
            return [.swap(windowId, dir)]
        }
        return Array(repeating: AeroAction.swap(windowId, dir), count: between + 1)
            + Array(repeating: AeroAction.swap(targetId, dir.opposite), count: between)
    }

    private static func planSameDesktopEdge(
        windowId: Int,
        targetId: Int,
        edge: Direction,
        layout: DesktopMiniLayout?
    ) -> [AeroAction] {
        guard let layout,
              let src = layout.tile(for: windowId),
              let dst = layout.tile(for: targetId),
              !src.isFloating, !dst.isFloating
        else {
            return [.joinWith(windowId, edge.opposite)]
        }

        let neighborDir = cardinalDirection(from: src.rect, to: dst.rect)
        let neighborHorizontal = (neighborDir == .left || neighborDir == .right)
        let edgeHorizontal = (edge == .left || edge == .right)

        // Dropping onto the far side of a direct neighbor along the same axis swaps them across.
        if neighborHorizontal == edgeHorizontal {
            if edge == neighborDir {
                return [.swap(windowId, neighborDir)]
            }
            return [.joinWith(windowId, neighborDir)]
        }

        // Perpendicular split: AeroSpace's `join-with <dir>` places the dragged window first (top/left)
        // when `dir` is positive (.right / .down), and second (bottom/right) when negative (.left / .up).
        let aerospacesFirst = (neighborDir == .right || neighborDir == .down)
        let wantsFirst = (edge == .up || edge == .left)
        if aerospacesFirst == wantsFirst {
            return [.joinWith(windowId, neighborDir)]
        }
        return [.joinWith(windowId, neighborDir), .swap(windowId, edge)]
    }

    private static func cardinalDirection(from a: CGRect, to b: CGRect) -> Direction {
        let dx = b.midX - a.midX
        let dy = b.midY - a.midY
        if abs(dx) >= abs(dy) {
            return dx >= 0 ? .right : .left
        }
        return dy >= 0 ? .down : .up
    }

    private static func intermediateCount(
        from a: CGRect,
        to b: CGRect,
        along dir: Direction,
        in tiles: [MiniWindowTile],
        excluding: Set<Int>
    ) -> Int {
        tiles.filter { tile in
            guard !excluding.contains(tile.windowId) else { return false }
            let r = tile.rect
            switch dir {
            case .right:
                let overlap = min(r.maxY, max(a.maxY, b.maxY)) - max(r.minY, min(a.minY, b.minY))
                return r.midX > a.midX + 0.01 && r.midX < b.midX - 0.01 && overlap > 0.1
            case .left:
                let overlap = min(r.maxY, max(a.maxY, b.maxY)) - max(r.minY, min(a.minY, b.minY))
                return r.midX < a.midX - 0.01 && r.midX > b.midX + 0.01 && overlap > 0.1
            case .down:
                let overlap = min(r.maxX, max(a.maxX, b.maxX)) - max(r.minX, min(a.minX, b.minX))
                return r.midY > a.midY + 0.01 && r.midY < b.midY - 0.01 && overlap > 0.1
            case .up:
                let overlap = min(r.maxX, max(a.maxX, b.maxX)) - max(r.minX, min(a.minX, b.minX))
                return r.midY < a.midY - 0.01 && r.midY > b.midY + 0.01 && overlap > 0.1
            }
        }.count
    }

    private static func currentDesktop(of id: Int, in snapshot: Snapshot) -> String? {
        for s in snapshot.screens {
            for d in s.desktops where d.windows.contains(where: { $0.id == id }) { return d.id }
        }
        return nil
    }

    private static func window(id: Int, in snapshot: Snapshot) -> Window? {
        for s in snapshot.screens {
            for d in s.desktops {
                if let w = d.windows.first(where: { $0.id == id }) { return w }
            }
        }
        return nil
    }
}
