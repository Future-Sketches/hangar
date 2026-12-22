import Testing
@testable import CompanionCore

@Suite struct DesktopEditorTests {
    @Test func validatesAeroSpaceWorkspaceNameRules() {
        #expect(DesktopConfig.validateName("7", existing: ["1", "2"]) == .success("7"))
        #expect(DesktopConfig.validateName("notes", existing: ["1"]) == .success("notes"))
        #expect(DesktopConfig.validateName("", existing: []) == .failure(.invalidName("Enter a desktop name.")))
        #expect(DesktopConfig.validateName("my desk", existing: []) == .failure(.invalidName("Desktop names can't contain spaces.")))
        #expect(DesktopConfig.validateName("a,b", existing: []) == .failure(.invalidName("Desktop names can't contain commas.")))
        #expect(DesktopConfig.validateName("-foo", existing: []) == .failure(.invalidName("Desktop names can't start with a dash (-).")))
        #expect(DesktopConfig.validateName("_bar", existing: []) == .failure(.invalidName("Desktop names can't start with an underscore (_).")))
        #expect(DesktopConfig.validateName("focused", existing: []) == .failure(.invalidName("\"focused\" is a reserved AeroSpace name.")))
        #expect(DesktopConfig.validateName("next", existing: []) == .failure(.invalidName("\"next\" is a reserved AeroSpace name.")))
        #expect(DesktopConfig.validateName("2", existing: ["1", "2"]) == .failure(.duplicateName("2")))
    }

    @Test func suggestsNextFreeNumericName() {
        #expect(DesktopConfig.suggestNextName(existing: ["1", "2", "3", "4", "5", "6"]) == "7")
        #expect(DesktopConfig.suggestNextName(existing: ["mail", "work"]) == "1")
        #expect(DesktopConfig.suggestNextName(existing: ["1", "3"]) == "4")
    }

    @Test func addsDesktopToSingleLineAndMultiLineAndPreservesComments() throws {
        let sample = try fixture("aerospace-sample.toml")
        let added = try DesktopConfig.add(name: "7", to: sample).get()
        #expect(added.contains("persistent-workspaces = ['1', '2', '3', '4', '5', '6', '7']"))
        #expect(DesktopConfig.parsePersistentWorkspaces(in: added) == ["1", "2", "3", "4", "5", "6", "7"])
        #expect(added.contains("# Desktops: 1 mail"))

        let multiline = """
        config-version = 2
        persistent-workspaces = [
          "1", # mail
          "2"
        ]
        """
        let addedMulti = try DesktopConfig.add(name: "3", to: multiline).get()
        #expect(DesktopConfig.parsePersistentWorkspaces(in: addedMulti) == ["1", "2", "3"])
        #expect(addedMulti.contains("\"1\", # mail"))
        #expect(addedMulti.contains("  \"3\","))
    }

    @Test func addingWithoutPersistentListInsertsUnderConfigVersion2OrRefusesV1() throws {
        let v2 = "config-version = 2\nstart-at-login = true\n"
        let added = try DesktopConfig.add(name: "1", to: v2).get()
        #expect(added == "config-version = 2\npersistent-workspaces = ['1']\nstart-at-login = true\n")

        let v1 = "start-at-login = true\n"
        #expect(DesktopConfig.add(name: "1", to: v1) == .failure(.requiresConfigVersion2))
    }

    @Test func removesDesktopAndRefusesRemovingLast() throws {
        let sample = try fixture("aerospace-sample.toml")
        let removed = try DesktopConfig.remove(name: "6", from: sample).get()
        #expect(DesktopConfig.parsePersistentWorkspaces(in: removed) == ["1", "2", "3", "4", "5"])
        #expect(removed.contains("# Desktops: 1 mail"))

        let single = "config-version = 2\npersistent-workspaces = ['1']\n"
        #expect(DesktopConfig.remove(name: "1", from: single) == .failure(.cannotRemoveLast))
        #expect(DesktopConfig.remove(name: "9", from: single) == .failure(.notFound("9")))
    }

    @Test func renamesDesktopAcrossPersistentAssignmentsRulesAndBindings() throws {
        let sample = try fixture("aerospace-sample.toml")
        let res = try DesktopConfig.rename(from: "6", to: "notes", in: sample).get()
        #expect(DesktopConfig.parsePersistentWorkspaces(in: res.text) == ["1", "2", "3", "4", "5", "notes"])
        #expect(res.text.contains("notes = ['built-in', 'main']"))
        #expect(res.text.contains("ctrl-alt-cmd-6 = 'workspace notes'"))
        #expect(res.text.contains("ctrl-alt-cmd-shift-6 = 'move-node-to-workspace --focus-follows-window notes'"))
        #expect(res.text.contains("run = 'move-node-to-workspace notes'"))
        #expect(res.updatedBindings == 2)
        #expect(res.updatedRules == 1)
        // Other desktops untouched
        #expect(res.text.contains("ctrl-alt-cmd-5 = 'workspace 5'"))
    }

    @Test func monitorForceAssignmentAssignUpdateRemoveAndRename() {
        let managed = """
        [workspace-to-monitor-force-assignment]
        1 = ['built-in', 'main']
        2 = 'main'

        [gaps]
        inner.horizontal = 8
        """
        #expect(DesktopConfig.isForceAssigned("1", in: managed))
        #expect(!DesktopConfig.isForceAssigned("7", in: managed))

        let added = DesktopConfig.assignMonitor(desktop: "7", monitorName: "ARZOPA", isMain: false, in: managed)
        #expect(added.contains("7 = ['ARZOPA', 'main']"))
        #expect(added.contains("[gaps]\ninner.horizontal = 8"))

        let moved = DesktopConfig.assignMonitor(desktop: "2", monitorName: "Built-in Retina Display", isMain: false, in: added)
        #expect(moved.contains("2 = ['built-in', 'main']"))

        let renamed = DesktopConfig.renameMonitorAssignment(from: "7", to: "extra", in: moved)
        #expect(renamed.contains("extra = ['ARZOPA', 'main']"))
        #expect(!renamed.contains("\n7 = "))

        let cleaned = DesktopConfig.removeMonitorAssignment(desktop: "extra", from: renamed)
        #expect(!cleaned.contains("extra = "))
        #expect(cleaned.contains("1 = ['built-in', 'main']"))
    }
}
