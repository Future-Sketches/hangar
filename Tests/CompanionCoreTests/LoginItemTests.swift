import Testing
@testable import CompanionCore

@Suite struct LoginItemTests {
    @Test func theToggleIsOnOnlyWhenTheSystemSaysEnabled() {
        #expect(LoginItemUI(.enabled).isOn)
        #expect(!LoginItemUI(.notRegistered).isOn)
        #expect(!LoginItemUI(.requiresApproval).isOn)
        #expect(!LoginItemUI(.notFound).isOn)
    }

    @Test func offByDefaultAndSilent() {
        let ui = LoginItemUI.unknown
        #expect(!ui.isOn && ui.note == nil && ui.canToggle && !ui.needsApproval)
    }

    @Test func approvalPendingPointsToSystemSettings() {
        let ui = LoginItemUI(.requiresApproval)
        #expect(ui.needsApproval)
        #expect(ui.note?.contains("System Settings") == true)
    }

    @Test func aMissingAppCannotBeToggled() {
        #expect(!LoginItemUI(.notFound).canToggle)
        #expect(LoginItemUI(.notFound).note != nil)
    }
}
