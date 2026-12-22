import Testing
@testable import CompanionCore

@Suite struct HotkeyTests {
    @Test func parsesTheWordsAeroSpaceUses() {
        let h = HotkeySpec(parsing: "ctrl-alt-cmd-p")
        #expect(h?.modifiers == [.ctrl, .alt, .cmd])
        #expect(h?.key == "p")
    }

    @Test func theOrderOfTheModifiersDoesNotMatter() {
        #expect(HotkeySpec(parsing: "cmd-ctrl-alt-p") == HotkeySpec(parsing: "alt-cmd-ctrl-p"))
        #expect(HotkeySpec(parsing: "cmd-ctrl-alt-p")?.text == "ctrl-alt-cmd-p")
    }

    @Test func needsAModifierAndAKey() {
        #expect(HotkeySpec(parsing: "p") == nil)
        #expect(HotkeySpec(parsing: "ctrl-alt") == nil)
        #expect(HotkeySpec(parsing: "") == nil)
        #expect(HotkeySpec(parsing: "hyper-p") == nil)
    }

    @Test func displaysLikeTheKeyGuide() {
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-p")?.display == "⌃⌥⌘P")
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-shift-space")?.display == "Hyper space")
    }

    @Test func hasKeyCodesForLettersDigitsAndSpace() {
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-p")?.keyCode == 35)
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-a")?.keyCode == 0)
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-space")?.keyCode == 49)
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-1")?.keyCode == 18)
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-slash")?.keyCode == 44)
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-f1")?.keyCode == 122)
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-f12")?.keyCode == 111)
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-left")?.keyCode == 123)
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-right")?.keyCode == 124)
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-up")?.keyCode == 126)
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-down")?.keyCode == 125)
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-backspace")?.keyCode == 51)
        #expect(HotkeySpec(parsing: "ctrl-alt-cmd-flurb")?.keyCode == nil)
    }

    @Test func picksTheFirstCandidateNobodyUses() {
        let r = HotkeyChooser.choose(preferred: nil, taken: ["ctrl-alt-cmd-1", "ctrl-alt-cmd-s"])
        #expect(r?.spec.text == "ctrl-alt-cmd-p")
        #expect(r?.usedPreferred == false)
    }

    @Test func skipsATakenCandidate() {
        let r = HotkeyChooser.choose(preferred: nil, taken: ["cmd-alt-ctrl-p"])
        #expect(r?.spec.text == "ctrl-alt-cmd-space")
    }

    @Test func shiftMakesItADifferentKey() {
        let r = HotkeyChooser.choose(preferred: nil, taken: ["ctrl-alt-cmd-shift-p"])
        #expect(r?.spec.text == "ctrl-alt-cmd-p")
    }

    @Test func aFreePreferredKeyWins() {
        let r = HotkeyChooser.choose(preferred: HotkeySpec(parsing: "alt-space"), taken: ["alt-1"])
        #expect(r?.spec.text == "alt-space")
        #expect(r?.usedPreferred == true)
    }

    @Test func aTakenPreferredKeyFallsBackAndSaysSo() {
        let r = HotkeyChooser.choose(preferred: HotkeySpec(parsing: "alt-space"), taken: ["alt-space"])
        #expect(r?.spec.text == "ctrl-alt-cmd-p")
        #expect(r?.usedPreferred == false)
    }

    @Test func nothingFreeGivesNothing() {
        let all = HotkeyChooser.candidates.map(\.text)
        #expect(HotkeyChooser.choose(preferred: nil, taken: all) == nil)
    }

    @Test func aPreferredKeyWeCannotRegisterIsNotUsed() {
        let r = HotkeyChooser.choose(preferred: HotkeySpec(parsing: "alt-flurb"), taken: [])
        #expect(r?.usedPreferred == false)
    }

    @Test func overviewPicksItsOwnDefaultCandidateFirst() {
        let r = HotkeyChooser.choose(preferred: nil, taken: ["ctrl-alt-cmd-p"], candidates: HotkeyChooser.overviewCandidates)
        #expect(r?.spec.text == "ctrl-alt-cmd-o")
        #expect(r?.usedPreferred == false)
    }

    @Test func overviewSkipsTakenAeroSpaceAndPaletteKeys() {
        let r = HotkeyChooser.choose(
            preferred: nil,
            taken: ["ctrl-alt-cmd-p", "cmd-alt-ctrl-o", "ctrl-alt-cmd-g"],
            candidates: HotkeyChooser.overviewCandidates
        )
        #expect(r?.spec.text == "ctrl-alt-cmd-space")
    }

    @Test func overviewHonoursFreePreferredKeyAndFallsBackOnClash() {
        let free = HotkeyChooser.choose(
            preferred: HotkeySpec(parsing: "ctrl-alt-cmd-w"),
            taken: ["ctrl-alt-cmd-p"],
            candidates: HotkeyChooser.overviewCandidates
        )
        #expect(free?.spec.text == "ctrl-alt-cmd-w")
        #expect(free?.usedPreferred == true)

        let clashWithPalette = HotkeyChooser.choose(
            preferred: HotkeySpec(parsing: "ctrl-alt-cmd-p"),
            taken: ["ctrl-alt-cmd-p"],
            candidates: HotkeyChooser.overviewCandidates
        )
        #expect(clashWithPalette?.spec.text == "ctrl-alt-cmd-o")
        #expect(clashWithPalette?.usedPreferred == false)
    }

    @Test func overviewReturnsNilWhenAllCandidatesAreTaken() {
        let all = HotkeyChooser.overviewCandidates.map(\.text)
        #expect(HotkeyChooser.choose(preferred: nil, taken: all, candidates: HotkeyChooser.overviewCandidates) == nil)
    }
}
