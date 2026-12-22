import Testing
@testable import CompanionCore

@Suite struct OverviewSessionTests {
    @Test func startsClosed() {
        let s = OverviewSession()
        #expect(!s.isOpen)
        #expect(s.phase == .closed)
        #expect(!s.isDragging)
    }

    @Test func holdThenReleaseOpensAndCloses() {
        var s = OverviewSession()
        #expect(s.hotkeyPressed(at: 10.0) == .open)
        #expect(s.isOpen)
        #expect(s.hotkeyReleased(at: 10.45) == .close)
        #expect(!s.isOpen)
    }

    @Test func quickTapWithoutDragSwitchesToToggledAndSecondPressCloses() {
        var s = OverviewSession()
        #expect(s.hotkeyPressed(at: 10.0) == .open)
        #expect(s.hotkeyReleased(at: 10.12) == .none)
        #expect(s.isOpen)
        #expect(s.phase == .toggled)
        #expect(s.hotkeyPressed(at: 12.0) == .close)
        #expect(!s.isOpen)
        // Releasing the closing press does nothing.
        #expect(s.hotkeyReleased(at: 12.1) == .none)
    }

    @Test func quickHoldWithADragClosesOnRelease() {
        var s = OverviewSession()
        #expect(s.hotkeyPressed(at: 10.0) == .open)
        s.dragBegan()
        #expect(s.dragEnded() == .none)
        // Even though total hold time was short, the user acted, so releasing closes.
        #expect(s.hotkeyReleased(at: 10.18) == .close)
        #expect(!s.isOpen)
    }

    @Test func releasingKeyMidDragDefersCloseUntilDragEnds() {
        var s = OverviewSession()
        #expect(s.hotkeyPressed(at: 10.0) == .open)
        s.dragBegan()
        #expect(s.isDragging)
        #expect(s.hotkeyReleased(at: 10.50) == .none)
        #expect(s.isOpen)
        #expect(s.phase == .closingAfterDrag)
        #expect(s.dragEnded() == .close)
        #expect(!s.isOpen)
        #expect(!s.isDragging)
    }

    @Test func keyRepeatWhileHoldingIsIgnored() {
        var s = OverviewSession()
        #expect(s.hotkeyPressed(at: 1.0) == .open)
        #expect(s.hotkeyPressed(at: 1.2) == .none)
        #expect(s.hotkeyPressed(at: 1.3) == .none)
        #expect(s.hotkeyReleased(at: 1.5) == .close)
    }

    @Test func escapeCancelsActiveDragFirstThenClosesOnSecondPress() {
        var s = OverviewSession()
        #expect(s.openToggled() == .open)
        s.dragBegan()
        #expect(s.escapePressed() == .cancelDrag)
        #expect(s.isOpen)
        #expect(!s.isDragging)
        #expect(s.escapePressed() == .close)
        #expect(!s.isOpen)
    }

    @Test func escapeDuringClosingAfterDragCancelsDragAndKeepsSessionClean() {
        var s = OverviewSession()
        #expect(s.hotkeyPressed(at: 0.0) == .open)
        s.dragBegan()
        #expect(s.hotkeyReleased(at: 0.5) == .none)
        #expect(s.escapePressed() == .cancelDrag)
        #expect(s.phase == .toggled)
        #expect(s.escapePressed() == .close)
    }

    @Test func pickingATargetOrClickingBackdropCloses() {
        var s = OverviewSession()
        #expect(s.openToggled() == .open)
        #expect(s.pickedTarget() == .close)
        #expect(!s.isOpen)
        #expect(s.pickedTarget() == .none)

        #expect(s.openToggled() == .open)
        s.dragBegan()
        #expect(s.backdropClicked() == .none) // never close mid-drag
        #expect(s.dragEnded() == .none)
        #expect(s.backdropClicked() == .close)
        #expect(!s.isOpen)
    }

    @Test func menuToggleOpensAndClosesAndForceCloseResets() {
        var s = OverviewSession()
        #expect(s.toggleFromMenu() == .open)
        #expect(s.phase == .toggled)
        #expect(s.toggleFromMenu() == .close)
        #expect(!s.isOpen)

        #expect(s.hotkeyPressed(at: 5.0) == .open)
        s.dragBegan()
        s.forceClose()
        #expect(!s.isOpen)
        #expect(!s.isDragging)
    }

    @Test func numberKeyResolvesDesktopWhenOpenAndNeverDuringDrag() {
        let snap = Snapshot(screens: [
            Screen(id: 1, name: "A", desktops: [
                Desktop(id: "1", isVisible: true, isStray: false, windows: []),
                Desktop(id: "2", isVisible: false, isStray: false, windows: []),
            ]),
            Screen(id: 2, name: "B", desktops: [
                Desktop(id: "5", isVisible: true, isStray: false, windows: []),
            ]),
        ])
        var s = OverviewSession()
        // Closed: never resolves.
        #expect(s.desktopId(forKeyCharacter: "2", in: snap) == nil)

        // Open: resolves known digit, ignores unknown digit and non-digits.
        _ = s.openToggled()
        #expect(s.desktopId(forKeyCharacter: "2", in: snap) == "2")
        #expect(s.desktopId(forKeyCharacter: "5", in: snap) == "5")
        #expect(s.desktopId(forKeyCharacter: "9", in: snap) == nil)
        #expect(s.desktopId(forKeyCharacter: "0", in: snap) == nil)
        #expect(s.desktopId(forKeyCharacter: "a", in: snap) == nil)

        // Drag active: never fires.
        s.dragBegan()
        #expect(s.desktopId(forKeyCharacter: "2", in: snap) == nil)
    }

    @Test func inlineTextEditingSuppressesNumberJumpAndCancelsOnEscapeFirst() {
        let snap = Snapshot(screens: [
            Screen(id: 1, name: "A", desktops: [
                Desktop(id: "2", isVisible: true, isStray: false, windows: []),
            ]),
        ])
        var s = OverviewSession()
        _ = s.openToggled()
        s.setEditingText(true)
        #expect(s.isEditingText)
        #expect(s.desktopId(forKeyCharacter: "2", in: snap) == nil)

        // First Esc cancels inline editing without closing Overview; second Esc closes.
        #expect(s.escapePressed() == .cancelEditing)
        #expect(s.isOpen)
        #expect(!s.isEditingText)
        #expect(s.desktopId(forKeyCharacter: "2", in: snap) == "2")
        #expect(s.escapePressed() == .close)
        #expect(!s.isOpen)
    }
}
