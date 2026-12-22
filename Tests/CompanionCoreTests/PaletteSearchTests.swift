import Testing
@testable import CompanionCore

@Suite struct PaletteSearchTests {
    static func item(_ id: String, _ title: String, subtitle: String? = nil, keywords: [String] = []) -> PaletteItem {
        PaletteItem(id: id, title: title, subtitle: subtitle, symbol: "circle", keywords: keywords, command: .showShortcuts)
    }

    static let items = [
        item("go2", "Go to Desktop 2", keywords: ["switch"]),
        item("send", "Send Obsidian to Desktop 2", subtitle: "Notes", keywords: ["move", "put"]),
        item("join", "Put next to the window on the left", keywords: ["split", "join"]),
        item("undo", "Undo last change"),
        item("shortcuts", "Show shortcuts"),
    ]

    static func ids(_ q: String, history: PaletteHistory = PaletteHistory(), limit: Int = 50) -> [String] {
        PaletteSearch.search(items, query: q, history: history, limit: limit).map(\.item.id)
    }

    @Test func plainWordsFindTheRightRow() {
        #expect(Self.ids("send obs").first == "send")
        #expect(Self.ids("send obsidian to 2") == ["send"])
    }

    @Test func keywordsFindWhatTheTitleDoesNotSay() {
        #expect(Self.ids("move").first == "send")
        #expect(Self.ids("split") == ["join"])
    }

    @Test func theSubtitleIsSearchable() {
        #expect(Self.ids("notes") == ["send"])
    }

    @Test func aTitleMatchBeatsAKeywordMatch() {
        let items = [Self.item("kw", "Something else", keywords: ["undo"]), Self.item("t", "Undo last change")]
        #expect(PaletteSearch.search(items, query: "undo", history: PaletteHistory(), limit: 5).map(\.item.id) == ["t", "kw"])
    }

    @Test func nothingMatchingGivesNothing() {
        #expect(Self.ids("zzzz").isEmpty)
    }

    @Test func titleMatchesAreReturnedForHighlighting() {
        let r = PaletteSearch.search(Self.items, query: "undo", history: PaletteHistory(), limit: 5)
        #expect(r.first?.titleMatches == [0, 1, 2, 3])
    }

    @Test func aMatchOnlyInKeywordsHighlightsNothing() {
        let r = PaletteSearch.search(Self.items, query: "move", history: PaletteHistory(), limit: 5)
        #expect(r.first?.titleMatches.isEmpty == true)
    }

    @Test func anEmptyQueryKeepsTheBuilderOrder() {
        #expect(Self.ids("") == Self.items.map(\.id))
    }

    @Test func anEmptyQueryPutsUsedItemsFirst() {
        var h = PaletteHistory()
        h.record("undo")
        #expect(Self.ids("", history: h).first == "undo")
    }

    @Test func aUsedItemWinsBetweenTwoEqualMatches() {
        let items = [Self.item("a", "Go to Desktop 5"), Self.item("b", "Go to Desktop 6")]
        var h = PaletteHistory()
        h.record("b")
        #expect(PaletteSearch.search(items, query: "go to desk", history: h, limit: 5).first?.item.id == "b")
        #expect(PaletteSearch.search(items, query: "go to desk", history: PaletteHistory(), limit: 5).first?.item.id == "a")
    }

    @Test func historyIsKeyedByTheMemoryKey() {
        let a = PaletteItem(id: "send:10:desk:2", memoryKey: "send:app:Obsidian:desk:2", title: "Send Obsidian to Desktop 2",
                            symbol: "circle", command: .showShortcuts)
        let b = PaletteItem(id: "send:77:desk:2", memoryKey: "send:app:Obsidian2:desk:2", title: "Send Obsidian to Desktop 2",
                            symbol: "circle", command: .showShortcuts)
        var h = PaletteHistory()
        h.record("send:app:Obsidian2:desk:2")
        #expect(PaletteSearch.search([a, b], query: "", history: h, limit: 5).first?.item.id == "send:77:desk:2")
    }

    @Test func theLimitApplies() {
        #expect(Self.ids("", limit: 2).count == 2)
    }

    @Test func tiesKeepTheBuilderOrder() {
        let items = [Self.item("a", "Desktop"), Self.item("b", "Desktop")]
        #expect(PaletteSearch.search(items, query: "desk", history: PaletteHistory(), limit: 5).map(\.item.id) == ["a", "b"])
    }

    @Test func emptyQuerySectionsPutRecentFirstWithoutDuplicatingInLowerSections() {
        let items = [
            PaletteItem(id: "d1", title: "Go to Desktop 1", symbol: "arrow.right.square", category: .desktops, command: .showShortcuts),
            PaletteItem(id: "d2", title: "Go to Desktop 2", symbol: "arrow.right.square", category: .desktops, command: .showShortcuts),
            PaletteItem(id: "w1", title: "Go to Slack", symbol: "macwindow", category: .windows, command: .showShortcuts),
            PaletteItem(id: "a1", title: "Open settings", symbol: "gearshape", category: .app, command: .openSettings),
        ]
        var h = PaletteHistory()
        h.record("a1")

        let results = PaletteSearch.search(items, query: "", history: h, limit: 50)
        let sections = PaletteSearch.sections(for: results, isQueryEmpty: true)
        #expect(sections.map(\.category) == [.recent, .desktops, .windows])
        #expect(sections[0].entries.map(\.result.item.id) == ["a1"])
        #expect(sections[1].entries.map(\.result.item.id) == ["d1", "d2"])
        #expect(sections[2].entries.map(\.result.item.id) == ["w1"])

        // Every item appears exactly once across sections and flat indices match results.
        let allIds = sections.flatMap(\.entries).map(\.result.item.id)
        #expect(allIds == ["a1", "d1", "d2", "w1"])
        #expect(sections.flatMap(\.entries).map(\.flatIndex) == [0, 1, 2, 3])

        // Non-empty query returns no grouped sections (stays flat ranked).
        let filtered = PaletteSearch.search(items, query: "desk", history: h, limit: 50)
        #expect(PaletteSearch.sections(for: filtered, isQueryEmpty: false).isEmpty)
    }
}
