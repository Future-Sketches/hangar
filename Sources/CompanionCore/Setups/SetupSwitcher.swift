import Foundation

public enum SwitchNotice: Equatable, Sendable {
    case switched(to: String)
    case usingClosest(setup: String, newName: String, fingerprint: ScreenFingerprint)
    case importedHandEdit
    case movedTables(setup: String)
    case firstRunImported(setup: String)
    case rejected(String)
    case readOnly(version: String)
    /// Written and valid, but AeroSpace never confirmed the reload.
    case notConfirmed(String)
    /// AeroSpace isn't answering: nothing was tried or written.
    case notResponding
    case none

    /// Did the live config change (so shortcuts may have too)? Only then is it worth spawning CLI calls to re-read them.
    public var changedConfig: Bool {
        switch self {
        case .switched, .usingClosest, .importedHandEdit, .movedTables, .notConfirmed: true
        case .firstRunImported, .rejected, .readOnly, .notResponding, .none: false
        }
    }
}

/// Why the app can't switch setups right now, in words for the status line and the menu.
public enum ConfigProblem: Equatable, Sendable {
    /// `[gaps]` and/or `[workspace-to-monitor-force-assignment]` are back above the managed block.
    case baseTables([String])
    case damagedBlock

    public var message: String {
        switch self {
        case .baseTables(let names):
            let list = names.joined(separator: " and ")
            return "Your config has \(list) above the managed block, so setups can't switch. Move \(names.count == 1 ? "it" : "them") into this setup to fix that."
        case .damagedBlock: return SetupSwitcher.oddMarkersMessage
        }
    }
}

public enum UndoResult: Equatable, Sendable {
    case write(WriteOutcome)
    case readOnly(version: String)
    /// The file was edited by hand after the app's last write: undoing would throw that edit away.
    case editedSince
    case notResponding
}

public struct BaseEditError: Error, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

public enum BaseEditResult: Equatable, Sendable {
    case applied
    case unchanged
    case notConfirmed
    case rejected(String)
    case readOnly(version: String)
    case notResponding
}

