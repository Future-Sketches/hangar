import Foundation

/// Explicit mutation for one key in `AppleSymbolicHotKeys` (avoids Swift's `[String: Data?]` nil-assignment footgun).
public enum SymbolicHotKeyMutation: Equatable, Sendable {
    case set(Data)
    case remove
}

/// Injectable read/write boundary for `com.apple.symbolichotkeys` (`AppleSymbolicHotKeys`) and
/// read-only Mission Control / Spaces preferences. Tests inject an in-memory fake; the app injects
/// a `CFPreferences`-backed implementation.
public protocol SymbolicHotKeysBackend: Sendable {
    /// Returns every key in `AppleSymbolicHotKeys` as serialized plist `Data`.
    func readAllEntries() throws -> [String: Data]
    /// Applies mutations for the given key IDs ONLY (`.set` writes that entry; `.remove` deletes that key).
    /// Keys not present in `mutations` MUST be left untouched.
    func applyMutations(_ mutations: [String: SymbolicHotKeyMutation]) throws
    /// Reads `com.apple.spaces` / `com.apple.dock` read-only.
    func readSpacesSettings() -> MacOSSpacesSettings
}

public enum MacOSShortcutsActivationResult: Equatable, Sendable {
    case activated
    case needsLogout(reason: String)

    public var needsLogout: Bool {
        if case .needsLogout = self { return true }
        return false
    }
}

/// Injectable activator (production runs `activateSettings -u`; tests inject a stub).
public protocol SymbolicHotKeysActivator: Sendable {
    func activate() async -> MacOSShortcutsActivationResult
}

/// Safe base-config edit boundary so handover and restore edit `[mode.main.binding]` through
/// Hangar's existing safe write path (backup, dry-run, reload, one undo step).
public protocol AeroSpaceBaseConfigEditor: Sendable {
    func readBaseText() async throws -> String
    func applyBaseEdit(
        _ transform: @escaping @Sendable (String) -> Result<String, BaseEditError>
    ) async -> BaseEditResult
}

/// Production and integration-test adapter wiring `AeroSpaceBaseConfigEditor` to `SetupSwitcher`.
public struct SetupSwitcherBaseConfigEditor: AeroSpaceBaseConfigEditor {
    private let switcher: SetupSwitcher
    private let configURL: URL

    public init(switcher: SetupSwitcher, configURL: URL) {
        self.switcher = switcher
        self.configURL = configURL.resolvingSymlinksInPath()
    }

    public func readBaseText() async throws -> String {
        let text = try String(contentsOf: configURL, encoding: .utf8)
        let doc = try ConfigDocument.parse(text)
        return doc.base
    }

    public func applyBaseEdit(
        _ transform: @escaping @Sendable (String) -> Result<String, BaseEditError>
    ) async -> BaseEditResult {
        await switcher.applyBaseEdit(transform)
    }
}

public struct MacOSShortcutBackupEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: Int { hotkeyId }
    public let hotkeyId: Int
    public let name: String
    public let existedBefore: Bool
    /// Exact serialized plist bytes of the key before Hangar touched it (`nil` if key was absent).
    public let originalPlistBase64: String?
    /// Canonical XML plist bytes Hangar wrote when disabling the key (used to detect later hand edits).
    public let writtenPlistBase64: String

    public init(
        hotkeyId: Int,
        name: String,
        existedBefore: Bool,
        originalPlistBase64: String?,
        writtenPlistBase64: String
    ) {
        self.hotkeyId = hotkeyId
        self.name = name
        self.existedBefore = existedBefore
        self.originalPlistBase64 = originalPlistBase64
        self.writtenPlistBase64 = writtenPlistBase64
    }
}

public struct MacOSShortcutsBackup: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2

    public let schemaVersion: Int
    public let createdAt: Date
    public let entries: [MacOSShortcutBackupEntry]
    /// AeroSpace bindings added by Hangar during this handover (empty on Milestone H v1 backups).
    public let addedAeroSpaceBindings: [MacOSAddedAeroSpaceBinding]

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case createdAt
        case entries
        case addedAeroSpaceBindings
    }

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        createdAt: Date = Date(),
        entries: [MacOSShortcutBackupEntry],
        addedAeroSpaceBindings: [MacOSAddedAeroSpaceBinding] = []
    ) {
        self.schemaVersion = schemaVersion
        self.createdAt = createdAt
        self.entries = entries
        self.addedAeroSpaceBindings = addedAeroSpaceBindings
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        entries = try c.decode([MacOSShortcutBackupEntry].self, forKey: .entries)
        addedAeroSpaceBindings = try c.decodeIfPresent([MacOSAddedAeroSpaceBinding].self, forKey: .addedAeroSpaceBindings) ?? []
    }
}

