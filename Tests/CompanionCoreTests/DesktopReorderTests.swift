import CoreGraphics
import Testing
@testable import CompanionCore

@Suite struct DesktopReorderTests {
    private func window(_ id: Int, on desktop: String) -> Window {
        Window(id: id, appName: "App \(id)", bundleId: "com.example.app\(id)", title: "", workspace: desktop, monitorId: 1)
    }

    private func desktop(_ id: String, windows: [Int] = [], visible: Bool = false, stray: Bool = false) -> Desktop {
        Desktop(id: id, isVisible: visible, isStray: stray, windows: windows.map { window($0, on: id) })
    }

    @Test func movingBackwardShiftsTheDesktopsInBetween() {
        // [1,2,3], 3 before 1 → [3,1,2]
        #expect(DesktopReorder.mapping(slots: ["1", "2", "3"], moving: "3", toIndex: 0) == ["3": "1", "1": "2", "2": "3"])
        // [1,2,3,4], 3 to index 1 → [1,3,2,4]: 1 and 4 stay
        #expect(DesktopReorder.mapping(slots: ["1", "2", "3", "4"], moving: "3", toIndex: 1) == ["3": "2", "2": "3"])
    }

    @Test func movingForwardShiftsTheDesktopsInBetween() {
        // [1,2,3,4], 1 to index 2 → [2,3,1,4]
        #expect(DesktopReorder.mapping(slots: ["1", "2", "3", "4"], moving: "1", toIndex: 2) == ["2": "1", "3": "2", "1": "3"])
    }

