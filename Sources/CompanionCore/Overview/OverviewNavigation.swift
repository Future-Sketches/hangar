import CoreGraphics
import Foundation

/// One selectable desktop card in Overview with its global reading-order geometry and searchable metadata.
public struct OverviewNavTarget: Equatable, Sendable, Identifiable {
    public let id: String
    public let screenId: Int
    public let screenName: String
    public let displayIndex: Int
    /// Global geometry in top-down canvas coordinates (smaller `minY` is higher on screen).
    public let frame: CGRect
    public let isVisible: Bool
    public let label: String?
    public let appNames: [String]
    public let windowCount: Int

    public init(
        id: String,
        screenId: Int,
        screenName: String,
        displayIndex: Int,
        frame: CGRect,
        isVisible: Bool,
        label: String? = nil,
        appNames: [String] = [],
        windowCount: Int = 0
    ) {
        self.id = id
        self.screenId = screenId
        self.screenName = screenName
        self.displayIndex = displayIndex
        self.frame = frame
        self.isVisible = isVisible
        self.label = label
        self.appNames = appNames
        self.windowCount = windowCount
    }

    public var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
}

/// Keyboard input routed to `OverviewNavigator` while Overview is open and not inline-editing a text field.
public enum OverviewNavKey: Equatable, Sendable {
    case arrow(Direction)
    case tab(backward: Bool)
    case confirm
    case backspace
    case character(String)
}

/// Outcome of handling a key in `OverviewNavigator`.
public enum OverviewNavEffect: Equatable, Sendable {
    case ignored
    case selectionChanged(desktopId: String?)
    case activate(desktopId: String)
}

/// Pure keyboard navigation state machine for Overview across all connected screens.
public struct OverviewNavigator: Equatable, Sendable {
    public private(set) var targets: [OverviewNavTarget]
    public private(set) var selectedDesktopId: String?
    public private(set) var filterQuery: String = ""

    public init(
        targets: [OverviewNavTarget] = [],
        initialFocusedDesktopId: String? = nil
    ) {
        self.targets = Self.readingOrder(targets)
        self.selectedDesktopId = Self.pickInitialSelection(
            in: self.targets,
            focusedDesktopId: initialFocusedDesktopId
        )
    }

    /// Builds deterministic reading-order targets across all displays, using measured global frames when
    /// available and synthesizing display-relative grid geometry otherwise (so keys work immediately on open).
    public static func buildTargets(
        displays: [OverviewDisplay],
        labels: DesktopLabels = .empty,
        measuredFrames: [String: CGRect] = [:]
    ) -> [OverviewNavTarget] {
        let canvasBounds = OverviewCoords.canvasBounds(of: displays.map(\.frame))
        let sortedDisplays = displays.sorted { a, b in
            let ay = canvasBounds.maxY - a.frame.maxY
            let by = canvasBounds.maxY - b.frame.maxY
            // Displays that overlap vertically are ordered left-to-right; otherwise top-to-bottom.
            let yOverlap = min(ay + a.frame.height, by + b.frame.height) - max(ay, by)
            if yOverlap > min(a.frame.height, b.frame.height) * 0.25 {
                return a.frame.minX != b.frame.minX ? a.frame.minX < b.frame.minX : a.index < b.index
            }
            return ay != by ? ay < by : a.frame.minX < b.frame.minX
        }

        var out: [OverviewNavTarget] = []
        for display in sortedDisplays {
            let dispTop = canvasBounds.maxY - display.frame.maxY
            let dispLeft = display.frame.minX
            let screenCount = max(1, display.screens.count)
            let screenBandH = display.frame.height / CGFloat(screenCount)

            for (sIdx, screen) in display.screens.enumerated() {
                let cols = max(1, OverviewLayout.gridColumns(desktopCount: screen.desktops.count, size: display.frame.size))
                let rows = max(1, Int(ceil(Double(max(1, screen.desktops.count)) / Double(cols))))
                let cellW = max(100, (display.frame.width - 72) / CGFloat(cols))
                let cellH = max(80, (screenBandH - 120) / CGFloat(rows))

                for (dIdx, desktop) in screen.desktops.enumerated() {
                    let row = dIdx / cols
                    let col = dIdx % cols
                    let fallback = CGRect(
                        x: dispLeft + 36 + CGFloat(col) * cellW,
                        y: dispTop + CGFloat(sIdx) * screenBandH + 60 + CGFloat(row) * cellH,
                        width: cellW - 12,
                        height: cellH - 12
                    )
                    let frame = measuredFrames[desktop.id] ?? fallback
                    let apps = desktop.windows.map(\.appName).filter { !$0.isEmpty }
                    out.append(OverviewNavTarget(
                        id: desktop.id,
                        screenId: screen.id,
                        screenName: screen.name,
                        displayIndex: display.index,
                        frame: frame,
                        isVisible: desktop.isVisible,
                        label: labels.label(for: desktop.id),
                        appNames: apps,
                        windowCount: desktop.windows.count
                    ))
                }
            }
        }
        return readingOrder(out)
    }

