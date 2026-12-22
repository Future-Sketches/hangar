import Testing
@testable import CompanionCore

@Suite struct SetupSwitcherTests {
    static let samsung = DisplayIdentity(vendor: 0x10, model: 1, serial: 111, name: "SAMSUNG")
    static let arzopa = DisplayIdentity(vendor: 0x20, model: 2, serial: 222, name: "ARZOPA")
    static let builtin = DisplayIdentity(vendor: 0x610, model: 3, serial: 0, name: "Built-in Retina Display")
    static let lg = DisplayIdentity(vendor: 0x30, model: 4, serial: 5, name: "LG 27")
    static let desk = ScreenFingerprint(displays: [samsung, arzopa, builtin])
    static let two = ScreenFingerprint(displays: [samsung, builtin])
    static let laptop = ScreenFingerprint(displays: [builtin])
    static let base = "a = 1\n\n[key-mapping]\npreset = 'qwerty'\n"
    static let deskText = "[gaps]\ninner.horizontal = 8\n"
    static let laptopText = "[gaps]\ninner.horizontal = 2\n"

    struct Env {
        let dir = makeTempDir()
        let runner = FakeRunner()
        let version: SemVer
        var config: FileURL { child(dir, "aerospace.toml") }
        let deskSetup: Setup
        let laptopSetup: Setup

        init(version: SemVer = SemVer(0, 21, 3), withSetups: Bool = true, file: String? = nil) {
            self.version = version
            deskSetup = makeSetup("Desk", SetupSwitcherTests.desk, text: SetupSwitcherTests.deskText, used: 2)
            laptopSetup = makeSetup("Laptop only", SetupSwitcherTests.laptop, text: SetupSwitcherTests.laptopText, used: 1)
            if withSetups { try! store.save([deskSetup, laptopSetup]) }
            writeFile(file ?? ConfigDocument(base: SetupSwitcherTests.base, managed: SetupSwitcherTests.laptopText).render(),
                      to: config)
        }
        var store: SetupStore { SetupStore(directory: child(dir, "support")) }
        var writer: SafeWriter {
            SafeWriter(configURL: config,
                       backups: BackupStore(directory: child(dir, "backups"), trash: mover(into: child(dir, "trash"))),
                       runner: runner)
        }
        func switcher(_ w: SafeWriter? = nil) -> SetupSwitcher {
            SetupSwitcher(store: store, writer: w ?? writer, configURL: config, version: version,
                          debounce: .milliseconds(40))
        }
        var reloads: Int { runner.calls.filter { $0 == ["reload-config", "--no-gui"] }.count }
    }

    @Test func stormSettlingOnCurrentSetupWritesNothing() async throws {
        let env = Env()
        try? await Task.sleep(for: .milliseconds(1))
        let sw = env.switcher()
        let fps = [Self.desk, Self.two, Self.laptop]
        var tasks: [Task<SwitchNotice, Never>] = []
        for fp in fps {
            tasks.append(Task { await sw.displaysChanged(fp) })
            try await Task.sleep(for: .milliseconds(1))
        }
        var notices: [SwitchNotice] = []
        for t in tasks { notices.append(await t.value) }
        #expect(notices.dropLast().allSatisfy { $0 == .none })
        // The file already carried the laptop text, so nothing is written: still exactly zero reloads.
        #expect(notices.last == SwitchNotice.none)
        #expect(env.reloads == 0)
    }

