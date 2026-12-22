import Foundation

public struct SelfTestCheck: Equatable, Sendable {
    public let name: String
    public let passed: Bool
    public let detail: String

    public var line: String { "\(passed ? "PASS" : "FAIL") \(name) — \(detail)" }
}

/// `Hangar --selftest`: runs every read-only path of the app against the live AeroSpace and says
/// what worked. It reads and never writes: no config, no setups or state, no backups, no log.
/// Only the CLI's looks go out (the dry-run of a reload is one: it checks the file, it loads nothing).
public enum SelfTest {
    public static func run(
        runner: CommandRunner,
        supportDir: URL,
        screens: ScreenFingerprint?,
        macOSShortcuts: SymbolicHotKeysBackend? = nil,
        installation: AeroSpaceInstallation.Probe? = nil,
        updateInfo: UpdateBundleInfo? = nil
    ) async -> [SelfTestCheck] {
        let client = AeroSpaceClient(runner: runner)
        var out: [SelfTestCheck] = []
        func check(_ name: String, _ body: () async throws -> String) async {
            do { out.append(SelfTestCheck(name: name, passed: true, detail: try await body())) }
            catch { out.append(SelfTestCheck(name: name, passed: false, detail: describe(error))) }
        }

        var probedVersion: SemVer?
        var versionError: Error?
        var probedMonitors: [Monitor]?
        var monitorsError: Error?

        do { probedVersion = try await client.version() }
        catch { versionError = error }

        if versionError == nil {
            do { probedMonitors = try await client.monitors() }
            catch { monitorsError = error }
        }

        let healthStatus = AeroSpaceHealth.evaluate(
            installation: installation,
            isHung: false,
            version: probedVersion,
            error: versionError ?? monitorsError
        )
        out.append(SelfTestCheck(
            name: "aerospace health",
            passed: healthStatus == .ok,
            detail: AeroSpaceHealth.selfTestSummary(for: healthStatus, version: probedVersion)
        ))

        await check("version and gate") {
            if let versionError { throw versionError }
            let v = probedVersion!
            switch AppStatus.forVersion(v) {
            case .readOnly(let why): throw Failure(why)
            default: return "AeroSpace \(v.description), writes allowed"
            }
        }

        var snapshot: Snapshot?
        await check("snapshot") {
            let monitors: [Monitor]
            if let probedMonitors {
                monitors = probedMonitors
            } else if let monitorsError {
                throw monitorsError
            } else {
                monitors = try await client.monitors()
            }
            async let w = client.workspaces()
            async let win = client.windows()
            async let f = client.focusedWindowId()
            let (workspaces, windows, focused) = try await (w, win, f)
            let snap = Snapshot.build(monitors: monitors, workspaces: workspaces, windows: windows, persistent: [])
            snapshot = snap
            let desktops = snap.screens.flatMap(\.desktops).count
            return "\(monitors.count) screens, \(desktops) desktops, \(windows.count) windows, focused \(focused.map(String.init) ?? "none")"
        }

        var configText: String?
        await check("config path") {
            let url = try await client.configPath()
            guard FileManager.default.fileExists(atPath: url.path) else { throw Failure("\(url.path) doesn't exist") }
            configText = try String(contentsOf: url, encoding: .utf8)
            return url.path
        }

        await check("config parse") {
            guard let text = configText else { throw Failure("no config text (see the check above)") }
            let doc = try ConfigDocument.parse(text)
            let persistent = PersistentWorkspaces.parse(configText: text)
            let identical = doc.render() == text
            guard identical else { throw Failure("parse then render does not give the file back byte for byte") }
            return (doc.managed == nil ? "no managed block" : "managed block of \(doc.managed!.split(separator: "\n").count) lines")
                + ", \(persistent.count) persistent desktops, round-trips byte for byte"
        }

        await check("config dry-run") {
            let r = try await runner.run(["reload-config", "--dry-run", "--no-gui"])
            guard r.exitCode == 0 else {
                let text = (r.stdout.isEmpty ? r.stderr : r.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
                throw Failure("AeroSpace rejects the current file: \(text)")
            }
            return "AeroSpace accepts the current file"
        }

        let store = SetupStore(directory: supportDir)
        var setups: [Setup] = []
        await check("setups and state") {
            setups = try store.load()
            let state = store.loadState()
            return "\(setups.count) setups, active \(state.activeSetupId.flatMap { id in setups.first { $0.id == id }?.name } ?? "none"), base tables stripped: \(state.baseTablesStripped)"
        }

        await check("screens match a setup") {
            guard let fp = screens else { throw Failure("couldn't read the connected screens") }
            switch match(fp, in: setups) {
            case .exact(let s): return "\(fp.displays.count) screens → \"\(s.name)\" (exact)"
            case .closest(let s, _): return "\(fp.displays.count) screens (\(fp.summary)) → closest is \"\(s.name)\""
            case .none: return "\(fp.displays.count) screens (\(fp.summary)), no setups saved yet"
            }
        }

        let modes = (try? await client.modes()) ?? []
        for mode in ["main", "split"] {
            await check("bindings \(mode)") {
                if !modes.contains(mode) && mode != "main" { return "no \"\(mode)\" mode in this config" }
                let b = try await client.bindings(mode: mode)
                return "\(b.count) bindings"
            }
        }

        var allBindings: [String: [String: String]] = [:]
        var paletteKeyText: String?
        var paletteKeyDisplay: String?
        var overviewKeyDisplay: String?
        await check("palette") {
            guard let snapshot else { return "skipped: no snapshot (see the check above)" }
            for mode in modes { allBindings[mode] = try await client.bindings(mode: mode) }
            let index = ShortcutIndex(modes: allBindings)
            let items = PaletteBuilder.items(PaletteContext(
                snapshot: snapshot, setups: setups, activeSetupName: nil, shortcuts: index,
                focusedWindowId: nil, focusedDesktop: nil))
            guard let key = HotkeyChooser.choose(preferred: nil, taken: allBindings.values.flatMap(\.keys)) else {
                throw Failure("\(items.count) rows, but every candidate key is already an AeroSpace binding")
            }
            paletteKeyText = key.spec.text
            paletteKeyDisplay = key.spec.display
            return "\(items.count) rows (\(items.filter { $0.shortcut != nil }.count) with a shortcut), key \(key.spec.display)"
        }

        await check("overview") {
            guard let snapshot else { return "skipped: no snapshot (see the check above)" }
            let taken = allBindings.values.flatMap(\.keys) + (paletteKeyText.map { [$0] } ?? [])
            guard let key = HotkeyChooser.choose(preferred: nil, taken: taken, candidates: HotkeyChooser.overviewCandidates) else {
                throw Failure("every candidate overview key is already taken")
            }
            overviewKeyDisplay = key.spec.display
            let desktops = snapshot.screens.flatMap(\.desktops).count
            return "\(snapshot.screens.count) screens, \(desktops) desktops, key \(key.spec.display)"
        }

        await check("layout editor") {
            guard let snapshot else { return "skipped: no snapshot (see the check above)" }
            var cache = DesktopLayoutCache()
            let layouts = cache.update(snapshot: snapshot, windowBounds: [:], displayBounds: [])
            let persistentCount: Int
            if let text = configText, let doc = try? ConfigDocument.parse(text) {
                persistentCount = DesktopConfig.parsePersistentWorkspaces(in: doc.base).count
            } else {
                persistentCount = 0
            }
            let tiles = layouts.values.reduce(0) { $0 + $1.tiles.count }
            return "\(layouts.count) miniature layouts (\(tiles) tiles), \(persistentCount) persistent desktops"
        }

        var parsedBindings: [ShortcutBinding] = []
        await check("settings parse") {
            guard let text = configText else { throw Failure("no config text (see the check above)") }
            let doc = try ConfigDocument.parse(text)
            let bindings = ShortcutConfig.parse(baseText: doc.base)
            parsedBindings = bindings
            let modes = ShortcutConfig.modes(in: bindings)
            let rules = AppRulesConfig.parse(baseText: doc.base)
            let managed = rules.compactMap(\.managed).count
            let custom = rules.compactMap(\.custom).count
            return "\(bindings.count) shortcuts in \(modes.count) modes, \(managed) app rules (\(custom) custom)"
        }

        await check("onboarding") {
            let content = WelcomeContent.build(
                paletteHotkey: paletteKeyDisplay,
                overviewHotkey: overviewKeyDisplay,
                bindings: parsedBindings,
                activeSetupName: nil
            )
            guard content.surfaces.count == 3 else {
                throw Failure("expected 3 surfaces in WelcomeContent, got \(content.surfaces.count)")
            }
            let modeList = content.modes.map(\.name).joined(separator: ", ")
            let suffix = modeList.isEmpty ? "" : " (\(modeList))"
            return "\(WelcomeStep.totalSteps) screens ready, \(content.modes.count) modes described\(suffix)"
        }

        await check("url scheme") {
            let probeActions: [HangarURLAction] = [
                .overview, .palette, .settings(.logitech), .settings(.macOSShortcuts),
                .restoreMacOSShortcuts, .desktop("1"), .nextDesktop, .layout(.tiles),
            ]
            for action in probeActions {
                let encoded = HangarURL.format(action)
                guard HangarURL.parse(encoded) == action else {
                    throw Failure("round-trip failed for \(encoded)")
                }
            }
            guard HangarURL.parse("hangar://--invalid") == nil else {
                throw Failure("malformed URL was not rejected")
            }
            let desktops = snapshot?.screens.flatMap(\.desktops).filter { !$0.isStray }.map(\.id) ?? []
            let guide = LogitechGuide.build(
                appHotkeys: [:],
                shortcuts: ShortcutIndex(modes: allBindings),
                desktops: desktops,
                setups: setups
            )
            return "\(HangarURL.scheme):// ready (\(guide.totalURLCount) actions, \(guide.mappings(for: .mxVertical).count) MX Vertical + \(guide.mappings(for: .mxKeysMini).count) MX Keys Mini suggestions)"
        }

        await check("macos shortcuts") {
            let entries = try macOSShortcuts?.readAllEntries() ?? [:]
            let spaces = macOSShortcuts?.readSpacesSettings() ?? MacOSSpacesSettings()
            let report = MacOSShortcutsDetector.detect(
                plistDataById: entries,
                aeroSpaceModes: allBindings,
                appHotkeys: [],
                spacesSettings: spaces
            )
            let backupFile = supportDir
                .appendingPathComponent(MacOSShortcutsManager.subdirectoryName)
                .appendingPathComponent(MacOSShortcutsManager.activeBackupFilename)
            let loadedBackup: MacOSShortcutsBackup? = {
                guard FileManager.default.fileExists(atPath: backupFile.path),
                      let data = try? Data(contentsOf: backupFile)
                else { return nil }
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                return try? decoder.decode(MacOSShortcutsBackup.self, from: data)
            }()
            let backupNote: String
            if let loadedBackup, (!loadedBackup.entries.isEmpty || !loadedBackup.addedAeroSpaceBindings.isEmpty) {
                let kCount = loadedBackup.entries.count
                let bCount = loadedBackup.addedAeroSpaceBindings.count
                if bCount > 0 {
                    backupNote = "\(kCount) keys + \(bCount) AeroSpace \(bCount == 1 ? "binding" : "bindings") saved for restore"
                } else {
                    backupNote = "\(kCount) keys saved for restore"
                }
            } else {
                backupNote = "no saved backup"
            }
            return "\(report.enabledItems.count) enabled (\(report.clashingItems.count) clashing, \(report.confusingItems.count) confusing Spaces), \(backupNote)"
        }

        let resolvedUpdateInfo = updateInfo ?? UpdateBundleInfo(
            feedURL: AppInfo.updateFeedURL,
            publicEDKey: nil,
            shortVersion: nil,
            buildVersion: nil,
            isAppBundle: false,
            hasSparkleFramework: false
        )
        let updateEval = UpdateConfigEvaluator.evaluate(resolvedUpdateInfo)
        out.append(SelfTestCheck(
            name: "updates",
            passed: updateEval.selfTestPassed,
            detail: updateEval.selfTestDetail
        ))
        return out
    }

    private struct Failure: Error { let text: String; init(_ t: String) { text = t } }

    private static func describe(_ error: Error) -> String {
        if let f = error as? Failure { return f.text }
        switch error as? CLIError {
        case .timedOut?: return "AeroSpace didn't answer in time"
        case .notInstalled?: return "the aerospace command wasn't found"
        case .notRunning(let m)?: return "AeroSpace isn't running (\(m.trimmingCharacters(in: .whitespacesAndNewlines)))"
        case .failed(let r)?: return "rc=\(r.exitCode) \(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines))"
        case nil: return "\(error)"
        }
    }
}