public struct MacOSShortcutsPlannedChange: Equatable, Sendable, Identifiable {
    public var id: Int { hotkeyId }
    public let hotkeyId: Int
    public let name: String
    public let keyDisplay: String
    public let reason: String
    public let wasPresentInPlist: Bool
    public let beforeSummary: String
    public let afterSummary: String

    public init(
        hotkeyId: Int,
        name: String,
        keyDisplay: String,
        reason: String,
        wasPresentInPlist: Bool,
        beforeSummary: String,
        afterSummary: String
    ) {
        self.hotkeyId = hotkeyId
        self.name = name
        self.keyDisplay = keyDisplay
        self.reason = reason
        self.wasPresentInPlist = wasPresentInPlist
        self.beforeSummary = beforeSummary
        self.afterSummary = afterSummary
    }
}

public struct MacOSShortcutsTakeoverPlan: Equatable, Sendable {
    public let changes: [MacOSShortcutsPlannedChange]
    public let bindingsToAdd: [MacOSHandoverPlannedBinding]
    public let skippedBindings: [MacOSHandoverSkippedBinding]
    public let alreadyBound: [MacOSHandoverAlreadyBound]

    public var isEmpty: Bool { changes.isEmpty && bindingsToAdd.isEmpty }

    public init(
        changes: [MacOSShortcutsPlannedChange],
        bindingsToAdd: [MacOSHandoverPlannedBinding] = [],
        skippedBindings: [MacOSHandoverSkippedBinding] = [],
        alreadyBound: [MacOSHandoverAlreadyBound] = []
    ) {
        self.changes = changes
        self.bindingsToAdd = bindingsToAdd
        self.skippedBindings = skippedBindings
        self.alreadyBound = alreadyBound
    }
}

/// Upgrade plan for an existing active backup (such as a Milestone H v1 backup with disabled
/// macOS shortcuts and no recorded AeroSpace bindings yet).
public struct MacOSMissingBindingsPlan: Equatable, Sendable {
    public let backupDate: Date
    public let bindingsToAdd: [MacOSHandoverPlannedBinding]
    public let skippedBindings: [MacOSHandoverSkippedBinding]
    public let alreadyBound: [MacOSHandoverAlreadyBound]

    public var isEmpty: Bool { bindingsToAdd.isEmpty }

    public init(
        backupDate: Date,
        bindingsToAdd: [MacOSHandoverPlannedBinding] = [],
        skippedBindings: [MacOSHandoverSkippedBinding] = [],
        alreadyBound: [MacOSHandoverAlreadyBound] = []
    ) {
        self.backupDate = backupDate
        self.bindingsToAdd = bindingsToAdd
        self.skippedBindings = skippedBindings
        self.alreadyBound = alreadyBound
    }
}

public struct MacOSShortcutsHandEditedKey: Equatable, Sendable, Identifiable {
    public var id: Int { hotkeyId }
    public let hotkeyId: Int
    public let name: String
    public let detail: String

    public init(hotkeyId: Int, name: String, detail: String) {
        self.hotkeyId = hotkeyId
        self.name = name
        self.detail = detail
    }
}

public struct MacOSShortcutsRestorePreview: Equatable, Sendable {
    public let backupDate: Date
    public let willRestore: [MacOSShortcutsPlannedChange]
    public let handEdited: [MacOSShortcutsHandEditedKey]
    public let bindingsToRemove: [MacOSRestorePlannedBinding]
    public let handEditedBindings: [MacOSRestoreHandEditedBinding]

    public init(
        backupDate: Date,
        willRestore: [MacOSShortcutsPlannedChange],
        handEdited: [MacOSShortcutsHandEditedKey],
        bindingsToRemove: [MacOSRestorePlannedBinding] = [],
        handEditedBindings: [MacOSRestoreHandEditedBinding] = []
    ) {
        self.backupDate = backupDate
        self.willRestore = willRestore
        self.handEdited = handEdited
        self.bindingsToRemove = bindingsToRemove
        self.handEditedBindings = handEditedBindings
    }
}

public struct MacOSShortcutsApplyResult: Equatable, Sendable {
    public let applied: [MacOSShortcutsPlannedChange]
    public let addedBindings: [MacOSHandoverPlannedBinding]
    public let aeroSpaceEditResult: BaseEditResult?
    public let backupPath: String
    public let activation: MacOSShortcutsActivationResult
}

public struct MacOSShortcutsAddBindingsResult: Equatable, Sendable {
    public let addedBindings: [MacOSHandoverPlannedBinding]
    public let aeroSpaceEditResult: BaseEditResult
    public let backupPath: String
}

public struct MacOSShortcutsRestoreResult: Equatable, Sendable {
    public let hadBackup: Bool
    public let restored: [MacOSShortcutsPlannedChange]
    public let skippedHandEdited: [MacOSShortcutsHandEditedKey]
    public let removedBindings: [MacOSRestorePlannedBinding]
    public let skippedHandEditedBindings: [MacOSRestoreHandEditedBinding]
    public let aeroSpaceEditResult: BaseEditResult?
    public let activation: MacOSShortcutsActivationResult?
}

