import Testing
import CoreGraphics
@testable import CompanionCore

@Suite struct DragLogicTests {
    let origin = CGPoint(x: 100, y: 100)

    @Test func aClickWithJitterIsAClickAndNeverDrops() {
        var t = DragTracker()
        #expect(t.changed(start: origin, to: CGPoint(x: 103, y: 102)) == .none) // ~3.6 pt of hand shake
        #expect(t.changed(start: origin, to: CGPoint(x: 100, y: 105)) == .none)
        #expect(t.ended(at: CGPoint(x: 101, y: 104)) == .tapped)
    }

    @Test func movingFarEnoughBecomesADragAndDropsOnRelease() {
        var t = DragTracker()
        #expect(t.changed(start: origin, to: CGPoint(x: 120, y: 100)) == .began)
        #expect(t.changed(start: origin, to: CGPoint(x: 160, y: 100)) == .moved)
        #expect(t.ended(at: CGPoint(x: 160, y: 100)) == .dropped(CGPoint(x: 160, y: 100)))
    }

    @Test func comingBackToTheStartAfterADragStillDrops() {
        var t = DragTracker()
        _ = t.changed(start: origin, to: CGPoint(x: 140, y: 100))
        #expect(t.ended(at: origin) == .dropped(origin)) // not a click: it was a drag
    }

    @Test func escapeCancelsTheDragAndTheReleaseDoesNothing() {
        var t = DragTracker()
        _ = t.changed(start: origin, to: CGPoint(x: 140, y: 100))
        #expect(t.cancel() == true)
        #expect(t.changed(start: origin, to: CGPoint(x: 200, y: 100)) == .none) // the same press can't restart it
        #expect(t.ended(at: CGPoint(x: 200, y: 100)) == .none)
        // and the next press is fresh
        #expect(t.changed(start: origin, to: CGPoint(x: 140, y: 100)) == .began)
    }

    @Test func escapeWithoutADragIsNotConsumed() {
        var t = DragTracker()
        #expect(t.cancel() == false)
        #expect(t.ended(at: origin) == .tapped)
    }

    // The visible part of a screen's list is y 20...120; cards are 40 tall, 4 apart.
    let region = CGRect(x: 0, y: 20, width: 100, height: 100)
    var cards: [String: CGRect] {
        ["1": CGRect(x: 0, y: -50, width: 100, height: 40),   // above, hidden
         "2": CGRect(x: 0, y: -6, width: 100, height: 40),    // partly above
         "3": CGRect(x: 0, y: 38, width: 100, height: 40),    // visible
         "4": CGRect(x: 0, y: 82, width: 100, height: 40),    // cut at the bottom
         "5": CGRect(x: 0, y: 126, width: 100, height: 40)]   // below, hidden
    }

    @Test func nearTheTopEdgeScrollsToTheNearestHiddenCardAbove() {
        let r = AutoScroll.request(at: CGPoint(x: 50, y: 25), region: region, cards: cards)
        #expect(r?.id == "2" && r?.edge == .top)
    }

    @Test func nearTheBottomEdgeScrollsToTheNearestCutCardBelow() {
        let r = AutoScroll.request(at: CGPoint(x: 50, y: 115), region: region, cards: cards)
        #expect(r?.id == "4" && r?.edge == .bottom)
    }

    @Test func inTheMiddleOrOutsideOrWithNothingHiddenThereIsNoScroll() {
        #expect(AutoScroll.request(at: CGPoint(x: 50, y: 70), region: region, cards: cards) == nil)
        #expect(AutoScroll.request(at: CGPoint(x: 50, y: 5), region: region, cards: cards) == nil)
        #expect(AutoScroll.request(at: CGPoint(x: 50, y: 25), region: region, cards: ["3": cards["3"]!]) == nil)
    }

    @Test func dwellingOnACutCardRevealsIt() {
        #expect(AutoScroll.needsReveal(card: cards["4"]!, in: region))
        #expect(!AutoScroll.needsReveal(card: cards["3"]!, in: region))
    }
}
