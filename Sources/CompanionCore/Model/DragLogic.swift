import CoreGraphics

/// Tells a click from a drag. One pointer-down-to-up at a time. A click with a few points of jitter
/// is still a click, and a click never drops anything: the two outcomes are exclusive by construction.
public struct DragTracker: Sendable, Equatable {
    public enum Event: Equatable, Sendable {
        case none
        case began, moved
        case tapped
        case dropped(CGPoint)
    }

    /// Points the pointer must travel before a press becomes a drag.
    public static let threshold: CGFloat = 6

    private(set) public var dragging = false
    private var cancelled = false

    public init() {}

    public mutating func changed(start: CGPoint, to p: CGPoint) -> Event {
        if cancelled { return .none }
        if dragging { return .moved }
        guard hypot(p.x - start.x, p.y - start.y) >= Self.threshold else { return .none }
        dragging = true
        return .began
    }

    public mutating func ended(at p: CGPoint) -> Event {
        defer { dragging = false; cancelled = false }
        if cancelled { return .none }
        return dragging ? .dropped(p) : .tapped
    }

    /// Escape. Returns whether a drag was in flight. The rest of the press is ignored, up to the release.
    @discardableResult
    public mutating func cancel() -> Bool {
        guard dragging else { return false }
        dragging = false
        cancelled = true
        return true
    }
}

/// Scrolling a screen's list of desktops while a window is dragged, so desktops that are out of
/// sight can be reached.
public enum AutoScroll {
    public enum Edge: Equatable, Sendable { case top, bottom }

    public static let band: CGFloat = 28

    /// Pointer in the top or bottom band of a screen's visible list → the card to bring into view:
    /// the nearest one whose edge on that side is hidden. Nil when nothing is hidden there.
    public static func request(at point: CGPoint, region: CGRect, cards: [String: CGRect]) -> (id: String, edge: Edge)? {
        guard region.contains(point) else { return nil }
        let band = min(Self.band, region.height / 4)
        if point.y < region.minY + band {
            let hidden = cards.filter { $0.value.minY < region.minY - 1 }
            if let best = hidden.max(by: { $0.value.minY < $1.value.minY }) { return (best.key, .top) }
        } else if point.y > region.maxY - band {
            let hidden = cards.filter { $0.value.maxY > region.maxY + 1 }
            if let best = hidden.min(by: { $0.value.maxY < $1.value.maxY }) { return (best.key, .bottom) }
        }
        return nil
    }

    /// Hovering a card for a while: bring it fully into view if part of it is cut off.
    public static func needsReveal(card: CGRect, in region: CGRect) -> Bool {
        card.minY < region.minY - 1 || card.maxY > region.maxY + 1
    }
}
