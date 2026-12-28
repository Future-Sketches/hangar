import CoreGraphics

/// Where a dragged desktop card would land among its screen's cards.
public struct DesktopInsertion: Equatable, Sendable {
    /// Gap index in slot order: 0 = before the first card, `count` = after the last one.
    public let index: Int
    /// Card the insertion indicator hugs, and on which side.
    public let anchor: Int
    public let trailing: Bool
}

public struct DesktopReorderPlan: Equatable, Sendable {
    /// Old desktop id → slot that now holds its content. Only entries that change.
    public let mapping: [String: String]
    /// Window moves in slot order, then one focus action when a visible desktop moved.
    public let actions: [AeroAction]

    public var isEmpty: Bool { mapping.isEmpty }

    public var inverseMapping: [String: String] {
        Dictionary(uniqueKeysWithValues: mapping.map { ($0.value, $0.key) })
    }
}

/// Reordering the desktops of one screen: slot names stay put, content moves (like Mission Control).
public enum DesktopReorder {
    /// `moving` ends up at `toIndex` (0-based, in the final order); the desktops in between shift by one.
    /// Nil when `moving` is not one of `slots` or `toIndex` is out of range.
    public static func mapping(slots: [String], moving: String, toIndex: Int) -> [String: String]? {
        guard let from = slots.firstIndex(of: moving), slots.indices.contains(toIndex) else { return nil }
        var order = slots
        order.insert(order.remove(at: from), at: toIndex)
        var out: [String: String] = [:]
        for (slot, content) in zip(slots, order) where slot != content { out[content] = slot }
        return out
    }

    /// Plan for one screen's desktops. Stray desktops are neither movable nor slots.
    public static func plan(desktops: [Desktop], moving: String, toIndex: Int) -> DesktopReorderPlan? {
        let regular = desktops.filter { !$0.isStray }
        guard let mapping = mapping(slots: regular.map(\.id), moving: moving, toIndex: toIndex) else { return nil }
        return DesktopReorderPlan(mapping: mapping, actions: actions(for: mapping, in: regular))
    }

    /// Moves every window of each mapped desktop to its new slot, then focuses the slot that now
    /// holds the content of a visible desktop, if one moved.
    public static func actions(for mapping: [String: String], in desktops: [Desktop]) -> [AeroAction] {
        var out: [AeroAction] = []
        var focus: String?
        for desktop in desktops {
            guard let slot = mapping[desktop.id], slot != desktop.id else { continue }
            out += desktop.windows.map { .moveWindow($0.id, toWorkspace: slot) }
            if desktop.isVisible { focus = slot }
        }
        if let focus { out.append(.focusWorkspace(focus)) }
        return out
    }

    /// Final index of the moved desktop for a drop in gap `insertion`, dragged from index `from`.
    public static func destinationIndex(insertion: Int, from: Int) -> Int {
        insertion > from ? insertion - 1 : insertion
    }

    /// Gap under `point` for cards laid out in reading order (`frames` in slot order, rows top-aligned).
    public static func insertion(at point: CGPoint, frames: [CGRect]) -> DesktopInsertion? {
        guard !frames.isEmpty else { return nil }
        var rows: [Range<Int>] = []
        for i in frames.indices {
            if let last = rows.last, abs(frames[last.lowerBound].minY - frames[i].minY) < 2 {
                rows[rows.count - 1] = last.lowerBound..<(i + 1)
            } else {
                rows.append(i..<(i + 1))
            }
        }
        func distance(_ row: Range<Int>) -> CGFloat {
            let top = frames[row.lowerBound].minY
            let bottom = frames[row].map(\.maxY).max() ?? top
            return max(top - point.y, point.y - bottom, 0)
        }
        var row = rows[0]
        for candidate in rows.dropFirst() where distance(candidate) < distance(row) { row = candidate }
        let before = frames[row].filter { $0.midX < point.x }.count
        let index = row.lowerBound + before
        return before == 0
            ? DesktopInsertion(index: index, anchor: index, trailing: false)
            : DesktopInsertion(index: index, anchor: index - 1, trailing: true)
    }
}
