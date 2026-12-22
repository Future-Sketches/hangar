import Testing
@testable import CompanionCore

@Suite struct AppHotkeyTests {
    @Test func preservesExistingUserDefaultsKeysForPaletteAndOverview() {
        #expect(AppHotkeyAction.palette.defaultsKey == "paletteHotkey")
        #expect(AppHotkeyAction.overview.defaultsKey == "overviewHotkey")
    }

    @Test func everyActionHasUniqueSlotIdDefaultsKeyTitleAndValidURL() {
        let all = AppHotkeyAction.allCases
        #expect(Set(all.map(\.slotId)).count == all.count)
        #expect(Set(all.map(\.defaultsKey)).count == all.count)
        for action in all {
            #expect(!action.title.isEmpty)
            #expect(!action.description.isEmpty)
            let url = HangarURL.format(action.urlAction)
            #expect(HangarURL.parse(url) == action.urlAction)
        }
    }

    @Test func optionalActionsNeverAutoClaimAKeyWhenUnset() {
        for action in AppHotkeyAction.optionalActions {
            #expect(action.defaultCandidates == nil)
            #expect(AppHotkeyResolver.resolve(action: action, preferred: nil, taken: []) == nil)
        }
    }

    @Test func optionalActionUsesFreePreferredKeyAndDropsOnAeroSpaceClash() {
        let key = HotkeySpec(parsing: "ctrl-alt-cmd-right")!
        let free = AppHotkeyResolver.resolve(action: .nextDesktop, preferred: key, taken: ["ctrl-alt-cmd-1"])
        #expect(free?.spec == key)
        #expect(free?.usedPreferred == true)

        let clashed = AppHotkeyResolver.resolve(action: .nextDesktop, preferred: key, taken: ["cmd-ctrl-alt-right"])
        #expect(clashed == nil)

        let unregistrable = HotkeySpec(parsing: "ctrl-alt-cmd-flurb")!
        #expect(AppHotkeyResolver.resolve(action: .nextDesktop, preferred: unregistrable, taken: []) == nil)
    }

    @Test func validatorChecksClashesAcrossAllOtherHangarActions() {
        let overviewSpec = HotkeySpec(parsing: "ctrl-alt-cmd-o")!
        let nextSpec = HotkeySpec(parsing: "ctrl-alt-cmd-right")!
        let others: [(name: String, spec: HotkeySpec)] = [
            ("Overview", overviewSpec),
            ("Next Desktop", nextSpec),
        ]

        let clash = AppHotkeyValidator.validate(
            BindingKey(modifiers: [.ctrl, .alt, .cmd], key: "right"),
            bindings: [],
            otherHotkeys: others
        )
        #expect(clash == .clashesWithOtherSurface(surface: "Next Desktop"))

        let ok = AppHotkeyValidator.validate(
            BindingKey(modifiers: [.ctrl, .alt, .cmd], key: "left"),
            bindings: [],
            otherHotkeys: others
        )
        #expect(ok == .valid)
    }
}