    /// Updates targets (e.g. after a live snapshot refresh or frame measurement) while preserving selection.
    public mutating func update(
        targets newTargets: [OverviewNavTarget],
        fallbackFocusedDesktopId: String? = nil
    ) {
        targets = Self.readingOrder(newTargets)
        if let current = selectedDesktopId, targets.contains(where: { $0.id == current }) {
            if !filterQuery.isEmpty && !matchingDesktopIds.contains(current) {
                selectedDesktopId = rankedMatches().first?.id
            }
            return
        }
        selectedDesktopId = Self.pickInitialSelection(
            in: targets,
            focusedDesktopId: fallbackFocusedDesktopId
        )
    }

    public var isFiltering: Bool { !filterQuery.isEmpty }

    public var matchingTargets: [OverviewNavTarget] {
        guard !filterQuery.isEmpty else { return targets }
        let ids = Set(rankedMatches().map(\.id))
        return targets.filter { ids.contains($0.id) }
    }

    public var matchingDesktopIds: Set<String> {
        Set(matchingTargets.map(\.id))
    }

    public var selectedTarget: OverviewNavTarget? {
        guard let selectedDesktopId else { return nil }
        return targets.first { $0.id == selectedDesktopId }
    }

    public mutating func clearFilter() {
        filterQuery = ""
    }

    public mutating func select(desktopId: String) {
        if targets.contains(where: { $0.id == desktopId }) {
            selectedDesktopId = desktopId
        }
    }

    public mutating func handle(_ key: OverviewNavKey) -> OverviewNavEffect {
        switch key {
        case .arrow(let direction):
            return move(direction)
        case .tab(let backward):
            return moveScreen(backward: backward)
        case .confirm:
            guard let id = selectedDesktopId else { return .ignored }
            if !filterQuery.isEmpty && !matchingDesktopIds.contains(id) {
                guard let first = rankedMatches().first else { return .ignored }
                return .activate(desktopId: first.id)
            }
            return .activate(desktopId: id)
        case .backspace:
            guard !filterQuery.isEmpty else { return .ignored }
            filterQuery.removeLast()
            if filterQuery.isEmpty {
                if selectedDesktopId == nil {
                    selectedDesktopId = targets.first?.id
                }
            } else {
                selectedDesktopId = rankedMatches().first?.id
            }
            return .selectionChanged(desktopId: selectedDesktopId)
        case .character(let raw):
            guard raw.count == 1, let ch = raw.first else { return .ignored }
            // Digits 1–9 jump straight to that desktop when not mid-filter.
            if filterQuery.isEmpty, ch >= "1", ch <= "9" {
                if let target = targets.first(where: { $0.id == raw }) {
                    selectedDesktopId = target.id
                    return .activate(desktopId: target.id)
                }
                return .ignored
            }
            // Letters (and digits/hyphens once filtering) filter and jump by desktop label or app name.
            guard ch.isLetter || (!filterQuery.isEmpty && (ch.isNumber || ch == "-")) else {
                return .ignored
            }
            filterQuery.append(ch)
            let matches = rankedMatches()
            if let best = matches.first {
                selectedDesktopId = best.id
            } else {
                selectedDesktopId = nil
            }
            return .selectionChanged(desktopId: selectedDesktopId)
        }
    }