public enum MacOSShortcutsError: Error, Equatable, Sendable {
    case backupWriteFailed(String)
    case backendWriteFailed(String)
    case aeroSpaceEditFailed(String)
    case corruptBackupEntry(Int)
    case noActiveBackup
}

/// Manages read-only detection, dual-half dry-run planning, versioned backup (macOS entries +
/// Hangar-added AeroSpace bindings), safe takeover/upgrade, and exact touched-keys-only restore.
public struct MacOSShortcutsManager: Sendable {
    public static let subdirectoryName = "macos-shortcuts"
    public static let activeBackupFilename = "active-backup.json"

    private let directory: URL
    private let backend: SymbolicHotKeysBackend
    private let activator: SymbolicHotKeysActivator

    public init(
        supportDir: URL,
        backend: SymbolicHotKeysBackend,
        activator: SymbolicHotKeysActivator
    ) {
        self.directory = supportDir.appendingPathComponent(Self.subdirectoryName)
        self.backend = backend
        self.activator = activator
    }

    public var backupDirectoryURL: URL { directory }

    private var activeBackupURL: URL {
        directory.appendingPathComponent(Self.activeBackupFilename)
    }

    // MARK: Read-only detection

    public func detect(
        aeroSpaceModes: [String: [String: String]],
        appHotkeys: [(surface: String, spec: HotkeySpec)] = []
    ) throws -> MacOSShortcutsReport {
        let entries = try backend.readAllEntries()
        let spaces = backend.readSpacesSettings()
        return MacOSShortcutsDetector.detect(
            plistDataById: entries,
            aeroSpaceModes: aeroSpaceModes,
            appHotkeys: appHotkeys,
            spacesSettings: spaces
        )
    }

    public func detect(
        shortcutBindings: [ShortcutBinding],
        appHotkeys: [(surface: String, spec: HotkeySpec)] = []
    ) throws -> MacOSShortcutsReport {
        let entries = try backend.readAllEntries()
        let spaces = backend.readSpacesSettings()
        return MacOSShortcutsDetector.detect(
            plistDataById: entries,
            shortcutBindings: shortcutBindings,
            appHotkeys: appHotkeys,
            spacesSettings: spaces
        )
    }

    // MARK: Dry-run plan (both halves: macOS disabled + AeroSpace bound)

    public func planTakeover(
        report: MacOSShortcutsReport,
        includeConfusingSpaces: Bool,
        includeMissionControl: Bool = false,
        existingBindings: [ShortcutBinding] = [],
        knownWorkspaces: Set<String> = []
    ) -> MacOSShortcutsTakeoverPlan {
        let targets = report.items.filter { item in
            guard item.isEnabled else { return false }
            if item.hasClash { return true }
            if includeConfusingSpaces && item.isConfusingSpacesShortcut { return true }
            if includeMissionControl && Self.optInMissionControlIds.contains(item.id) { return true }
            return false
        }
        let changes: [MacOSShortcutsPlannedChange] = targets.map { item in
            let before = item.isPresentInPlist
                ? "Enabled (\(item.keyDisplay))"
                : "Enabled by macOS default (\(item.keyDisplay), not yet written to plist)"
            let after = "Disabled (keeps \(item.keyDisplay) saved for Restore)"
            return MacOSShortcutsPlannedChange(
                hotkeyId: item.id,
                name: item.definition.name,
                keyDisplay: item.keyDisplay,
                reason: item.plainDescription,
                wasPresentInPlist: item.isPresentInPlist,
                beforeSummary: before,
                afterSummary: after
            )
        }

        let candidates = targets.map { MacOSHandoverPlanner.Candidate(definition: $0.definition, key: $0.key) }
        let bindingPlan = MacOSHandoverPlanner.planBindings(
            candidates: candidates,
            existingBindings: existingBindings,
            knownWorkspaces: knownWorkspaces
        )

        return MacOSShortcutsTakeoverPlan(
            changes: changes,
            bindingsToAdd: bindingPlan.bindingsToAdd,
            skippedBindings: bindingPlan.skippedBindings,
            alreadyBound: bindingPlan.alreadyBound
        )
    }

