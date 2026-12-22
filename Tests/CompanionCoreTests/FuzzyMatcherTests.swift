import Testing
@testable import CompanionCore

@Suite struct FuzzyMatcherTests {
    @Test func anEmptyQueryMatchesWithNothingToHighlight() {
        let m = FuzzyMatcher.match(query: "  ", in: "Anything")
        #expect(m == FuzzyMatch(score: 0, positions: []))
    }

    @Test func caseAndAccentsAreIgnored() {
        #expect(FuzzyMatcher.match(query: "OBS", in: "Send obsidian to Desktop 3") != nil)
        #expect(FuzzyMatcher.match(query: "acao", in: "Ação") != nil)
    }

    @Test func theLettersMustAppearInOrder() {
        #expect(FuzzyMatcher.match(query: "snd", in: "Send") != nil)
        #expect(FuzzyMatcher.match(query: "dns", in: "Send") == nil)
        #expect(FuzzyMatcher.match(query: "xyz", in: "Send") == nil)
    }

    @Test func aWordStartBeatsTheMiddleOfAWord() {
        let start = FuzzyMatcher.match(query: "ob", in: "Send Obsidian")!
        let middle = FuzzyMatcher.match(query: "ob", in: "Send Probe")!
        #expect(start.score > middle.score)
    }

    @Test func aPrefixBeatsALaterWord() {
        let prefix = FuzzyMatcher.match(query: "go", in: "Go to Desktop 2")!
        let later = FuzzyMatcher.match(query: "go", in: "Undo all splits, go")!
        #expect(prefix.score > later.score)
    }

    @Test func consecutiveLettersBeatScatteredOnes() {
        let together = FuzzyMatcher.match(query: "desk", in: "Go to Desktop")!
        let apart = FuzzyMatcher.match(query: "desk", in: "Dock East Studio Keys")!
        #expect(together.score > apart.score)
    }

    @Test func everyWordOfTheQueryMustMatchInAnyOrder() {
        #expect(FuzzyMatcher.match(query: "obsidian send", in: "Send Obsidian to Desktop 6") != nil)
        #expect(FuzzyMatcher.match(query: "send slack", in: "Send Obsidian to Desktop 6") == nil)
    }

    @Test func positionsPointAtTheMatchedCharacters() {
        let m = FuzzyMatcher.match(query: "obs", in: "Send Obsidian")!
        #expect(m.positions == [5, 6, 7])
        let two = FuzzyMatcher.match(query: "se 6", in: "Send to 6")!
        #expect(two.positions == [0, 1, 8])
    }

    @Test func aShorterTextWinsAtTheSameMatch() {
        let short = FuzzyMatcher.match(query: "undo", in: "Undo")!
        let long = FuzzyMatcher.match(query: "undo", in: "Undo all the splits")!
        #expect(short.score > long.score)
    }
}
