import CoreGraphics

/// One physical macOS display in the overview, paired with the AeroSpace screen(s) drawn on it.
public struct OverviewDisplay: Equatable, Sendable, Identifiable {
    public let index: Int
    public let name: String
    public let frame: CGRect
    public let screens: [Screen]

    public var id: Int { index }

    public init(index: Int, name: String, frame: CGRect, screens: [Screen]) {
        self.index = index
        self.name = name
        self.frame = frame
        self.screens = screens
    }
}

/// Maps AeroSpace's monitors onto physical `NSScreen`s for the per-screen overview panels,
/// and chooses readable desktop grid column counts for both landscape and portrait monitors.
public enum OverviewLayout {
    public static func assign(_ screens: [Screen], to displays: [ScreenFrame], primaryIndex: Int = 0) -> [OverviewDisplay] {
        guard !displays.isEmpty else { return [] }
        let indexed = displays.enumerated().map { (index: $0.offset, display: $0.element) }
        let usable = indexed.filter { $0.display.frame.width > 0 && $0.display.frame.height > 0 }
        func leftToRight(_ list: [(index: Int, display: ScreenFrame)]) -> [(index: Int, display: ScreenFrame)] {
            list.sorted { ($0.display.frame.minX, -$0.display.frame.maxY) < ($1.display.frame.minX, -$1.display.frame.maxY) }
        }

        var buckets: [Int: [Screen]] = [:]
        var matchedCount = 0
        for (name, group) in Dictionary(grouping: screens, by: \.name) {
            let candidates = leftToRight(usable.filter { $0.display.name == name })
            for (s, item) in zip(group.sorted { $0.id < $1.id }, candidates) {
                buckets[item.index, default: []].append(s)
                matchedCount += 1
            }
        }

        if matchedCount != screens.count {
            buckets = [:]
            if !screens.isEmpty, usable.count == screens.count {
                for (s, item) in zip(screens.sorted { $0.id < $1.id }, leftToRight(usable)) {
                    buckets[item.index] = [s]
                }
            } else {
                let target = min(max(0, primaryIndex), displays.count - 1)
                buckets[target] = screens
            }
        }

        return indexed.map { item in
            OverviewDisplay(index: item.index, name: item.display.name, frame: item.display.frame,
                            screens: buckets[item.index] ?? [])
        }
    }

    public static func gridColumns(desktopCount: Int, size: CGSize) -> Int {
        guard desktopCount > 1 else { return 1 }
        if size.height > size.width {
            return desktopCount <= 3 ? 1 : 2
        }
        switch desktopCount {
        case ...1: return 1
        case 2: return 2
        case 3: return 3
        case 4: return 2
        case 5...6: return 3
        default: return 4
        }
    }

    /// Generous card minimum height so desktops fill the middle of both landscape and portrait screens
    /// without shrinking into a thin top strip or overflowing.
    public static func cardMinHeight(desktopCount: Int, columns: Int, availableHeight: CGFloat) -> CGFloat {
        let floor: CGFloat = 180
        let ceiling: CGFloat = 460
        guard desktopCount > 0, columns > 0, availableHeight > 0 else { return floor }
        let rows = max(1, (desktopCount + columns - 1) / columns)
        let rowSpacing: CGFloat = 16
        let fillFraction: CGFloat = switch rows {
        case 1: 0.56
        case 2: 0.70
        default: 0.76
        }
        let usable = availableHeight * fillFraction - rowSpacing * CGFloat(rows - 1)
        let perRow = usable / CGFloat(rows)
        return min(ceiling, max(floor, perRow.rounded()))
    }
}

/// Converts between per-panel SwiftUI coordinates (origin top-left of that panel, y down),
/// unified top-down global coordinates across all displays, and AppKit screen coordinates (y up).
public enum OverviewCoords {
    public static func canvasBounds(of frames: [CGRect]) -> CGRect {
        guard let first = frames.first else { return .zero }
        return frames.dropFirst().reduce(first) { $0.union($1) }
    }

    public static func toGlobal(localPoint: CGPoint, panelFrame: CGRect, canvasMaxY: CGFloat) -> CGPoint {
        CGPoint(x: panelFrame.minX + localPoint.x, y: (canvasMaxY - panelFrame.maxY) + localPoint.y)
    }

    public static func toGlobal(localRect: CGRect, panelFrame: CGRect, canvasMaxY: CGFloat) -> CGRect {
        CGRect(origin: toGlobal(localPoint: localRect.origin, panelFrame: panelFrame, canvasMaxY: canvasMaxY),
               size: localRect.size)
    }

    public static func toLocal(globalPoint: CGPoint, panelFrame: CGRect, canvasMaxY: CGFloat) -> CGPoint {
        CGPoint(x: globalPoint.x - panelFrame.minX, y: globalPoint.y - (canvasMaxY - panelFrame.maxY))
    }

    public static func appKitToGlobal(_ point: CGPoint, canvasMaxY: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: canvasMaxY - point.y)
    }
}