/// Picks and applies the setup for the connected screens. The base is always the live file's
/// own text; only the managed block comes from a setup.
public actor SetupSwitcher {
    private let store: SetupStore
    private let writer: SafeWriter
    private let configURL: URL
    private var version: SemVer
    private let liveVersion: (@Sendable () async -> SemVer?)?
    private let clock: any Clock<Duration>
    private let debounce: Duration
    private let fingerprintNow: (@Sendable () async -> ScreenFingerprint)?
    private let health: CLIHealth?

    private var generation = 0
    private var processing = false
    private var manualOverride = false
    private var lastFingerprint: ScreenFingerprint?
    private var state: SwitcherState
    private var seenWriterHash: String?
    private var activeSetupId: UUID? {
        get { state.activeSetupId }
        set { state.activeSetupId = newValue; persist() }
    }
    private var knownHash: String? { state.lastWrittenHash }

    public init(
        store: SetupStore, writer: SafeWriter, configURL: URL, version: SemVer,
        liveVersion: (@Sendable () async -> SemVer?)? = nil,
        fingerprintNow: (@Sendable () async -> ScreenFingerprint)? = nil,
        clock: any Clock<Duration> = ContinuousClock(), debounce: Duration = .seconds(2),
        health: CLIHealth? = nil
    ) {
        self.health = health
        self.fingerprintNow = fingerprintNow
        self.store = store
        self.writer = writer
        self.configURL = configURL.resolvingSymlinksInPath()
        self.version = version
        self.liveVersion = liveVersion
        self.clock = clock
        self.debounce = debounce
        self.state = store.loadState()
    }

    /// Gate on the AeroSpace that is running now, not the one we met at launch.
    private func readOnlyNotice() async -> SwitchNotice? {
        if health?.isHung == true {
            DiagLog.shared.log("switcher", "paused: AeroSpace isn't responding")
            return .notResponding
        }
        if let live = await liveVersion?() { version = live }
        if !AppStatus.isSupportedVersion(version) {
            DiagLog.shared.log("switcher", "refused: read-only for AeroSpace \(version.description)")
            return .readOnly(version: version.description)
        }
        return nil
    }

    private func persist() { store.saveState(state) }

    private func setKnownHash(_ hash: String?) {
        state.lastWrittenHash = hash
        persist()
    }

    // MARK: Public

    /// Waits for `debounce` of silence; a newer call cancels this one (returns `.none`).
    public func displaysChanged(_ fp: ScreenFingerprint) async -> SwitchNotice {
        generation += 1
        let mine = generation
        do { try await clock.sleep(for: debounce) } catch { return .none }
        guard mine == generation else { return .none }
        while processing {
            try? await clock.sleep(for: .milliseconds(10))
            if mine != generation { return .none }
        }
        processing = true
        defer { processing = false }
        // macOS sends its notifications in odd order; what counts is who is plugged in once it is quiet.
        let settled = await fingerprintNow?() ?? fp
        DiagLog.shared.log("display", "settled on \(settled.displays.count) screens: \(settled.summary)")
        let notice = await handleDisplays(settled)
        DiagLog.shared.log("switcher", "displays → \(notice)")
        return notice
    }

    /// A manual pick. It stays until the screens change again.
    public func choose(_ setupId: UUID) async -> SwitchNotice {
        if let notice = await readOnlyNotice() { return notice }
        await refreshWriterHash()
        var setups: [Setup]
        do { setups = try store.load() } catch { return .rejected("Couldn't read the saved setups.") }
        do { _ = try importHandEdit(&setups, fp: nil) } catch { return .rejected(Self.editNotSavedMessage) }
        guard let target = setups.first(where: { $0.id == setupId }) else { return .none }
        manualOverride = true
        DiagLog.shared.log("switcher", "manual pick: \(target.name)")
        switch await write(target, setups: &setups) {
        case .applied, .unchanged: return .switched(to: target.name)
        case .unconfirmed: return .notConfirmed(target.name)
        case .failure(let notice): return notice
        }
    }

    /// Saves the block in the live file (else the active setup's) under a new name and fingerprint.
    public func saveAsNew(name: String, fingerprint: ScreenFingerprint) async -> SwitchNotice {
        if let notice = await readOnlyNotice() { return notice }
        await refreshWriterHash()
        var setups: [Setup]
        do { setups = try store.load() } catch { return .rejected("Couldn't read the saved setups.") }
        do { _ = try importHandEdit(&setups, fp: nil) } catch { return .rejected(Self.editNotSavedMessage) }
        guard let doc = try? ConfigDocument.parse(readText()) else { return .rejected(Self.oddMarkersMessage) }
        let live = doc.managed
        let text = live ?? setups.first { $0.id == activeSetupId }?.managedText ?? ""
        let setup = Setup(id: UUID(), name: name, fingerprint: fingerprint, managedText: text, lastUsed: Date())
        setups.append(setup)
        do { try store.save(setups) } catch { return .rejected("Couldn't save the setup.") }
        activeSetupId = setup.id
        lastFingerprint = fingerprint
        return .switched(to: name)
    }

    /// Restores the newest backup, but only over a file the app itself left: a hand edit made since
    /// is never discarded (spec, decision 2: nothing is overwritten). Same live-version gate as every write.
    ///
    /// Never leaves an already-adopted config without its managed block: if the newest backup came
    /// from before Hangar adopted `~/.aerospace.toml` (no managed block), its setup tables are
    /// re-adopted into the managed block in the same write so setup switching keeps working.
    public func undo() async -> UndoResult {
        if let notice = await readOnlyNotice() {
            if case .readOnly(let v) = notice { return .readOnly(version: v) }
            return .notResponding
        }
        await refreshWriterHash()
        let current = readText()
        if let known = state.lastAppWriteHash ?? knownHash, configHash(current) != known { return .editedSince }
        let outcome: WriteOutcome
        if state.baseTablesStripped {
            guard let backupText = await writer.latestBackupText() else { return .write(.unchanged) }
            guard let doc = try? ConfigDocument.parse(backupText) else {
                return .write(.rejected(reason: Self.oddMarkersMessage))
            }
            if doc.managed == nil {
                let cut = ConfigDocument.extractSetupTables(from: doc.base)
                let reAdopted = ConfigDocument(base: cut.base, managed: cut.setupText).render()
                outcome = await writer.apply(reAdopted, expectingCurrentHash: configHash(current))
            } else {
                outcome = await writer.undoLast()
            }
        } else {
            outcome = await writer.undoLast()
        }
        DiagLog.shared.log("switcher", "undo → \(outcome)")
        switch outcome {
        case .applied, .appliedNotConfirmed:
            state.lastAppWriteHash = configHash(readText())
            setKnownHash(configHash(readText())) // our own write: the next settle must not read it as a hand edit
            seenWriterHash = await writer.lastWrittenHash
            activeSetupId = nil
            manualOverride = true // the screens didn't change: don't put the setup straight back
        default: break
        }
        return .write(outcome)
    }

    /// What is wrong with the file right now, if anything. Reads the file only (no process).
    public func configProblem() -> ConfigProblem? {
        guard let doc = try? ConfigDocument.parse(readText()) else { return .damagedBlock }
        guard state.baseTablesStripped else { return nil } // before the first write they are imported, not refused
        let names = ConfigDocument.tableHeaders(in: ConfigDocument.extractSetupTables(from: doc.base).setupText)
        return names.isEmpty ? nil : .baseTables(names)
    }

    /// The user asked for it: the tables above the block go into the setup in use, and the file is
    /// rewritten through the writer (backup, dry-run, reload). A key both define is never guessed at.
    public func moveBaseTablesIntoSetup() async -> SwitchNotice {
        if let notice = await readOnlyNotice() { return notice }
        await refreshWriterHash()
        var setups: [Setup]
        do { setups = try store.load() } catch { return .rejected("Couldn't read the saved setups.") }
        do { _ = try importHandEdit(&setups, fp: nil) } catch { return .rejected(Self.editNotSavedMessage) }
        guard let doc = try? ConfigDocument.parse(readText()) else { return .rejected(Self.oddMarkersMessage) }
        let cut = ConfigDocument.extractSetupTables(from: doc.base)
        guard !cut.setupText.isEmpty else { return .none }
        let idx = setups.firstIndex(where: { $0.id == activeSetupId })
            ?? lastFingerprint.flatMap { f in
                switch match(f, in: setups) {
                case .exact(let s), .closest(let s, _): return setups.firstIndex { $0.id == s.id }
                case .none: return nil
                }
            }
        guard let idx else {
            return .rejected("No setup is in use yet, so there is nothing to move them into. Nothing was changed.")
        }
        switch ConfigDocument.merge(moved: cut.setupText, into: setups[idx].managedText) {
        case .failure(let conflict):
            return .rejected("\(setups[idx].name) already sets \(conflict.keys.joined(separator: ", ")). Keep one of the two in your config, then try again. Nothing was changed.")
        case .success(let merged):
            setups[idx].managedText = merged
            switch await write(setups[idx], setups: &setups, mergingBaseTables: true) {
            case .applied, .unchanged: return .movedTables(setup: setups[idx].name)
            case .unconfirmed: return .notConfirmed(setups[idx].name)
            case .failure(let notice): return notice
            }
        }
    }

    /// Name of the setup in use right now, if the app has picked one this run.
    public func activeSetupName() -> String? {
        guard let id = activeSetupId else { return nil }
        return (try? store.load())?.first { $0.id == id }?.name
    }

    /// UUID of the setup in use right now, if any.
    public func currentActiveSetupId() -> UUID? {
        activeSetupId
    }

    /// Applies a targeted edit to the base config (shortcuts, app rules) through the full safe write
    /// path (read-only gate, hang guard, hand-edit import, backup, dry-run validation, reload, undo).
    /// Leaves the managed setup block untouched byte for byte.
    public func applyBaseEdit(_ transform: @Sendable (String) -> Result<String, BaseEditError>) async -> BaseEditResult {
        await applyConfigEdit { base, managed in
            transform(base).map { ($0, managed) }
        }
    }

    /// Applies a targeted edit to the base config and/or the active setup's managed block through
    /// the full safe write path (read-only gate, hang guard, hand-edit import, backup, dry-run
    /// validation, reload, undo). When the managed block changes, the active setup in `SetupStore`
    /// is updated in lockstep so the next display settle does not revert the edit.
    public func applyConfigEdit(
        _ transform: @Sendable (String, String?) -> Result<(base: String, managed: String?), BaseEditError>
    ) async -> BaseEditResult {
        if let notice = await readOnlyNotice() {
            if case .readOnly(let v) = notice { return .readOnly(version: v) }
            return .notResponding
        }
        await refreshWriterHash()
        var setups: [Setup]
        do { setups = try store.load() } catch { setups = [] }
        do { _ = try importHandEdit(&setups, fp: nil) } catch { return .rejected(Self.editNotSavedMessage) }

        for attempt in 0..<2 {
            let text = readText()
            guard let doc = try? ConfigDocument.parse(text) else {
                DiagLog.shared.log("switcher", "config edit refused: damaged markers")
                return .rejected(Self.oddMarkersMessage)
            }
            let next: (base: String, managed: String?)
            switch transform(doc.base, doc.managed) {
            case .success(let pair): next = pair
            case .failure(let err): return .rejected(err.message)
            }
            let rendered: String
            if next.managed == doc.managed {
                rendered = doc.replacingBase(next.base)
            } else if next.base == doc.base, let m = next.managed {
                rendered = doc.replacingManaged(m)
            } else {
                let withBase = doc.replacingBase(next.base)
                if let m = next.managed, let reparsed = try? ConfigDocument.parse(withBase) {
                    rendered = reparsed.replacingManaged(m)
                } else {
                    rendered = ConfigDocument(base: next.base, managed: next.managed).render()
                }
            }
            if rendered == text { return .unchanged }
            let outcome = await writer.apply(rendered, expectingCurrentHash: configHash(text))
            switch outcome {
            case .applied, .appliedNotConfirmed:
                let h = configHash(rendered)
                if let newManaged = next.managed, newManaged != doc.managed {
                    let ref = setups.firstIndex(where: { $0.id == activeSetupId })
                        ?? lastFingerprint.flatMap { f in
                            switch match(f, in: setups) {
                            case .exact(let s), .closest(let s, _): return setups.firstIndex { $0.id == s.id }
                            case .none: return nil
                            }
                        }
                    if let ref {
                        setups[ref].managedText = newManaged
                        try? store.save(setups)
                    }
                }
                state.lastWrittenHash = h
                state.lastAppWriteHash = h
                seenWriterHash = h
                persist()
                DiagLog.shared.log("switcher", "config edit → \(outcome)")
                return outcome == .appliedNotConfirmed ? .notConfirmed : .applied
            case .unchanged:
                return .unchanged
            case .rejected(let reason):
                return .rejected(reason)
            case .aeroSpaceUnavailable:
                if health?.isHung == true { return .notResponding }
                return .rejected("AeroSpace isn't running. Nothing was changed.")
            case .notResponding:
                return .notResponding
            case .changedOnDisk:
                if attempt == 1 { return .rejected("The config changed while saving. Nothing was changed.") }
                await refreshWriterHash()
                do { _ = try importHandEdit(&setups, fp: nil) } catch { return .rejected(Self.editNotSavedMessage) }
            }
        }
        return .unchanged
    }

    // MARK: Internals

    private enum WriteResult {
        case applied, unchanged
        case unconfirmed
        case failure(SwitchNotice)
    }

    static let editNotSavedMessage =
        "Couldn't save the edit you made to your config, so it was left alone. Nothing was changed."
    static let oddMarkersMessage =
        "The managed block in your config is damaged (a start or end marker is missing or doubled). Fix or remove it. Nothing was changed."

    private func readText() -> String {
        (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
    }

    /// If the live file changed outside the app, take its managed block into the setup it was
    /// written for (the base needs no copy: it is read from the file every time). Reports each
    /// edit once. Without a recorded hash (first run of this version, or state lost) a block that
    /// differs from every setup counts as an edit; one equal to some setup is just that setup.
    private func importHandEdit(_ setups: inout [Setup], fp: ScreenFingerprint?) throws -> Bool {
        let text = readText()
        let hash = configHash(text)
        let managed = (try? ConfigDocument.parse(text))?.managed
        if let known = knownHash {
            guard hash != known else { return false }
        } else {
            guard let managed, !setups.isEmpty else { return false }
            if setups.contains(where: { $0.managedText == managed }) {
                setKnownHash(hash)
                return false
            }
        }
        let ref = setups.firstIndex(where: { $0.id == activeSetupId })
            ?? (fp ?? lastFingerprint).flatMap { f in
                switch match(f, in: setups) {
                case .exact(let s), .closest(let s, _): return setups.firstIndex { $0.id == s.id }
                case .none: return nil
                }
            }
        if let managed, let ref, setups[ref].managedText != managed {
            setups[ref].managedText = managed
            try store.save(setups) // a failed save must not mark the edit as taken in: it would be lost
        }
        setKnownHash(hash) // absorbed: the next write re-renders from this file
        return true
    }

    // The writer is an actor; its hash is read once per call in `refreshWriterHash`.
    private func refreshWriterHash() async {
        if let w = await writer.lastWrittenHash, w != seenWriterHash {
            seenWriterHash = w
            state.lastAppWriteHash = w
            setKnownHash(w)
        }
    }

    private func handleDisplays(_ fp: ScreenFingerprint) async -> SwitchNotice {
        if let notice = await readOnlyNotice() { return notice }
        await refreshWriterHash()
        var setups: [Setup]
        do { setups = try store.load() } catch { return .rejected("Couldn't read the saved setups.") }
        let imported: Bool
        do { imported = try importHandEdit(&setups, fp: fp) } catch { return .rejected(Self.editNotSavedMessage) }
        defer { lastFingerprint = fp }

        if setups.isEmpty { DiagLog.shared.log("switcher", "no setups yet: first run"); return firstRun(fp) }

        if manualOverride {
            if lastFingerprint == fp { return imported ? .importedHandEdit : .none }
            manualOverride = false
        }

        let target: Setup
        let closestNotice: SwitchNotice?
        switch match(fp, in: setups) {
        case .exact(let s): target = s; closestNotice = nil
        case .closest(let s, let new):
            target = s
            closestNotice = .usingClosest(setup: s.name, newName: suggestedName(for: new), fingerprint: new)
        case .none: return .none
        }
        let seenBefore = lastFingerprint == fp
        DiagLog.shared.log("switcher", "target \(target.name) (\(closestNotice == nil ? "exact" : "closest")), seen before: \(seenBefore)")
        switch await write(target, setups: &setups) {
        case .applied: return closestNotice ?? .switched(to: target.name)
        case .unconfirmed: return .notConfirmed(target.name)
        case .unchanged:
            // An unknown screen combination is worth one heads-up (and the Save button), even when the
            // closest setup is already the one in the file. A wake or a repeat of the same screens is not.
            return (seenBefore ? nil : closestNotice) ?? (imported ? .importedHandEdit : .none)
        case .failure(let notice): return notice
        }
    }

    /// No setups yet: the current file becomes the first setup. Nothing is written.
    private func firstRun(_ fp: ScreenFingerprint) -> SwitchNotice {
        guard let doc = try? ConfigDocument.parse(readText()) else { return .rejected(Self.oddMarkersMessage) }
        let cut = ConfigDocument.extractSetupTables(from: doc.base)
        let text = cut.setupText.isEmpty ? (doc.managed ?? "") : cut.setupText
        let setup = Setup(id: UUID(), name: suggestedName(for: fp), fingerprint: fp, managedText: text, lastUsed: Date())
        do { try store.save([setup]) } catch { return .rejected("Couldn't save the setup.") }
        activeSetupId = setup.id
        setKnownHash(configHash(readText()))
        return .firstRunImported(setup: setup.name)
    }

    /// Renders live base + the setup's block and hands it to the writer; retries once if the
    /// file changed between our read and the write.
    private func write(_ setup: Setup, setups: inout [Setup], mergingBaseTables: Bool = false) async -> WriteResult {
        var setup = setup
        for attempt in 0..<2 {
            let text = readText()
            guard let doc = try? ConfigDocument.parse(text) else {
                DiagLog.shared.log("switcher", "refused: damaged markers")
                return .failure(.rejected(Self.oddMarkersMessage))
            }
            // Setup tables still sitting in the base (first write after import) would duplicate
            // the block's keys: they move out once. Afterwards they are the user's to resolve.
            let cut = ConfigDocument.extractSetupTables(from: doc.base)
            if state.baseTablesStripped && !cut.setupText.isEmpty && !mergingBaseTables {
                DiagLog.shared.log("switcher", "refused: tables outside the block")
                return .failure(.rejected(
                    "Your config has a [gaps] or [workspace-to-monitor-force-assignment] table outside the managed block, which would clash with it. Move its keys into the block or remove it. Nothing was changed."))
            }
            // Nothing to cut out of the base: only the block changes, and every other byte stays as it was.
            let rendered = cut.setupText.isEmpty
                ? doc.replacingManaged(setup.managedText)
                : ConfigDocument(base: cut.base, managed: setup.managedText).render()
            let outcome = await writer.apply(rendered, expectingCurrentHash: configHash(text))
            switch outcome {
            case .applied, .unchanged, .appliedNotConfirmed:
                let applied = rendered != text
                state.activeSetupId = setup.id
                state.baseTablesStripped = true
                state.lastWrittenHash = configHash(rendered)
                if applied { state.lastAppWriteHash = configHash(rendered) }
                persist()
                if let idx = setups.firstIndex(where: { $0.id == setup.id }) {
                    setups[idx].lastUsed = Date()
                    try? store.save(setups)
                }
                if case .appliedNotConfirmed = outcome { return .unconfirmed }
                return applied ? .applied : .unchanged
            case .rejected(let reason):
                return .failure(.rejected(reason))
            case .aeroSpaceUnavailable:
                // The probe or the dry-run timed out and that made two in a row: it's hung, not gone.
                if health?.isHung == true { return .failure(.notResponding) }
                return .failure(.rejected("AeroSpace isn't running. Nothing was changed."))
            case .notResponding:
                return .failure(.notResponding)
            case .changedOnDisk:
                if attempt == 1 { return .failure(.rejected("The config changed while saving. Nothing was changed.")) }
                // Someone edited the file while we were writing: take that edit in before re-rendering.
                await refreshWriterHash()
                do { _ = try importHandEdit(&setups, fp: nil) } catch { return .failure(.rejected(Self.editNotSavedMessage)) }
                if let fresh = setups.first(where: { $0.id == setup.id }) { setup = fresh }
            }
        }
        return .failure(.none)
    }
}
