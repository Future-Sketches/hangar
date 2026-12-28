import Testing
@testable import CompanionCore

@Suite struct DesktopLabelsTests {
    private func sampleSnapshot() -> Snapshot {
        let w1 = Window(id: 1, appName: "Mail", bundleId: "com.example.mail", title: "Inbox", workspace: "1", monitorId: 1)
        let w2 = Window(id: 2, appName: "Browser", bundleId: "com.example.browser", title: "Docs", workspace: "2", monitorId: 1)
        let screen = Screen(id: 1, name: "Built-in", desktops: [
            Desktop(id: "1", isVisible: true, isStray: false, windows: [w1]),
            Desktop(id: "2", isVisible: false, isStray: false, windows: [w2]),
            Desktop(id: "3", isVisible: false, isStray: false, windows: []),
        ])
        return Snapshot(screens: [screen])
    }

    @Test func sanitizesStoresAndPersistsLabelsWithoutTouchingConfig() throws {
        let dir = makeTempDir()
        let store = DesktopLabelStore(directory: dir)
        #expect(store.load() == .empty)

        var labels = DesktopLabels()
        labels.setLabel("  Mail \n", for: "1")
        labels.setLabel("Work / Notes", for: "2")
        labels.setLabel("   ", for: "3")

        #expect(labels.label(for: "1") == "Mail")
        #expect(labels.label(for: "2") == "Work Notes")
        #expect(labels.label(for: "3") == nil)
        #expect(labels.badgeText(for: "1") == "1 · Mail")
        #expect(labels.badgeText(for: "3") == "3")
        #expect(labels.desktopTitle(for: "1") == "Desktop 1 · Mail")
        #expect(labels.hudTitle(for: "1") == "Desktop 1 · Mail")

        try store.save(labels)
        #expect(store.load() == labels)

        // Clearing removes the entry cleanly.
        labels.setLabel("", for: "1")
        #expect(labels.label(for: "1") == nil)

        // Carrying a label across an AeroSpace workspace rename.
        let renamed = labels.renamingDesktop(from: "2", to: "9")
        #expect(renamed.label(for: "2") == nil)
        #expect(renamed.label(for: "9") == "Work Notes")
    }

    @Test func resolvesLabelsCaseInsensitivelyAndWithNormalizedSeparators() {
        let labels = DesktopLabels(["1": "Mail", "2": "Work Notes", "10": "Mail"])
        #expect(labels.desktopId(matchingLabel: "mail") == "1") // lowest numeric id wins tie
        #expect(labels.desktopId(matchingLabel: "MAIL") == "1")
        #expect(labels.desktopId(matchingLabel: "work notes") == "2")
        #expect(labels.desktopId(matchingLabel: "work-notes") == "2")
        #expect(labels.desktopId(matchingLabel: "work_notes") == "2")
        #expect(labels.desktopId(matchingLabel: "unknown") == nil)

        #expect(labels.duplicateDesktopId(for: "mail", excluding: "1") == "10")
        #expect(labels.duplicateDesktopId(for: "Notes", excluding: "1") == nil)

        // Known workspace ID wins over label if both somehow existed.
        #expect(labels.resolveWorkspace(for: "1", knownWorkspaces: ["1", "2"]) == "1")
        #expect(labels.resolveWorkspace(for: "mail", knownWorkspaces: ["1", "2"]) == "1")
        #expect(labels.resolveWorkspace(for: "Work Notes", knownWorkspaces: ["1", "2"]) == "2")
        #expect(labels.resolveWorkspace(for: "custom", knownWorkspaces: ["1", "2"]) == "custom")
        #expect(labels.resolveWorkspace(for: "--bad", knownWorkspaces: ["1", "2"]) == nil)
    }