    /// Plans missing AeroSpace bindings for an existing active backup (such as a Milestone H v1
    /// backup that disabled macOS keys 79–82 without adding AeroSpace bindings).
    public func planMissingAeroSpaceBindings(
        existingBindings: [ShortcutBinding],
        knownWorkspaces: Set<String>
    ) -> MacOSMissingBindingsPlan? {
        guard let backup = loadActiveBackup() else { return nil }
        let alreadyCoveredIds = Set(backup.addedAeroSpaceBindings.flatMap(\.sourceHotkeyIds))
        let alreadyCoveredKeys = Set(backup.addedAeroSpaceBindings.compactMap { BindingKey(parsing: $0.key) })

        var candidates: [MacOSHandoverPlanner.Candidate] = []
        for entry in backup.entries {
            guard !alreadyCoveredIds.contains(entry.hotkeyId),
                  let def = MacOSShortcutDefinition.byId[entry.hotkeyId]
            else { continue }
            // Only consider shortcuts that map to an AeroSpace action (Move Space 79–82, Switch to Desktop 118–133).
            guard def.category == .moveSpace || def.category == .switchToDesktop else { continue }
            let key = savedBindingKey(for: entry, definition: def)
            if let key, alreadyCoveredKeys.contains(key) { continue }
            candidates.append(MacOSHandoverPlanner.Candidate(definition: def, key: key))
        }

        let plan = MacOSHandoverPlanner.planBindings(
            candidates: candidates,
            existingBindings: existingBindings,
            knownWorkspaces: knownWorkspaces
        )
        let relevantSkipped = plan.skippedBindings.filter { $0.reason != .noAeroSpaceEquivalent }
        return MacOSMissingBindingsPlan(
            backupDate: backup.createdAt,
            bindingsToAdd: plan.bindingsToAdd,
            skippedBindings: relevantSkipped,
            alreadyBound: plan.alreadyBound
        )
    }

    // MARK: Backup persistence

    public func loadActiveBackup() -> MacOSShortcutsBackup? {
        guard FileManager.default.fileExists(atPath: activeBackupURL.path),
              let data = try? Data(contentsOf: activeBackupURL)
        else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(MacOSShortcutsBackup.self, from: data)
    }

