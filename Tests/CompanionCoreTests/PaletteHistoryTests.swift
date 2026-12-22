import Testing
@testable import CompanionCore

@Suite struct PaletteHistoryTests {
    @Test func anUnusedItemHasNoBonus() {
        #expect(PaletteHistory().bonus(for: "a") == 0)
    }

    @Test func usingAnItemRaisesItsBonusAndRepeatsRaiseItMore() {
        var h = PaletteHistory()
        h.record("a")
        let once = h.bonus(for: "a")
        #expect(once > 0)
        h.record("b")
        h.record("a")
        #expect(h.bonus(for: "a") > once)
    }

    @Test func theLatestUseBeatsAnEarlierOneWithTheSameCount() {
        var h = PaletteHistory()
        h.record("old")
        h.record("new")
        #expect(h.bonus(for: "new") > h.bonus(for: "old"))
    }

    @Test func itKeepsOnlyTheLastHundredKeys() {
        var h = PaletteHistory()
        for i in 0..<130 { h.record("k\(i)") }
        #expect(h.entries.count == 100)
        #expect(h.entries["k0"] == nil)
        #expect(h.entries["k129"] != nil)
    }

    @Test func itSurvivesASaveAndLoad() throws {
        let dir = makeTempDir()
        var h = PaletteHistory()
        h.record("a"); h.record("a"); h.record("b")
        let store = HistoryStore(directory: dir)
        try store.save(h)
        #expect(store.load() == h)
    }

    @Test func aMissingOrDamagedFileLoadsAsEmpty() {
        let dir = makeTempDir()
        let store = HistoryStore(directory: dir)
        #expect(store.load() == PaletteHistory())
        writeFile("{ not json", to: dir.appendingPathComponent("palette-history.json"))
        #expect(store.load() == PaletteHistory())
    }
}