    @Test func commandPaletteMatchesGoToMailAndSendToNotesQueries() {
        let snap = sampleSnapshot()
        let labels = DesktopLabels(["1": "Mail", "2": "Notes"])
        let items = PaletteBuilder.items(PaletteContext(
            snapshot: snap,
            setups: [],
            activeSetupName: nil,
            shortcuts: ShortcutIndex(modes: [:]),
            focusedWindowId: 1,
            focusedDesktop: "3",
            desktopLabels: labels
        ))

        let goToMail = PaletteSearch.search(items, query: "go to mail", history: PaletteHistory())
        #expect(goToMail.contains { $0.item.command == .aero(.focusWorkspace("1")) })
        #expect(goToMail.first(where: { $0.item.id == "go:desk:1" })?.item.title == "Go to Desktop 1 · Mail")

        let sendToNotes = PaletteSearch.search(items, query: "send to notes", history: PaletteHistory())
        #expect(sendToNotes.contains { $0.item.command == .aero(.moveWindow(1, toWorkspace: "2")) })
        #expect(sendToNotes.first(where: { $0.item.id == "send:1:desk:2" })?.item.title == "Send Mail to Desktop 2 · Notes")
    }

    @Test func hudStateIncludesDesktopLabelInTitleAndItems() {
        let snap = sampleSnapshot()
        let labels = DesktopLabels(["1": "Mail", "2": "Notes"])
        let hud = DesktopSwitchHUD.state(forWorkspace: "1", in: snap, labels: labels)
        #expect(hud.title == "Desktop 1 · Mail")
        #expect(hud.desktops.first(where: { $0.id == "1" })?.label == "Mail")
        #expect(hud.desktops.first(where: { $0.id == "2" })?.label == "Notes")
        #expect(hud.desktops.first(where: { $0.id == "3" })?.label == nil)
    }

    @Test func hangarURLParsesDesktopAndSendWindowByLabel() {
        let labels = DesktopLabels(["1": "Mail", "2": "Work Notes"])

        #expect(HangarURL.parse("hangar://desktop/Mail", labels: labels) == .desktop("1"))
        #expect(HangarURL.parse("hangar://desktop/mail", labels: labels) == .desktop("1"))
        #expect(HangarURL.parse("hangar://desktop/Work%20Notes", labels: labels) == .desktop("2"))
        #expect(HangarURL.parse("hangar://desktop/work-notes", labels: labels) == .desktop("2"))
        #expect(HangarURL.parse("hangar://send-window/Mail", labels: labels) == .sendWindow(desktop: "1"))
        #expect(HangarURL.parse("hangar://send-window/Work%20Notes", labels: labels) == .sendWindow(desktop: "2"))

        // Reserved tokens still take precedence over labels.
        let tricky = DesktopLabels(["5": "next"])
        #expect(HangarURL.parse("hangar://desktop/next", labels: tricky) == .nextDesktop)

        // Unknown labels with spaces remain rejected.
        #expect(HangarURL.parse("hangar://desktop/Unknown%20Space", labels: labels) == nil)
    }

    @Test func permutingAppliesACycleAtOnce() {
        let labels = DesktopLabels(["1": "Mail", "2": "Code", "3": "Web", "4": "Notes"])
        let moved = labels.permuting(["3": "1", "1": "2", "2": "3"])
        #expect(moved == DesktopLabels(["1": "Web", "2": "Mail", "3": "Code", "4": "Notes"]))
    }

    @Test func permutingASwapWithAnUnlabeledSlotMovesTheLabel() {
        let labels = DesktopLabels(["1": "Mail", "3": "Web"])
        let swapped = labels.permuting(["1": "2", "2": "1"])
        #expect(swapped.label(for: "1") == nil)
        #expect(swapped.label(for: "2") == "Mail")
        #expect(swapped.label(for: "3") == "Web")
        #expect(swapped.permuting(["1": "2", "2": "1"]) == labels)
        #expect(DesktopLabels(["1": "Mail", "2": "Code"]).permuting(["1": "2", "2": "1"])
            == DesktopLabels(["1": "Code", "2": "Mail"]))
        #expect(labels.permuting([:]) == labels)
    }
}