    private func saveBackup(_ backup: MacOSShortcutsBackup) throws -> URL {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(backup)

            let archiveURL = directory.appendingPathComponent(Self.archiveFilename(for: backup.createdAt))
            try data.write(to: archiveURL, options: .atomic)
            try data.write(to: activeBackupURL, options: .atomic)
            return archiveURL
        } catch {
            throw MacOSShortcutsError.backupWriteFailed(error.localizedDescription)
        }
    }

    private static func archiveFilename(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return "backup-v\(MacOSShortcutsBackup.currentSchemaVersion)-\(f.string(from: date)).json"
    }

    // MARK: Apply handover (both halves)

    public func applyTakeover(
        plan: MacOSShortcutsTakeoverPlan,
        configEditor: AeroSpaceBaseConfigEditor? = nil
    ) async throws -> MacOSShortcutsApplyResult {
        guard !plan.isEmpty else {
            return MacOSShortcutsApplyResult(
                applied: [],
                addedBindings: [],
                aeroSpaceEditResult: nil,
                backupPath: "",
                activation: .activated
            )
        }

        // Half 1: Add AeroSpace bindings through the safe base-edit path first (so if AeroSpace
        // rejects or isn't running, macOS preferences are never left half-changed).
        var addedBindings: [MacOSHandoverPlannedBinding] = []
        var aeroSpaceEditResult: BaseEditResult?
        if !plan.bindingsToAdd.isEmpty {
            guard let editor = configEditor else {
                throw MacOSShortcutsError.aeroSpaceEditFailed("AeroSpace isn’t ready to update your config. Nothing was changed.")
            }
            let (result, actuallyAdded) = try await addAeroSpaceBindings(plan.bindingsToAdd, using: editor)
            aeroSpaceEditResult = result
            addedBindings = actuallyAdded
        }

        // Half 2: Build merged backup (preserving prior pre-Hangar macOS entries & bindings),
        // save versioned backup BEFORE writing com.apple.symbolichotkeys, then apply & activate.
        let currentEntries: [String: Data]
        do {
            currentEntries = try backend.readAllEntries()
        } catch {
            await rollbackAddedBindings(addedBindings, using: configEditor)
            throw MacOSShortcutsError.backendWriteFailed(error.localizedDescription)
        }

        let priorBackup = loadActiveBackup()
        var mergedById: [Int: MacOSShortcutBackupEntry] = Dictionary(
            uniqueKeysWithValues: (priorBackup?.entries ?? []).map { ($0.hotkeyId, $0) }
        )

        var mutations: [String: SymbolicHotKeyMutation] = [:]
        var applied: [MacOSShortcutsPlannedChange] = []

        do {
            for change in plan.changes {
                guard let def = MacOSShortcutDefinition.byId[change.hotkeyId] else { continue }
                let keyStr = def.keyString
                let existingData = currentEntries[keyStr]
                let disabledData = try SymbolicHotKeyPlist.disablingEntry(existingData: existingData, fallback: def)
                let canonicalWritten = SymbolicHotKeyPlist.canonicalize(disabledData)

                if let prior = mergedById[change.hotkeyId] {
                    // Preserve original pre-Hangar state; only update writtenPlistBase64 to what we write now.
                    mergedById[change.hotkeyId] = MacOSShortcutBackupEntry(
                        hotkeyId: prior.hotkeyId,
                        name: prior.name,
                        existedBefore: prior.existedBefore,
                        originalPlistBase64: prior.originalPlistBase64,
                        writtenPlistBase64: canonicalWritten.base64EncodedString()
                    )
                } else {
                    mergedById[change.hotkeyId] = MacOSShortcutBackupEntry(
                        hotkeyId: change.hotkeyId,
                        name: def.name,
                        existedBefore: existingData != nil,
                        originalPlistBase64: existingData?.base64EncodedString(),
                        writtenPlistBase64: canonicalWritten.base64EncodedString()
                    )
                }
                mutations[keyStr] = .set(disabledData)
                applied.append(change)
            }
        } catch {
            await rollbackAddedBindings(addedBindings, using: configEditor)
            throw MacOSShortcutsError.backendWriteFailed(error.localizedDescription)
        }

        let mergedBindings = Self.mergeAddedBindings(
            existing: priorBackup?.addedAeroSpaceBindings ?? [],
            newlyAdded: addedBindings.map(\.backupRecord)
        )
        let backup = MacOSShortcutsBackup(
            schemaVersion: MacOSShortcutsBackup.currentSchemaVersion,
            createdAt: Date(),
            entries: mergedById.values.sorted { $0.hotkeyId < $1.hotkeyId },
            addedAeroSpaceBindings: mergedBindings
        )

        let archiveURL: URL
        do {
            // Always persist the versioned backup BEFORE writing to macOS preferences.
            archiveURL = try saveBackup(backup)
        } catch {
            await rollbackAddedBindings(addedBindings, using: configEditor)
            throw error
        }

        if !mutations.isEmpty {
            do {
                try backend.applyMutations(mutations)
            } catch {
                await rollbackAddedBindings(addedBindings, using: configEditor)
                throw MacOSShortcutsError.backendWriteFailed(error.localizedDescription)
            }
        }

        let activation: MacOSShortcutsActivationResult = mutations.isEmpty ? .activated : await activator.activate()
        let bindingList = addedBindings.map(\.key.text).joined(separator: ", ")
        let bindingNote = addedBindings.isEmpty ? "no AeroSpace bindings added" : "added \(addedBindings.count) AeroSpace bindings (\(bindingList))"
        DiagLog.shared.log(
            "macos-shortcuts",
            "disabled \(applied.count) macOS shortcuts (\(applied.map { String($0.hotkeyId) }.joined(separator: ", "))); \(bindingNote); backup \(archiveURL.lastPathComponent); activation \(activation)"
        )
        return MacOSShortcutsApplyResult(
            applied: applied,
            addedBindings: addedBindings,
            aeroSpaceEditResult: aeroSpaceEditResult,
            backupPath: archiveURL.path,
            activation: activation
        )
    }

    /// Adds missing AeroSpace bindings for an existing active backup (e.g. Milestone H v1 backup)
    /// without touching macOS preferences, and upgrades the active backup to record them for Restore.
    public func addMissingAeroSpaceBindings(
        plan: MacOSMissingBindingsPlan,
        configEditor: AeroSpaceBaseConfigEditor
    ) async throws -> MacOSShortcutsAddBindingsResult {
        guard let backup = loadActiveBackup() else {
            throw MacOSShortcutsError.noActiveBackup
        }
        guard !plan.bindingsToAdd.isEmpty else {
            return MacOSShortcutsAddBindingsResult(
                addedBindings: [],
                aeroSpaceEditResult: .unchanged,
                backupPath: activeBackupURL.path
            )
        }

        let (result, actuallyAdded) = try await addAeroSpaceBindings(plan.bindingsToAdd, using: configEditor)
        let mergedBindings = Self.mergeAddedBindings(
            existing: backup.addedAeroSpaceBindings,
            newlyAdded: actuallyAdded.map(\.backupRecord)
        )
        let upgraded = MacOSShortcutsBackup(
            schemaVersion: MacOSShortcutsBackup.currentSchemaVersion,
            createdAt: backup.createdAt,
            entries: backup.entries,
            addedAeroSpaceBindings: mergedBindings
        )
        let archiveURL: URL
        do {
            archiveURL = try saveBackup(upgraded)
        } catch {
            await rollbackAddedBindings(actuallyAdded, using: configEditor)
            throw error
        }

        DiagLog.shared.log(
            "macos-shortcuts",
            "upgraded active backup with \(actuallyAdded.count) AeroSpace bindings (\(actuallyAdded.map(\.key.text).joined(separator: ", "))); backup \(archiveURL.lastPathComponent)"
        )
        return MacOSShortcutsAddBindingsResult(
            addedBindings: actuallyAdded,
            aeroSpaceEditResult: result,
            backupPath: archiveURL.path
        )
    }

    // MARK: Restore preview & execution (both halves, one revert, one undo step)

    public func planRestore(liveBindings: [ShortcutBinding] = []) throws -> MacOSShortcutsRestorePreview? {
        guard let backup = loadActiveBackup() else { return nil }
        let liveEntries = try backend.readAllEntries()
        let classified = classifyRestore(backup: backup, liveEntries: liveEntries)
        let classifiedBindings = MacOSHandoverPlanner.classifyRestore(
            addedBindings: backup.addedAeroSpaceBindings,
            liveBindings: liveBindings
        )
        return MacOSShortcutsRestorePreview(
            backupDate: backup.createdAt,
            willRestore: classified.willRestore.map(\.change),
            handEdited: classified.handEdited,
            bindingsToRemove: classifiedBindings.toRemove,
            handEditedBindings: classifiedBindings.handEdited
        )
    }

    public func restore(configEditor: AeroSpaceBaseConfigEditor? = nil) async throws -> MacOSShortcutsRestoreResult {
        guard let backup = loadActiveBackup() else {
            return MacOSShortcutsRestoreResult(
                hadBackup: false,
                restored: [],
                skippedHandEdited: [],
                removedBindings: [],
                skippedHandEditedBindings: [],
                aeroSpaceEditResult: nil,
                activation: nil
            )
        }
        let liveEntries = try backend.readAllEntries()
        let classified = classifyRestore(backup: backup, liveEntries: liveEntries)

        // Half 1: Remove unchanged Hangar-added AeroSpace bindings in one atomic safe edit.
        var removedBindings: [MacOSRestorePlannedBinding] = []
        var skippedHandEditedBindings: [MacOSRestoreHandEditedBinding] = []
        var aeroSpaceEditResult: BaseEditResult?

        if !backup.addedAeroSpaceBindings.isEmpty {
            guard let editor = configEditor else {
                throw MacOSShortcutsError.aeroSpaceEditFailed("AeroSpace isn’t ready to remove the bindings Hangar added. Nothing was changed.")
            }
            let liveBase: String
            do {
                liveBase = try await editor.readBaseText()
            } catch {
                throw MacOSShortcutsError.aeroSpaceEditFailed("Couldn’t read your AeroSpace config. Nothing was changed.")
            }
            let liveBindings = ShortcutConfig.parse(baseText: liveBase)
            let classifiedBindings = MacOSHandoverPlanner.classifyRestore(
                addedBindings: backup.addedAeroSpaceBindings,
                liveBindings: liveBindings
            )
            skippedHandEditedBindings = classifiedBindings.handEdited

            if !classifiedBindings.toRemove.isEmpty {
                let toRemove = classifiedBindings.toRemove
                let result = await editor.applyBaseEdit { base in
                    let current = ShortcutConfig.parse(baseText: base)
                    var edits: [ShortcutEdit] = []
                    for item in toRemove {
                        guard let key = BindingKey(parsing: item.key),
                              let match = current.first(where: {
                                  $0.mode == item.mode
                                      && $0.key == key
                                      && MacOSHandoverPlanner.normalizedCommand($0.command) == MacOSHandoverPlanner.normalizedCommand(item.command)
                              })
                        else { continue }
                        edits.append(.remove(id: match.id))
                    }
                    guard !edits.isEmpty else { return .success(base) }
                    return ShortcutConfig.applying(edits, to: base).mapError { BaseEditError($0.message) }
                }
                aeroSpaceEditResult = result
                switch result {
                case .applied, .notConfirmed, .unchanged:
                    removedBindings = toRemove
                case .rejected(let reason):
                    throw MacOSShortcutsError.aeroSpaceEditFailed(reason)
                case .readOnly(let version):
                    throw MacOSShortcutsError.aeroSpaceEditFailed("AeroSpace \(version) is newer than Hangar knows (read-only). Nothing was changed.")
                case .notResponding:
                    throw MacOSShortcutsError.aeroSpaceEditFailed("AeroSpace isn’t responding. Nothing was changed.")
                }
            }
        }

        // Half 2: Restore unchanged macOS symbolic hotkeys byte-for-byte.
        var mutations: [String: SymbolicHotKeyMutation] = [:]
        for item in classified.willRestore {
            let keyStr = String(item.entry.hotkeyId)
            if item.entry.existedBefore {
                guard let b64 = item.entry.originalPlistBase64, let raw = Data(base64Encoded: b64) else {
                    throw MacOSShortcutsError.corruptBackupEntry(item.entry.hotkeyId)
                }
                mutations[keyStr] = .set(raw)
            } else {
                // Key was absent before Hangar touched it: delete it so it stays absent.
                mutations[keyStr] = .remove
            }
        }

        var activation: MacOSShortcutsActivationResult?
        if !mutations.isEmpty {
            do {
                try backend.applyMutations(mutations)
            } catch {
                // AeroSpace bindings were already removed; persist remaining macOS entries so retry works cleanly.
                if !removedBindings.isEmpty {
                    let remaining = MacOSShortcutsBackup(
                        schemaVersion: MacOSShortcutsBackup.currentSchemaVersion,
                        createdAt: backup.createdAt,
                        entries: backup.entries,
                        addedAeroSpaceBindings: []
                    )
                    _ = try? saveBackup(remaining)
                }
                throw MacOSShortcutsError.backendWriteFailed(error.localizedDescription)
            }
            activation = await activator.activate()
        }

        // Remove active pointer while leaving timestamped archive backups untouched on disk.
        try? FileManager.default.removeItem(at: activeBackupURL)

        DiagLog.shared.log(
            "macos-shortcuts",
            "restored \(classified.willRestore.count) macOS shortcuts (skipped \(classified.handEdited.count) hand-edited), removed \(removedBindings.count) AeroSpace bindings (skipped \(skippedHandEditedBindings.count) hand-edited); activation \(String(describing: activation))"
        )
        return MacOSShortcutsRestoreResult(
            hadBackup: true,
            restored: classified.willRestore.map(\.change),
            skippedHandEdited: classified.handEdited,
            removedBindings: removedBindings,
            skippedHandEditedBindings: skippedHandEditedBindings,
            aeroSpaceEditResult: aeroSpaceEditResult,
            activation: activation
        )
    }

    // MARK: Internals

    /// Mission Control & Application windows (opt-in only; Show Desktop stays clash-only).
    private static let optInMissionControlIds: Set<Int> = [32, 33, 34, 35]

    private func addAeroSpaceBindings(
        _ planned: [MacOSHandoverPlannedBinding],
        using editor: AeroSpaceBaseConfigEditor
    ) async throws -> (BaseEditResult, [MacOSHandoverPlannedBinding]) {
        final class AddedBox: @unchecked Sendable {
            private let lock = NSLock()
            var items: [MacOSHandoverPlannedBinding] = []
            func set(_ next: [MacOSHandoverPlannedBinding]) { lock.withLock { items = next } }
            func get() -> [MacOSHandoverPlannedBinding] { lock.withLock { items } }
        }
        let box = AddedBox()
        let result = await editor.applyBaseEdit { base in
            let existing = ShortcutConfig.parse(baseText: base)
            var existingByModeKey: [String: ShortcutBinding] = [:]
            for b in existing {
                if let k = b.key {
                    existingByModeKey["\(b.mode):\(k.text)"] = b
                }
            }
            var edits: [ShortcutEdit] = []
            var toRecord: [MacOSHandoverPlannedBinding] = []
            for item in planned {
                let lookup = "\(item.mode):\(item.key.text)"
                if let conflict = existingByModeKey[lookup] {
                    if MacOSHandoverPlanner.normalizedCommand(conflict.command) == MacOSHandoverPlanner.normalizedCommand(item.command) {
                        continue // Already present with exact same command.
                    }
                    return .failure(BaseEditError("\(item.keyDisplay) is already assigned in \(item.mode) mode to “\(conflict.label)”. Reload and try again."))
                }
                edits.append(.add(mode: item.mode, key: item.key, command: item.command))
                toRecord.append(item)
            }
            box.set(toRecord)
            guard !edits.isEmpty else { return .success(base) }
            return ShortcutConfig.applying(edits, to: base).mapError { BaseEditError($0.message) }
        }

        switch result {
        case .applied, .notConfirmed, .unchanged:
            return (result, box.get())
        case .rejected(let reason):
            throw MacOSShortcutsError.aeroSpaceEditFailed(reason)
        case .readOnly(let version):
            throw MacOSShortcutsError.aeroSpaceEditFailed("AeroSpace \(version) is newer than Hangar knows (read-only). Nothing was changed.")
        case .notResponding:
            throw MacOSShortcutsError.aeroSpaceEditFailed("AeroSpace isn’t responding. Nothing was changed.")
        }
    }

    private func rollbackAddedBindings(
        _ added: [MacOSHandoverPlannedBinding],
        using editor: AeroSpaceBaseConfigEditor?
    ) async {
        guard !added.isEmpty, let editor else { return }
        _ = await editor.applyBaseEdit { base in
            let current = ShortcutConfig.parse(baseText: base)
            var edits: [ShortcutEdit] = []
            for item in added {
                if let match = current.first(where: {
                    $0.mode == item.mode
                        && $0.key == item.key
                        && MacOSHandoverPlanner.normalizedCommand($0.command) == MacOSHandoverPlanner.normalizedCommand(item.command)
                }) {
                    edits.append(.remove(id: match.id))
                }
            }
            guard !edits.isEmpty else { return .success(base) }
            return ShortcutConfig.applying(edits, to: base).mapError { BaseEditError($0.message) }
        }
    }

    private static func mergeAddedBindings(
        existing: [MacOSAddedAeroSpaceBinding],
        newlyAdded: [MacOSAddedAeroSpaceBinding]
    ) -> [MacOSAddedAeroSpaceBinding] {
        var byId: [String: MacOSAddedAeroSpaceBinding] = [:]
        var order: [String] = []
        for item in existing {
            byId[item.id] = item
            order.append(item.id)
        }
        for item in newlyAdded {
            if let prior = byId[item.id] {
                let ids = Array(Set(prior.sourceHotkeyIds + item.sourceHotkeyIds)).sorted()
                byId[item.id] = MacOSAddedAeroSpaceBinding(
                    mode: prior.mode,
                    key: prior.key,
                    command: prior.command,
                    sourceHotkeyIds: ids
                )
            } else {
                byId[item.id] = item
                order.append(item.id)
            }
        }
        return order.compactMap { byId[$0] }
    }

    private func savedBindingKey(for entry: MacOSShortcutBackupEntry, definition: MacOSShortcutDefinition) -> BindingKey? {
        if let b64 = entry.originalPlistBase64,
           let raw = Data(base64Encoded: b64),
           let decoded = SymbolicHotKeyPlist.decodeEntry(from: raw),
           let params = decoded.parameters,
           let key = SymbolicHotKeyTranslator.bindingKey(fromParameters: params) {
            return key
        }
        if let raw = Data(base64Encoded: entry.writtenPlistBase64),
           let decoded = SymbolicHotKeyPlist.decodeEntry(from: raw),
           let params = decoded.parameters,
           let key = SymbolicHotKeyTranslator.bindingKey(fromParameters: params) {
            return key
        }
        return definition.defaultKey
    }

    private struct RestoreCandidate {
        let entry: MacOSShortcutBackupEntry
        let change: MacOSShortcutsPlannedChange
    }

    private func classifyRestore(
        backup: MacOSShortcutsBackup,
        liveEntries: [String: Data]
    ) -> (willRestore: [RestoreCandidate], handEdited: [MacOSShortcutsHandEditedKey]) {
        var willRestore: [RestoreCandidate] = []
        var handEdited: [MacOSShortcutsHandEditedKey] = []

        for entry in backup.entries {
            let keyStr = String(entry.hotkeyId)
            let writtenData = Data(base64Encoded: entry.writtenPlistBase64)
            let liveData = liveEntries[keyStr]

            let unchangedSinceHangar: Bool = {
                guard let writtenData, let liveData else { return false }
                return SymbolicHotKeyPlist.canonicalize(liveData) == SymbolicHotKeyPlist.canonicalize(writtenData)
            }()

            if unchangedSinceHangar {
                let originalDisplay = originalKeyDisplay(for: entry)
                let after = entry.existedBefore
                    ? "Restore saved setting (\(originalDisplay))"
                    : "Remove added entry (was absent before Hangar)"
                let change = MacOSShortcutsPlannedChange(
                    hotkeyId: entry.hotkeyId,
                    name: entry.name,
                    keyDisplay: originalDisplay,
                    reason: after,
                    wasPresentInPlist: entry.existedBefore,
                    beforeSummary: "Disabled by Hangar",
                    afterSummary: after
                )
                willRestore.append(RestoreCandidate(entry: entry, change: change))
            } else {
                let detail = describeHandEdit(liveData: liveData, entry: entry)
                handEdited.append(MacOSShortcutsHandEditedKey(
                    hotkeyId: entry.hotkeyId,
                    name: entry.name,
                    detail: detail
                ))
            }
        }

        return (willRestore, handEdited)
    }

    private func originalKeyDisplay(for entry: MacOSShortcutBackupEntry) -> String {
        if let b64 = entry.originalPlistBase64,
           let raw = Data(base64Encoded: b64),
           let decoded = SymbolicHotKeyPlist.decodeEntry(from: raw),
           let params = decoded.parameters,
           let key = SymbolicHotKeyTranslator.bindingKey(fromParameters: params) {
            return key.display
        }
        return MacOSShortcutDefinition.byId[entry.hotkeyId]?.defaultKey?.display ?? "Default"
    }

    private func describeHandEdit(liveData: Data?, entry: MacOSShortcutBackupEntry) -> String {
        guard let liveData else {
            return "Removed from macOS preferences after Hangar’s change — left untouched."
        }
        guard let decoded = SymbolicHotKeyPlist.decodeEntry(from: liveData) else {
            return "Changed in macOS preferences after Hangar’s change — left untouched."
        }
        let keyStr = decoded.parameters.flatMap(SymbolicHotKeyTranslator.bindingKey(fromParameters:))?.display
        if decoded.enabled {
            if let keyStr {
                return "Re-enabled by hand in macOS (\(keyStr)) — left untouched."
            }
            return "Re-enabled by hand in macOS — left untouched."
        }
        if let keyStr {
            return "Modified by hand in macOS (\(keyStr)) — left untouched."
        }
        return "Modified by hand in macOS — left untouched."
    }
}