    /// Plain-language VoiceOver description of the currently selected desktop card.
    public static func voiceOverDescription(for target: OverviewNavTarget, labels: DesktopLabels = .empty) -> String {
        let title = labels.desktopTitle(for: target.id)
        let wins = target.windowCount == 0
            ? "empty"
            : (target.windowCount == 1 ? "1 window" : "\(target.windowCount) windows")
        var parts = [title, target.screenName, wins]
        if target.isVisible { parts.append("current") }
        let uniqueApps = Array(NSOrderedSet(array: target.appNames).compactMap { $0 as? String }.prefix(3))
        if !uniqueApps.isEmpty {
            parts.append(uniqueApps.joined(separator: ", "))
        }
        return parts.joined(separator: ", ")
    }

    // MARK: Internals

    private mutating func move(_ direction: Direction) -> OverviewNavEffect {
        let pool = matchingTargets
        guard !pool.isEmpty else { return .ignored }
        guard let currentId = selectedDesktopId,
              let current = pool.first(where: { $0.id == currentId })
        else {
            selectedDesktopId = pool.first?.id
            return .selectionChanged(desktopId: selectedDesktopId)
        }

        if let next = geometricNeighbor(from: current, direction: direction, in: pool) {
            selectedDesktopId = next.id
            return .selectionChanged(desktopId: next.id)
        }

        // For left/right, wrap cleanly in reading order across rows and screens.
        if direction == .right || direction == .left,
           let idx = pool.firstIndex(where: { $0.id == current.id }) {
            let nextIdx = direction == .right
                ? (idx + 1) % pool.count
                : (idx - 1 + pool.count) % pool.count
            let next = pool[nextIdx]
            if next.id != current.id {
                selectedDesktopId = next.id
                return .selectionChanged(desktopId: next.id)
            }
        }
        return .ignored
    }

    private mutating func moveScreen(backward: Bool) -> OverviewNavEffect {
        let pool = matchingTargets
        guard !pool.isEmpty else { return .ignored }
        var screenOrder: [Int] = []
        for t in pool where !screenOrder.contains(t.screenId) {
            screenOrder.append(t.screenId)
        }
        guard screenOrder.count > 1 else {
            // Single screen: Tab cycles forward/backward through desktops.
            return move(backward ? .left : .right)
        }
        let currentScreenId = selectedTarget?.screenId
        let currentIndex = currentScreenId.flatMap { screenOrder.firstIndex(of: $0) } ?? -1
        let nextIndex = backward
            ? (currentIndex <= 0 ? screenOrder.count - 1 : currentIndex - 1)
            : (currentIndex + 1) % screenOrder.count
        let targetScreenId = screenOrder[nextIndex]
        let onScreen = pool.filter { $0.screenId == targetScreenId }
        let pick = onScreen.first(where: \.isVisible) ?? onScreen.first
        guard let pick else { return .ignored }
        selectedDesktopId = pick.id
        return .selectionChanged(desktopId: pick.id)
    }

    private func geometricNeighbor(
        from current: OverviewNavTarget,
        direction: Direction,
        in pool: [OverviewNavTarget]
    ) -> OverviewNavTarget? {
        let c = current.center
        var best: (target: OverviewNavTarget, score: CGFloat)?

        for candidate in pool where candidate.id != current.id {
            let p = candidate.center
            let dx = p.x - c.x
            let dy = p.y - c.y

            let primary: CGFloat
            let cross: CGFloat
            switch direction {
            case .right:
                guard dx > 1 else { continue }
                primary = dx
                cross = abs(dy)
            case .left:
                guard dx < -1 else { continue }
                primary = -dx
                cross = abs(dy)
            case .down:
                guard dy > 1 else { continue }
                primary = dy
                cross = abs(dx)
            case .up:
                guard dy < -1 else { continue }
                primary = -dy
                cross = abs(dx)
            }

            // Strongly prefer cards aligned along the axis of movement (same row for left/right,
            // same column for up/down), while still crossing monitor boundaries smoothly.
            let crossWeight: CGFloat = (direction == .left || direction == .right) ? 3.0 : 2.5
            let sameScreenBonus: CGFloat = (candidate.screenId == current.screenId) ? 0 : 20
            let score = primary + cross * crossWeight + sameScreenBonus
            if best == nil || score < best!.score {
                best = (candidate, score)
            }
        }
        return best?.target
    }

