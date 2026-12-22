import Testing
@testable import CompanionCore

@Suite struct PaletteStateTests {
    static func item(_ id: String, _ title: String) -> PaletteItem {
        PaletteItem(id: id, title: title, symbol: "circle", command: .showShortcuts)
    }

    static let items = [item("a", "Alpha"), item("b", "Beta"), item("c", "Gamma")]

    @Test func startsOnTheFirstRow() {
        let s = PaletteState(items: Self.items, history: PaletteHistory())
        #expect(s.results.count == 3)
        #expect(s.selected?.id == "a")
    }

    @Test func aNewQuerySelectsTheFirstResult() {
        var s = PaletteState(items: Self.items, history: PaletteHistory())
        s.moveSelection(by: 2)
        s.setQuery("beta")
        #expect(s.results.map(\.id) == ["b"])
        #expect(s.selected?.id == "b")
    }

    @Test func arrowsWrapAround() {
        var s = PaletteState(items: Self.items, history: PaletteHistory())
        s.moveSelection(by: -1)
        #expect(s.selected?.id == "c")
        s.moveSelection(by: 1)
        #expect(s.selected?.id == "a")
    }

    @Test func noResultsMeansNoSelectionAndMovingDoesNothing() {
        var s = PaletteState(items: Self.items, history: PaletteHistory())
        s.setQuery("zzz")
        #expect(s.selected == nil)
        s.moveSelection(by: 1)
        #expect(s.selected == nil)
    }

    @Test func freshItemsKeepTheQueryAndTheSelectedRow() {
        var s = PaletteState(items: Self.items, history: PaletteHistory())
        s.moveSelection(by: 1)
        s.setItems([Self.item("z", "Zeta")] + Self.items)
        #expect(s.selected?.id == "b")
    }

    @Test func freshItemsWithoutTheSelectedRowFallBackToTheFirst() {
        var s = PaletteState(items: Self.items, history: PaletteHistory())
        s.moveSelection(by: 1)
        s.setItems([Self.item("a", "Alpha"), Self.item("c", "Gamma")])
        #expect(s.selected?.id == "a")
    }

    @Test func freshItemsKeepTheTypedQuery() {
        var s = PaletteState(items: Self.items, history: PaletteHistory())
        s.setQuery("ga")
        s.setItems(Self.items)
        #expect(s.query == "ga")
        #expect(s.results.map(\.id) == ["c"])
    }

    @Test func historyIsUsedWhenListingWithoutAQuery() {
        var h = PaletteHistory()
        h.record("c")
        let s = PaletteState(items: Self.items, history: h)
        #expect(s.selected?.id == "c")
    }
}
