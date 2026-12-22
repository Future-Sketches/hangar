/// Lifecycle of the Overview overlay: hold-to-peek with release-to-close, plus quick-tap toggle
/// and deferred closing when the user releases the key while mid-drag.
public enum OverviewPhase: Equatable, Sendable {
    case closed
    case holding(since: Double, didAct: Bool)
    case closingAfterDrag
    case toggled
}

public enum OverviewEffect: Equatable, Sendable {
    case none
    case open
    case close
    case cancelDrag
    case cancelEditing
}

public struct OverviewSession: Equatable, Sendable {
    /// Shorter than this (with no drag) counts as a tap and leaves the overview open until dismissed.
    public static let holdThreshold: Double = 0.30

    public private(set) var phase: OverviewPhase = .closed
    public private(set) var isDragging: Bool = false
    public private(set) var isEditingText: Bool = false

    public var isOpen: Bool { phase != .closed }

    public init() {}

    public mutating func setEditingText(_ editing: Bool) {
        guard isOpen else { isEditingText = false; return }
        isEditingText = editing
    }

    public mutating func hotkeyPressed(at now: Double) -> OverviewEffect {
        switch phase {
        case .closed:
            phase = .holding(since: now, didAct: false)
            return .open
        case .toggled:
            phase = .closed
            isDragging = false
            isEditingText = false
            return .close
        case .holding, .closingAfterDrag:
            return .none
        }
    }

    public mutating func hotkeyReleased(at now: Double) -> OverviewEffect {
        guard case .holding(let since, let didAct) = phase else { return .none }
        if isDragging {
            phase = .closingAfterDrag
            return .none
        }
        if isEditingText {
            phase = .toggled
            return .none
        }
        if didAct || (now - since) >= Self.holdThreshold {
            phase = .closed
            return .close
        }
        phase = .toggled
        return .none
    }

    public mutating func openToggled() -> OverviewEffect {
        guard phase == .closed else { return .none }
        phase = .toggled
        return .open
    }

    public mutating func toggleFromMenu() -> OverviewEffect {
        if phase == .closed {
            phase = .toggled
            return .open
        }
        phase = .closed
        isDragging = false
        isEditingText = false
        return .close
    }

    public mutating func dragBegan() {
        guard isOpen else { return }
        isDragging = true
        if case .holding(let since, _) = phase {
            phase = .holding(since: since, didAct: true)
        }
    }

    public mutating func dragEnded() -> OverviewEffect {
        isDragging = false
        guard phase == .closingAfterDrag else { return .none }
        phase = .closed
        return .close
    }

    public mutating func pickedTarget() -> OverviewEffect {
        guard isOpen else { return .none }
        phase = .closed
        isDragging = false
        isEditingText = false
        return .close
    }

    public mutating func escapePressed() -> OverviewEffect {
        guard isOpen else { return .none }
        if isEditingText {
            isEditingText = false
            return .cancelEditing
        }
        if isDragging {
            isDragging = false
            if phase == .closingAfterDrag { phase = .toggled }
            return .cancelDrag
        }
        phase = .closed
        return .close
    }

    public mutating func backdropClicked() -> OverviewEffect {
        guard isOpen, !isDragging else { return .none }
        if isEditingText {
            isEditingText = false
            return .cancelEditing
        }
        phase = .closed
        return .close
    }

    public mutating func forceClose() {
        phase = .closed
        isDragging = false
        isEditingText = false
    }

    /// Resolves a desktop number key (`1`–`9`) to a matching desktop id while Overview is open and idle.
    public func desktopId(forKeyCharacter char: String, in snapshot: Snapshot) -> String? {
        guard isOpen, !isDragging, !isEditingText,
              char.count == 1, let first = char.first, first >= "1", first <= "9" else {
            return nil
        }
        return snapshot.screens.lazy.flatMap(\.desktops).first(where: { $0.id == char })?.id
    }
}