    @Test func movingToTheSameIndexChangesNothing() throws {
        #expect(DesktopReorder.mapping(slots: ["1", "2", "3"], moving: "2", toIndex: 1) == [:])
        let plan = try #require(DesktopReorder.plan(
            desktops: [desktop("1", windows: [1], visible: true), desktop("2", windows: [2])], moving: "2", toIndex: 1
        ))
        #expect(plan.isEmpty)
        #expect(plan.actions.isEmpty)
    }

    @Test func firstToLastAndLastToFirst() {
        #expect(DesktopReorder.mapping(slots: ["1", "2", "3"], moving: "1", toIndex: 2) == ["1": "3", "2": "1", "3": "2"])
        #expect(DesktopReorder.mapping(slots: ["1", "2", "3"], moving: "3", toIndex: 0) == ["3": "1", "1": "2", "2": "3"])
    }

    @Test func twoDesktopsSwap() {
        #expect(DesktopReorder.mapping(slots: ["1", "2"], moving: "1", toIndex: 1) == ["1": "2", "2": "1"])
        #expect(DesktopReorder.mapping(slots: ["1", "2"], moving: "2", toIndex: 0) == ["1": "2", "2": "1"])
    }

    @Test func nonNumericNames() {
        #expect(DesktopReorder.mapping(slots: ["mail", "code", "web"], moving: "web", toIndex: 0)
            == ["web": "mail", "mail": "code", "code": "web"])
    }

    @Test func rejectsUnknownStrayAndOutOfRange() {
        #expect(DesktopReorder.mapping(slots: ["1", "2"], moving: "9", toIndex: 0) == nil)
        #expect(DesktopReorder.mapping(slots: ["1", "2"], moving: "1", toIndex: 2) == nil)
        #expect(DesktopReorder.mapping(slots: ["1", "2"], moving: "1", toIndex: -1) == nil)
        let desktops = [desktop("1"), desktop("2"), desktop("x", windows: [7], stray: true)]
        #expect(DesktopReorder.plan(desktops: desktops, moving: "x", toIndex: 0) == nil)
        #expect(DesktopReorder.plan(desktops: desktops, moving: "9", toIndex: 0) == nil)
        // A stray desktop is not a slot either: index 2 does not exist.
        #expect(DesktopReorder.plan(desktops: desktops, moving: "1", toIndex: 2) == nil)
    }

    @Test func actionsFollowTheMappingAndFocusTheVisibleContent() throws {
        let desktops = [
            desktop("1", windows: [10, 11]),
            desktop("s", windows: [99], stray: true),
            desktop("2"),
            desktop("3", windows: [30], visible: true),
        ]
        let plan = try #require(DesktopReorder.plan(desktops: desktops, moving: "3", toIndex: 0))
        #expect(plan.mapping == ["3": "1", "1": "2", "2": "3"])
        #expect(plan.inverseMapping == ["1": "3", "2": "1", "3": "2"])
        #expect(plan.actions == [
            .moveWindow(10, toWorkspace: "2"),
            .moveWindow(11, toWorkspace: "2"),
            .moveWindow(30, toWorkspace: "1"),
            .focusWorkspace("1"),
        ])
    }

    @Test func noFocusActionWhenTheVisibleDesktopStays() throws {
        let desktops = [
            desktop("1", windows: [10], visible: true),
            desktop("2", windows: [20]),
            desktop("3", windows: [30]),
        ]
        let plan = try #require(DesktopReorder.plan(desktops: desktops, moving: "3", toIndex: 1))
        #expect(plan.actions == [.moveWindow(20, toWorkspace: "3"), .moveWindow(30, toWorkspace: "2")])
    }

    @Test func undoActionsComeFromTheInverseMappingOnTheNewState() throws {
        let before = [desktop("1", windows: [10], visible: true), desktop("2", windows: [20])]
        let plan = try #require(DesktopReorder.plan(desktops: before, moving: "2", toIndex: 0))
        #expect(plan.actions == [.moveWindow(10, toWorkspace: "2"), .moveWindow(20, toWorkspace: "1"), .focusWorkspace("2")])
        let after = [desktop("1", windows: [20]), desktop("2", windows: [10], visible: true)]
        #expect(DesktopReorder.actions(for: plan.inverseMapping, in: after)
            == [.moveWindow(20, toWorkspace: "2"), .moveWindow(10, toWorkspace: "1"), .focusWorkspace("1")])
    }

    @Test func destinationIndexFromInsertionGap() {
        #expect(DesktopReorder.destinationIndex(insertion: 0, from: 2) == 0)
        #expect(DesktopReorder.destinationIndex(insertion: 2, from: 2) == 2)
        #expect(DesktopReorder.destinationIndex(insertion: 3, from: 2) == 2)
        #expect(DesktopReorder.destinationIndex(insertion: 3, from: 0) == 2)
    }

    @Test func insertionIndexInOneRow() {
        let frames = [0, 110, 220].map { CGRect(x: CGFloat($0), y: 0, width: 100, height: 80) }
        #expect(DesktopReorder.insertion(at: CGPoint(x: -20, y: 40), frames: frames)
            == DesktopInsertion(index: 0, anchor: 0, trailing: false))
        #expect(DesktopReorder.insertion(at: CGPoint(x: 105, y: 40), frames: frames)
            == DesktopInsertion(index: 1, anchor: 0, trailing: true))
        #expect(DesktopReorder.insertion(at: CGPoint(x: 180, y: 40), frames: frames)?.index == 2)
        #expect(DesktopReorder.insertion(at: CGPoint(x: 400, y: 40), frames: frames)
            == DesktopInsertion(index: 3, anchor: 2, trailing: true))
        #expect(DesktopReorder.insertion(at: .zero, frames: []) == nil)
    }

    @Test func insertionIndexInAMultiRowGrid() {
        // 3 columns, 5 cards; the cards of a row can have different heights.
        let frames = [
            CGRect(x: 0, y: 0, width: 100, height: 80), CGRect(x: 110, y: 0, width: 100, height: 120),
            CGRect(x: 220, y: 0, width: 100, height: 80),
            CGRect(x: 0, y: 140, width: 100, height: 80), CGRect(x: 110, y: 140, width: 100, height: 80),
        ]
        // End of the first row hugs the last card of that row, not the first of the next.
        #expect(DesktopReorder.insertion(at: CGPoint(x: 330, y: 40), frames: frames)
            == DesktopInsertion(index: 3, anchor: 2, trailing: true))
        // Start of the second row.
        #expect(DesktopReorder.insertion(at: CGPoint(x: 10, y: 180), frames: frames)
            == DesktopInsertion(index: 3, anchor: 3, trailing: false))
        #expect(DesktopReorder.insertion(at: CGPoint(x: 105, y: 180), frames: frames)?.index == 4)
        // Past the last card, and below every row.
        #expect(DesktopReorder.insertion(at: CGPoint(x: 300, y: 400), frames: frames)
            == DesktopInsertion(index: 5, anchor: 4, trailing: true))
        // Above every row falls back to the first one.
        #expect(DesktopReorder.insertion(at: CGPoint(x: 160, y: -50), frames: frames)?.index == 1)
        // The tall card keeps its row's band: y 110 is still the first row.
        #expect(DesktopReorder.insertion(at: CGPoint(x: 215, y: 110), frames: frames)?.index == 2)
    }
}