    private func rankedMatches() -> [OverviewNavTarget] {
        let q = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return targets }

        var scored: [(index: Int, target: OverviewNavTarget, score: Int)] = []
        for (idx, target) in targets.enumerated() {
            var bestScore: Int?

            // 1. Desktop label match (highest priority).
            if let label = target.label, !label.isEmpty,
               let m = FuzzyMatcher.match(query: q, in: label) {
                let prefixBonus = label.lowercased().hasPrefix(q.lowercased()) ? 120 : 60
                bestScore = max(bestScore ?? Int.min, m.score + prefixBonus)
            }

            // 2. App name match on this desktop.
            for app in target.appNames {
                if let m = FuzzyMatcher.match(query: q, in: app) {
                    let prefixBonus = app.lowercased().hasPrefix(q.lowercased()) ? 40 : 0
                    bestScore = max(bestScore ?? Int.min, m.score + prefixBonus)
                }
            }

            // 3. Desktop ID match (for non-numeric workspace names like "code").
            if let m = FuzzyMatcher.match(query: q, in: target.id) {
                bestScore = max(bestScore ?? Int.min, m.score + 20)
            }

            if let score = bestScore {
                scored.append((idx, target, score))
            }
        }

        scored.sort {
            $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index
        }
        return scored.map(\.target)
    }

    private static func pickInitialSelection(
        in targets: [OverviewNavTarget],
        focusedDesktopId: String?
    ) -> String? {
        if let focusedDesktopId, targets.contains(where: { $0.id == focusedDesktopId }) {
            return focusedDesktopId
        }
        if let visible = targets.first(where: \.isVisible) {
            return visible.id
        }
        return targets.first?.id
    }

    /// Sorts targets in reading order across screens (by display reading order, then row-by-row top-to-bottom, left-to-right).
    private static func readingOrder(_ raw: [OverviewNavTarget]) -> [OverviewNavTarget] {
        // Group by screen, preserving left-to-right / top-to-bottom display order, then sort cards by row & column.
        let byScreen = Dictionary(grouping: raw, by: \.screenId)
        let orderedScreens = byScreen.values.sorted { a, b in
            let fa = unionFrame(a)
            let fb = unionFrame(b)
            let yOverlap = min(fa.maxY, fb.maxY) - max(fa.minY, fb.minY)
            if yOverlap > min(fa.height, fb.height) * 0.25 {
                return fa.minX != fb.minX ? fa.minX < fb.minX : (a.first?.screenId ?? 0) < (b.first?.screenId ?? 0)
            }
            return fa.minY != fb.minY ? fa.minY < fb.minY : fa.minX < fb.minX
        }
        return orderedScreens.flatMap { group in
            group.sorted { a, b in
                let rowTolerance = min(a.frame.height, b.frame.height) * 0.45
                if abs(a.center.y - b.center.y) > max(12, rowTolerance) {
                    return a.center.y < b.center.y
                }
                return a.center.x != b.center.x ? a.center.x < b.center.x : a.id.compare(b.id, options: .numeric) == .orderedAscending
            }
        }
    }

    private static func unionFrame(_ targets: [OverviewNavTarget]) -> CGRect {
        guard let first = targets.first else { return .zero }
        return targets.dropFirst().reduce(first.frame) { $0.union($1.frame) }
    }
}