    @Test func aSwitchLeavesEveryByteOutsideTheBlockAlone() async throws {
        // CRLF, mixed endings, no blank line before the block, text after it, indentation and trailing spaces.
        let s = ConfigDocument.startMarker, e = ConfigDocument.endMarker
        let file = "  a = 1   \r\n[key-mapping]\n\(s)\r\n[gaps]\r\ninner.horizontal = 8\r\n\(e)\r\n\tafter = 'caf\u{E9}'  \n"
        let env = Env(file: file)
        let sw = env.switcher()
        _ = await sw.displaysChanged(Self.desk) // the file already is the desk setup: this just takes it in
        let notice = await sw.displaysChanged(Self.laptop)
        #expect(notice == .switched(to: "Laptop only"))
        let expected = "  a = 1   \r\n[key-mapping]\n\(s)\r\n[gaps]\r\ninner.horizontal = 2\r\n\(e)\r\n\tafter = 'caf\u{E9}'  \n"
        #expect(Array(readFile(env.config).utf8) == Array(expected.utf8))
    }

    @Test func disconnectStormSwitchesOnce() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher()
        var tasks: [Task<SwitchNotice, Never>] = []
        for fp in [Self.desk, Self.two, Self.laptop] {
            tasks.append(Task { await sw.displaysChanged(fp) })
            try await Task.sleep(for: .milliseconds(1))
        }
        var notices: [SwitchNotice] = []
        for t in tasks { notices.append(await t.value) }
        #expect(notices == [.none, .none, .switched(to: "Laptop only")])
        #expect(env.reloads == 1)
        #expect(readFile(env.config) == ConfigDocument(base: Self.base, managed: Self.laptopText).render())
    }

    @Test func firstRunImportsWithoutWriting() async throws {
        let original = try fixture("aerospace-sample.toml")
        let env = Env(withSetups: false, file: original)
        let notice = await env.switcher().displaysChanged(Self.desk)
        #expect(notice == .firstRunImported(setup: "SAMSUNG + ARZOPA + laptop"))
        #expect(readFile(env.config) == original)
        #expect(env.runner.calls.isEmpty)
        let saved = try env.store.load()
        #expect(saved.count == 1)
        #expect(saved[0].managedText.contains("[gaps]"))
        #expect(saved[0].managedText.contains("1 = ['built-in', 'main']"))
    }

    @Test func firstSwitchAfterFirstRunLeavesNoDuplicateTables() async throws {
        let original = try fixture("aerospace-sample.toml")
        let env = Env(withSetups: false, file: original)
        let sw = env.switcher()
        _ = await sw.displaysChanged(Self.desk)
        // New screens → closest setup (the only one), which rewrites the file with base + block.
        let notice = await sw.displaysChanged(Self.laptop)
        guard case .usingClosest = notice else { Issue.record("expected usingClosest, got \(notice)"); return }
        let out = readFile(env.config)
        #expect(out.components(separatedBy: "[gaps]").count == 2)
        #expect(out.components(separatedBy: "[workspace-to-monitor-force-assignment]").count == 2)
        #expect(out.contains(ConfigDocument.startMarker))
        #expect(out.contains("[[on-window-detected]]"))
    }

    @Test func exactSwitch() async throws {
        let env = Env()
        let notice = await env.switcher().displaysChanged(Self.desk)
        #expect(notice == .switched(to: "Desk"))
        #expect(readFile(env.config) == ConfigDocument(base: Self.base, managed: Self.deskText).render())
        #expect(env.reloads == 1)
    }

    @Test func reportsTheActiveSetup() async throws {
        let env = Env()
        let sw = env.switcher()
        #expect(await sw.activeSetupName() == nil)
        _ = await sw.displaysChanged(Self.desk)
        #expect(await sw.activeSetupName() == "Desk")
    }

    @Test func unknownUsesClosest() async throws {
        let env = Env()
        let fp = ScreenFingerprint(displays: [Self.samsung, Self.arzopa, Self.builtin, Self.lg])
        let notice = await env.switcher().displaysChanged(fp)
        #expect(notice == .usingClosest(setup: "Desk", newName: "SAMSUNG + ARZOPA + LG 27 + laptop", fingerprint: fp))
        #expect(readFile(env.config).contains(Self.deskText))
    }

    @Test func sameSetupNoReload() async throws {
        let env = Env()
        let notice = await env.switcher().displaysChanged(Self.laptop)
        #expect(notice == .none)
        #expect(env.runner.calls.isEmpty)
    }

    @Test func handEditImported() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let w = env.writer
        let sw = env.switcher(w)
        // The app writes once (laptop → desk is not needed: seed with a switch to Laptop and back).
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        #expect(await sw.displaysChanged(Self.desk) == .switched(to: "Desk"))
        // The user edits by hand: a comment in the base, and a gap tweak inside the block.
        let edited = "# my note\n" + readFile(env.config).replacing("inner.horizontal = 8", with: "inner.horizontal = 12")
        writeFile(edited, to: env.config)
        let notice = await sw.displaysChanged(Self.desk)
        #expect(notice == .importedHandEdit)
        #expect(readFile(env.config) == edited)
        let saved = try env.store.load()
        #expect(saved.first { $0.name == "Desk" }?.managedText.contains("inner.horizontal = 12") == true)
        // and the next real switch keeps the comment
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        #expect(readFile(env.config).hasPrefix("# my note\n"))
        // a second look at the same edit is not reported again
        #expect(await sw.displaysChanged(Self.laptop) == .none)
    }

    @Test func handEditIsNotAcknowledgedWhenItCannotBeSaved() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher(env.writer)
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        #expect(await sw.displaysChanged(Self.desk) == .switched(to: "Desk"))
        let edited = readFile(env.config).replacing("inner.horizontal = 8", with: "inner.horizontal = 12")
        writeFile(edited, to: env.config)
        setWritable(child(env.dir, "support"), false)
        let first = await sw.displaysChanged(Self.laptop)
        setWritable(child(env.dir, "support"), true)
        guard case .rejected = first else { Issue.record("expected a rejection, got \(first)"); return }
        #expect(readFile(env.config) == edited) // the edit is still there, not overwritten
        // The edit was not marked as taken in, so the next look still finds it and saves it.
        #expect(await sw.displaysChanged(Self.desk) == .importedHandEdit)
        #expect(try env.store.load().first { $0.name == "Desk" }?.managedText.contains("inner.horizontal = 12") == true)
    }

    @Test func handEditBeforeAManualChoiceIsKept() async throws {
        let env = Env()
        let sw = env.switcher()
        // The app's own write comes from choose(), with no displaysChanged before it.
        #expect(await sw.choose(env.deskSetup.id) == .switched(to: "Desk"))
        let edited = readFile(env.config).replacing("inner.horizontal = 8", with: "inner.horizontal = 12")
        writeFile(edited, to: env.config)
        #expect(await sw.choose(env.laptopSetup.id) == .switched(to: "Laptop only"))
        let saved = try env.store.load()
        #expect(saved.first { $0.name == "Desk" }?.managedText.contains("inner.horizontal = 12") == true)
    }

    @Test func unknownMajorIsReadOnly() async throws {
        let env = Env(version: SemVer(1, 0, 0))
        let before = readFile(env.config)
        let notice = await env.switcher().displaysChanged(Self.desk)
        #expect(notice == .readOnly(version: "1.0.0"))
        #expect(readFile(env.config) == before)
        #expect(env.runner.calls.isEmpty)
    }

    @Test func rejectedIsReported() async throws {
        let env = Env()
        env.runner.set(["reload-config", "--dry-run", "--no-gui"], CommandResult(stdout: "Bad key", exitCode: 1))
        #expect(await env.switcher().displaysChanged(Self.desk) == .rejected("Bad key"))
    }

    @Test func manualChoiceHoldsUntilScreensChange() async throws {
        let env = Env()
        let sw = env.switcher()
        #expect(await sw.displaysChanged(Self.laptop) == .none)
        #expect(await sw.choose(env.deskSetup.id) == .switched(to: "Desk"))
        // same screens fire again: the manual pick stays
        #expect(await sw.displaysChanged(Self.laptop) == .none)
        #expect(readFile(env.config).contains(Self.deskText))
        // screens really change: automatic again
        #expect(await sw.displaysChanged(Self.two) == .usingClosest(setup: "Desk", newName: "SAMSUNG + laptop", fingerprint: Self.two))
    }

    @Test func saveAsNewKeepsCurrentBlock() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher()
        let notice = await sw.saveAsNew(name: "Desk + LG", fingerprint: ScreenFingerprint(displays: [Self.lg, Self.builtin]))
        #expect(notice == .switched(to: "Desk + LG"))
        let saved = try env.store.load()
        #expect(saved.count == 3)
        #expect(saved.first { $0.name == "Desk + LG" }?.managedText == Self.deskText)
    }

    // MARK: Final review fixes

    @Test func handEditKeptWhenNothingWasWrittenThisRun() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher()
        #expect(await sw.displaysChanged(Self.desk) == SwitchNotice.none) // matches the file: no write
        writeFile(readFile(env.config).replacing("inner.horizontal = 8", with: "inner.horizontal = 12"), to: env.config)
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        #expect(try env.store.load().first { $0.name == "Desk" }?.managedText.contains("inner.horizontal = 12") == true)
        #expect(await sw.displaysChanged(Self.desk) == .switched(to: "Desk"))
        #expect(readFile(env.config).contains("inner.horizontal = 12"))
    }

    @Test func handEditWhileTheAppWasQuitIsKept() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        #expect(await env.switcher().displaysChanged(Self.desk) == SwitchNotice.none)
        writeFile(readFile(env.config).replacing("inner.horizontal = 8", with: "inner.horizontal = 12"), to: env.config)
        // a new process: fresh switcher and writer, only the files on disk carry over
        let sw2 = env.switcher()
        #expect(await sw2.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        #expect(try env.store.load().first { $0.name == "Desk" }?.managedText.contains("inner.horizontal = 12") == true)
    }

    @Test func editedBlockWithNoRecordIsImportedIntoTheMatchedSetup() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: "[gaps]\ninner.horizontal = 12\n").render())
        #expect(await env.switcher().displaysChanged(Self.desk) == .importedHandEdit)
        #expect(try env.store.load().first { $0.name == "Desk" }?.managedText.contains("inner.horizontal = 12") == true)
        #expect(env.reloads == 0)
    }

    @Test func oddMarkersRefuseAndWriteNothing() async throws {
        let odd = Self.base + "\n" + ConfigDocument.startMarker + "\n# my own words\n"
        let env = Env(file: odd)
        guard case .rejected(let why) = await env.switcher().displaysChanged(Self.desk) else {
            Issue.record("expected rejected"); return
        }
        #expect(why.contains("Nothing was changed"))
        #expect(readFile(env.config) == odd)
        #expect(env.runner.calls.isEmpty)
    }

    @Test func baseTablesAreStrippedOnlyOnceThenRefused() async throws {
        let env = Env(file: Self.base + "\n[gaps]\ninner.vertical = 5\n")
        let sw = env.switcher()
        // first write: the legacy table moves out of the base (it was imported into the setup)
        #expect(await sw.displaysChanged(Self.desk) == .switched(to: "Desk"))
        #expect(!readFile(env.config).components(separatedBy: ConfigDocument.startMarker)[0].contains("[gaps]"))
        // later, a table in the base is not ours to delete
        let edited = "[gaps]\ninner.vertical = 9\n" + readFile(env.config)
        writeFile(edited, to: env.config)
        guard case .rejected(let why) = await sw.displaysChanged(Self.laptop) else {
            Issue.record("expected rejected"); return
        }
        #expect(why.contains("[gaps]") && why.contains("Nothing was changed"))
        #expect(readFile(env.config) == edited)
        // ...also after a restart
        guard case .rejected = await env.switcher().displaysChanged(Self.two) else {
            Issue.record("expected rejected after restart"); return
        }
        #expect(readFile(env.config) == edited)
    }

    @Test func editDuringTheWriteIsImportedOnRetry() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher()
        #expect(await sw.displaysChanged(Self.desk) == SwitchNotice.none) // Desk is active
        let url = env.config
        env.runner.once(during: ["list-monitors", "--count"]) {
            writeFile(readFile(url).replacing("inner.horizontal = 8", with: "inner.horizontal = 12"), to: url)
        }
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        #expect(try env.store.load().first { $0.name == "Desk" }?.managedText.contains("inner.horizontal = 12") == true)
        #expect(readFile(env.config).contains(Self.laptopText))
    }

    @Test func upgradeToUnknownMajorWhileRunningGoesReadOnly() async throws {
        let env = Env()
        let sw = SetupSwitcher(store: env.store, writer: env.writer, configURL: env.config, version: SemVer(0, 21, 3),
                               liveVersion: { SemVer(1, 0, 0) }, debounce: .milliseconds(40))
        let before = readFile(env.config)
        #expect(await sw.displaysChanged(Self.desk) == .readOnly(version: "1.0.0"))
        #expect(await sw.choose(env.deskSetup.id) == .readOnly(version: "1.0.0"))
        #expect(await sw.saveAsNew(name: "X", fingerprint: Self.two) == .readOnly(version: "1.0.0"))
        #expect(readFile(env.config) == before)
        #expect(env.runner.calls.isEmpty)
    }

    @Test func undoRestoresTheLastBackupAndStaysPut() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher(env.writer)
        let original = readFile(env.config)
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        #expect(await sw.undo() == .write(.applied))
        #expect(readFile(env.config) == original)
        // The undo is not mistaken for a hand edit, and the same screens don't put the setup back.
        #expect(await sw.displaysChanged(Self.laptop) == SwitchNotice.none)
        #expect(readFile(env.config) == original)
    }

    @Test func undoRefusesToDropAHandEdit() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher(env.writer)
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        let edited = "# mine\n" + readFile(env.config)
        writeFile(edited, to: env.config)
        #expect(await sw.undo() == .editedSince)
        #expect(readFile(env.config) == edited)
        #expect(env.reloads == 1) // only the first write ever reloaded
    }

    @Test func undoIsGatedOnTheLiveVersion() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = SetupSwitcher(store: env.store, writer: env.writer, configURL: env.config, version: SemVer(0, 21, 3),
                               liveVersion: { SemVer(1, 0, 0) }, debounce: .milliseconds(40))
        let before = readFile(env.config)
        #expect(await sw.undo() == .readOnly(version: "1.0.0"))
        #expect(readFile(env.config) == before)
        #expect(env.runner.calls.isEmpty)
    }

    @Test func configProblemNamesTheTablesThatCameBack() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher(env.writer)
        #expect(await sw.configProblem() == nil)
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        #expect(await sw.configProblem() == nil)
        writeFile("[workspace-to-monitor-force-assignment]\n9 = 'main'\n\n" + readFile(env.config), to: env.config)
        #expect(await sw.configProblem() == .baseTables(["[workspace-to-monitor-force-assignment]"]))
        #expect(ConfigProblem.baseTables(["[gaps]"]).message.contains("[gaps]"))
    }

    @Test func movingTablesIntoTheSetupGoesThroughTheWriterWithABackup() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher(env.writer)
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        let backupsBefore = fileCount(child(env.dir, "backups"))
        writeFile("[workspace-to-monitor-force-assignment]\n9 = 'main'\n\n" + readFile(env.config), to: env.config)
        #expect(await sw.moveBaseTablesIntoSetup() == .movedTables(setup: "Laptop only"))
        let text = readFile(env.config)
        let doc = try ConfigDocument.parse(text)
        #expect(!doc.base.contains("[workspace-to-monitor-force-assignment]"))
        #expect(doc.managed?.contains("9 = 'main'") == true && doc.managed?.contains("inner.horizontal = 2") == true)
        #expect(fileCount(child(env.dir, "backups")) == backupsBefore + 1)
        #expect(env.runner.calls.contains(["reload-config", "--dry-run", "--no-gui"]))
        #expect(await sw.configProblem() == nil)
        // the setup remembers it, so the next switch keeps it
        #expect(try env.store.load().first { $0.name == "Laptop only" }?.managedText.contains("9 = 'main'") == true)
        #expect(await sw.displaysChanged(Self.laptop) == SwitchNotice.none)
    }

    @Test func movingTablesWithAClashingKeyChangesNothing() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher(env.writer)
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        writeFile("[gaps]\ninner.horizontal = 99\n\n" + readFile(env.config), to: env.config)
        let edited = readFile(env.config)
        guard case .rejected(let why) = await sw.moveBaseTablesIntoSetup() else { Issue.record("expected rejected"); return }
        #expect(why.contains("[gaps] inner.horizontal") && why.contains("Nothing was changed"))
        #expect(readFile(env.config) == edited)
    }

    @Test func outOfOrderBurstSettlesOnWhoIsPluggedInWhenItIsQuiet() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        // The last notification to arrive carries a stale picture (desk); the screens really are the laptop alone.
        let sw = SetupSwitcher(store: env.store, writer: env.writer, configURL: env.config, version: env.version,
                               fingerprintNow: { SetupSwitcherTests.laptop }, debounce: .milliseconds(40))
        var tasks: [Task<SwitchNotice, Never>] = []
        for fp in [Self.laptop, Self.desk, Self.two, Self.laptop, Self.desk] {
            tasks.append(Task { await sw.displaysChanged(fp) })
            try await Task.sleep(for: .milliseconds(1))
        }
        var notices: [SwitchNotice] = []
        for t in tasks { notices.append(await t.value) }
        #expect(notices == [.none, .none, .none, .none, .switched(to: "Laptop only")])
        #expect(env.reloads == 1)
        #expect(readFile(env.config) == ConfigDocument(base: Self.base, managed: Self.laptopText).render())
    }

    @Test func aWakeThatChangesNothingWritesNothingAndSaysNothing() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher(env.writer)
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        let reloads = env.reloads, calls = env.runner.calls.count
        // wake + screen-parameter notifications, in either order, any number of times
        for fp in [Self.laptop, Self.laptop] { #expect(await sw.displaysChanged(fp) == SwitchNotice.none) }
        #expect(env.reloads == reloads)
        #expect(env.runner.calls.count == calls)
    }

    @Test func anUnknownScreenComboIsToastedOnceNotOnEveryWake() async throws {
        let env = Env()
        let sw = env.switcher(env.writer)
        let odd = ScreenFingerprint(displays: [Self.lg, Self.builtin])
        guard case .usingClosest = await sw.displaysChanged(odd) else { Issue.record("expected usingClosest"); return }
        let reloads = env.reloads
        #expect(await sw.displaysChanged(odd) == SwitchNotice.none) // wake: same screens
        #expect(env.reloads == reloads)
    }

    @Test func undoStillRefusesAfterASettleHasTakenTheHandEditIn() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher(env.writer)
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        let edited = "# mine\n" + readFile(env.config)
        writeFile(edited, to: env.config)
        // A wake / settle looks at the screens and absorbs the edit: that is not the app writing.
        #expect(await sw.displaysChanged(Self.laptop) == .importedHandEdit)
        #expect(await sw.undo() == .editedSince)
        #expect(readFile(env.config) == edited)
    }

    @Test func applyBaseEditValidatesBacksUpPreservesBlockAndSupportsUndo() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.laptopText).render())
        let sw = env.switcher(env.writer)
        let before = readFile(env.config)
        let result = await sw.applyBaseEdit { base in
            .success(base.replacing("preset = 'qwerty'", with: "preset = 'dvorak'"))
        }
        #expect(result == .applied)
        #expect(readFile(env.config).contains("preset = 'dvorak'"))
        #expect(readFile(env.config).contains(Self.laptopText))
        #expect(env.runner.calls.contains(["reload-config", "--dry-run", "--no-gui"]))
        #expect(env.reloads == 1)
        #expect(fileCount(child(env.dir, "backups")) == 1)
        // Next settle recognizes our own write (not a hand edit) and does not reload.
        #expect(await sw.displaysChanged(Self.laptop) == SwitchNotice.none)
        // Undo immediately reverts the settings edit.
        #expect(await sw.undo() == .write(.applied))
        #expect(readFile(env.config) == before)
    }

    @Test func applyBaseEditRejectsWhenDryRunFailsAndRestoresOriginal() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.laptopText).render())
        let sw = env.switcher(env.writer)
        let before = readFile(env.config)
        env.runner.set(["reload-config", "--dry-run", "--no-gui"], CommandResult(stdout: "bad syntax", exitCode: 1))
        let result = await sw.applyBaseEdit { .success($0 + "\nbroken = [") }
        #expect(result == .rejected("bad syntax"))
        #expect(readFile(env.config) == before)
        #expect(fileCount(child(env.dir, "backups")) == 0)
    }

    @Test func applyBaseEditRespectsReadOnlyVersionGateAndDamagedMarkers() async throws {
        let envReadOnly = Env(version: SemVer(1, 0, 0))
        let r1 = await envReadOnly.switcher().applyBaseEdit { .success($0 + "\nx = 1\n") }
        #expect(r1 == .readOnly(version: "1.0.0"))

        let envDamaged = Env(file: "a = 1\n" + ConfigDocument.startMarker + "\n")
        let r2 = await envDamaged.switcher().applyBaseEdit { .success($0 + "\nx = 1\n") }
        guard case .rejected(let why) = r2 else { Issue.record("expected rejected, got \(r2)"); return }
        #expect(why.contains("damaged"))
    }

    @Test func applyBaseEditRetriesOnceWhenConfigChangesOnDiskDuringProbe() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.laptopText).render())
        let sw = env.switcher(env.writer)
        let configURL = env.config
        env.runner.once(during: ["list-monitors", "--count"]) {
            writeFile("# concurrent edit\n" + readFile(configURL), to: configURL)
        }
        let result = await sw.applyBaseEdit { base in
            .success(base.replacing("preset = 'qwerty'", with: "preset = 'colemak'"))
        }
        #expect(result == .applied)
        let final = readFile(env.config)
        #expect(final.contains("# concurrent edit"))
        #expect(final.contains("preset = 'colemak'"))
    }

    @Test func applyConfigEditUpdatesBaseAndManagedBlockKeepsSetupInSyncAndSupportsUndo() async throws {
        let env = Env(file: ConfigDocument(base: Self.base, managed: Self.deskText).render())
        let sw = env.switcher(env.writer)
        #expect(await sw.displaysChanged(Self.desk) == SwitchNotice.none)
        let before = readFile(env.config)

        let result = await sw.applyConfigEdit { base, managed in
            let newBase = base + "persistent-workspaces = ['1', '2', '7']\n"
            let newManaged = DesktopConfig.assignMonitor(
                desktop: "7",
                monitorName: "ARZOPA",
                isMain: false,
                in: managed ?? ""
            )
            return .success((newBase, newManaged))
        }
        #expect(result == .applied)
        let after = readFile(env.config)
        #expect(after.contains("persistent-workspaces = ['1', '2', '7']"))
        #expect(after.contains("7 = ['ARZOPA', 'main']"))
        // Next settle does not revert our managed-block edit.
        #expect(await sw.displaysChanged(Self.desk) == SwitchNotice.none)
        #expect(readFile(env.config) == after)
        // Undo reverts both base and managed block together.
        #expect(await sw.undo() == .write(.applied))
        #expect(readFile(env.config) == before)
    }

    // MARK: Undo past adoption & refused automatic switch notification

    @Test func undoAfterInitialAdoptionReAdoptsAndKeepsSetupSwitchingWorking() async throws {
        // Pre-adoption config: [gaps] sits in base, no managed block yet.
        let preAdoption = Self.base + "\n" + Self.deskText
        let env = Env(file: preAdoption)
        let sw = env.switcher(env.writer)

        // First write adopts the file while switching to Laptop only; backup #1 is pre-adoption.
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        #expect(readFile(env.config).contains(ConfigDocument.startMarker))
        #expect(readFile(env.config).contains(Self.laptopText))

        // Undo restores Desk's tables from backup #1, re-adopted inside the managed block (never bare in base).
        #expect(await sw.undo() == .write(.applied))
        let afterUndo = readFile(env.config)
        let doc = try ConfigDocument.parse(afterUndo)
        #expect(doc.managed != nil)
        #expect(doc.managed?.contains("inner.horizontal = 8") == true)
        #expect(ConfigDocument.extractSetupTables(from: doc.base).setupText.isEmpty)
        #expect(await sw.configProblem() == nil)

        // Setup switching still works immediately on the next display change (not refused).
        // Desk is already active in the file after Undo, so settling on Desk is a clean no-op,
        // and switching to Laptop and back to Desk both succeed.
        #expect(await sw.displaysChanged(Self.desk) == SwitchNotice.none)
        #expect(await sw.displaysChanged(Self.laptop) == .switched(to: "Laptop only"))
        #expect(await sw.displaysChanged(Self.desk) == .switched(to: "Desk"))
    }

    @Test func undoImmediatelyAfterSameTableAdoptionIsANoOpAndStaysAdopted() async throws {
        // First run imports the user's original pre-adoption file, then first switch adopts it with the same tables.
        let original = try fixture("aerospace-sample.toml")
        let env = Env(withSetups: false, file: original)
        let sw = env.switcher(env.writer)
        _ = await sw.displaysChanged(Self.desk)
        guard case .usingClosest = await sw.displaysChanged(Self.laptop) else {
            Issue.record("expected usingClosest adoption write")
            return
        }
        let adopted = readFile(env.config)

        // Undoing would only strip the markers back to pre-adoption with identical content → unchanged.
        #expect(await sw.undo() == .write(.unchanged))
        #expect(readFile(env.config) == adopted)
        #expect(await sw.configProblem() == nil)
    }

    @Test func refusedAutomaticDisplaySwitchPostsOneNotificationUntilResolved() {
        var tracker = SwitchRefusalTracker()
        let problem = ConfigProblem.baseTables(["[gaps]", "[workspace-to-monitor-force-assignment]"])
        let refused = SwitchNotice.rejected(
            "Your config has a [gaps] or [workspace-to-monitor-force-assignment] table outside the managed block."
        )

        // First automatic refusal posts one notification.
        let first = tracker.evaluate(notice: refused, problem: problem, automatic: true)
        guard case .post(let alert) = first else {
            Issue.record("expected .post, got \(first)")
            return
        }
        #expect(alert.id == SwitchRefusalNotification.identifier)
        #expect(alert.body == problem.message)
        #expect(alert.problem == problem)

        // Repeated display-change / wake refusal with the same problem does not re-notify.
        #expect(tracker.evaluate(notice: refused, problem: problem, automatic: true) == .ignore)

        // Manual refusal does not post a background user notification either.
        var fresh = SwitchRefusalTracker()
        #expect(fresh.evaluate(notice: refused, problem: problem, automatic: false) == .ignore)

        // Once the user fixes it ("Move them into this setup"), the notification clears and re-arms.
        #expect(tracker.evaluate(notice: .movedTables(setup: "Desk"), problem: nil, automatic: false) == .clear)
        #expect(tracker.evaluate(notice: .switched(to: "Desk"), problem: nil, automatic: true) == .ignore)

        // A future refusal notifies again.
        guard case .post = tracker.evaluate(notice: refused, problem: problem, automatic: true) else {
            Issue.record("expected re-armed .post after resolution")
            return
        }
    }
}
