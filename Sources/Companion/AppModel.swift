import AppKit
import CompanionCore
import Observation
import os
import ServiceManagement

@MainActor @Observable
final class AppModel {
    var snapshot: Snapshot?
    var status: AppStatus = .ok
    var activeSetupName: String?
    /// Last window AeroSpace said was focused. Sticky: opening our own popover can make
    /// AeroSpace report "no focused window", and the layout bar still needs a target.
    var focusedWindowId: Int?
    var focusedWorkspace: String?
    /// What stops setups from switching, in words; nil when all is well. Read from the file when the popover opens.
    var configProblem: ConfigProblem?

    /// «Open at login», as the system reports it (read when the window opens; never registered on its own).
    var loginItem = LoginItemUI.unknown

    var setups: [Setup] = []
    var shortcuts = ShortcutIndex(modes: [:])

    /// The palette's key as shown in the menu («⌃⌥⌘P»); nil until chosen, or when nothing could be registered.
    var paletteHotkeyText: String?
    /// The overview's key as shown in the menu («⌃⌥⌘O»); nil until chosen, or when nothing could be registered.
    var overviewHotkeyText: String?
    /// Whether the user explicitly saved a custom palette/overview hotkey in UserDefaults.
    var hasCustomPaletteHotkey: Bool = UserDefaults.standard.string(forKey: AppHotkeyAction.palette.defaultsKey) != nil
    var hasCustomOverviewHotkey: Bool = UserDefaults.standard.string(forKey: AppHotkeyAction.overview.defaultsKey) != nil
    /// Active display text and custom-override tracking for every Hangar global hotkey action.
    var actionHotkeyTexts: [AppHotkeyAction: String] = [:]
    var customHotkeyActions: Set<AppHotkeyAction> = Set(AppHotkeyAction.allCases.filter {
        UserDefaults.standard.string(forKey: $0.defaultsKey) != nil
    })
    /// Read-only detection status for Logi Options+.
    var logiOptionsStatus: LogiOptionsStatus = .notInstalled
    /// Plain-English tooltip naming what «Undo last change» will restore.
    var undoTooltip: String = UndoSummary.defaultTooltip
    /// Whether Hangar automatically runs `balance-sizes` once when a visible tiled window spills off-screen.
    var autoBalanceOverflow: Bool = UserDefaults.standard.object(forKey: OverflowBalancer.defaultsKey) as? Bool
        ?? OverflowBalancer.defaultEnabled
    /// User-assigned desktop names (e.g. "1" → "Mail") stored in Hangar, never in ~/.aerospace.toml.
    var desktopLabels: DesktopLabels = DesktopLabelStore(directory: AppModel.supportDir).load()

    /// Whether Hangar briefly shows the bottom-of-screen HUD when switching desktops.
    var showDesktopSwitchHUD: Bool = UserDefaults.standard.object(forKey: DesktopSwitchHUD.defaultsKey) as? Bool
        ?? DesktopSwitchHUD.defaultEnabled
    /// Whether Hangar automatically moves remembered windows back when a setup returns (off = offer instead).
    var autoRestoreWindows: Bool = UserDefaults.standard.object(forKey: WindowRestorePlanner.autoRestoreDefaultsKey) as? Bool
        ?? WindowRestorePlanner.defaultAutoRestore
    /// Offered window restore plan when a remembered setup comes back and automatic restore is off.
    var pendingWindowRestore: WindowRestorePlan?
    /// Settings for following newly launched/activated ruled apps to their desktop (off by default).
    var appRuleFollowSettings: AppRuleFollowSettings = AppRuleFollowStore(directory: AppModel.supportDir).load()

    /// Read-only macOS desktop (Spaces) shortcuts status, saved backup, and last action note.
    var macOSShortcutsReport: MacOSShortcutsReport?
    var macOSShortcutsBackup: MacOSShortcutsBackup?
    var macOSShortcutsRestorePreview: MacOSShortcutsRestorePreview?
    var macOSShortcutsMissingBindingsPlan: MacOSMissingBindingsPlan?
    var macOSShortcutsStatusNote: String?
    var macOSShortcutsNeedsLogout = false
    var macOSShortcutsError: String?

    /// Live base config and parsed items shown in the Settings window.
    var settingsBaseText = ""
    var shortcutBindings: [ShortcutBinding] = []
    var appRuleEntries: [AppRuleEntry] = []
    var runningApps: [RunningApp] = []
    var settingsLoadError: String?

    /// Per-desktop miniature layouts (live CG/AX bounds + session cache + schematic fallback) and persistent desktop list.
    var desktopLayouts: [String: DesktopMiniLayout] = [:]
    var persistentDesktopNames: [String] = []
    var accessibilityTrusted: Bool = WindowBoundsProvider.isAccessibilityTrusted
    var accessibilityPrompt = AccessibilityPromptState()

    @ObservationIgnored private var layoutCache = DesktopLayoutCache()
    @ObservationIgnored private var overflowBalancer = OverflowBalancer()
    @ObservationIgnored private var overflowCheckTask: Task<Void, Never>?
    @ObservationIgnored private var activeSetupId: UUID?
    @ObservationIgnored private var recentlyTouchedDesktops: [String: Date] = [:]
    @ObservationIgnored private var quietWindowSnapshotTask: Task<Void, Never>?
    @ObservationIgnored private var lastWindowRestoreUndo: (setupName: String, actions: [AeroAction], count: Int)?
    /// Any change of what «Undo» points at (a config write or a window restore) supersedes a desktop reorder.
    @ObservationIgnored private var lastUndoIsWindowRestore = false {
        didSet { lastDesktopReorderUndo = nil }
    }
    /// Set while a desktop reorder is the latest undoable change: Undo then also puts labels and windows back.
    @ObservationIgnored private var lastDesktopReorderUndo: (inverse: [String: String], screenId: Int, configEdited: Bool, summary: String)?
    @ObservationIgnored private var isReorderingDesktops = false
    @ObservationIgnored private var appRuleFollowTracker = AppRuleFollowTracker()
    @ObservationIgnored private var workspaceActivateObserver: NSObjectProtocol?
    @ObservationIgnored private var switchRefusalTracker = SwitchRefusalTracker()
    @ObservationIgnored private var liveBindingsByMode: [String: [String: String]] = [:]
    @ObservationIgnored private lazy var macOSShortcutsManager = MacOSShortcutsManager(
        supportDir: Self.supportDir,
        backend: LiveSymbolicHotKeysBackend(),
        activator: LiveSymbolicHotKeysActivator()
    )

    @ObservationIgnored private var currentMode = "main"
    @ObservationIgnored private let hotkeys = HotkeyManager()
    @ObservationIgnored private var bindingKeys: [String] = []
    @ObservationIgnored private var paletteHistory = PaletteHistory()
    @ObservationIgnored private var paletteHistoryLoaded = false
    @ObservationIgnored private var hotkeyTrouble: String?
    @ObservationIgnored private var overviewHotkeyTrouble: String?
    @ObservationIgnored private var actionHotkeyTroubles: [AppHotkeyAction: String] = [:]
    @ObservationIgnored private var overviewSession = OverviewSession()
    @ObservationIgnored private var watcher: DisplayWatcher?
    @ObservationIgnored var switcher: SetupSwitcher?
    @ObservationIgnored var writer: SafeWriter?
    @ObservationIgnored let client: AeroSpaceClient
    @ObservationIgnored let health = CLIHealth()
    @ObservationIgnored private var recovery: HangRecovery?
    @ObservationIgnored private var workspaceLaunchObserver: NSObjectProtocol?
    /// Screens changed while AeroSpace wasn't answering: look again once it does.
    @ObservationIgnored private var displaysPending = false
    @ObservationIgnored private var liveSync: LiveSync?
    @ObservationIgnored private var popoverOpen = false
    @ObservationIgnored private let log = Logger(subsystem: "app.aerospace-companion", category: "refresh")
    @ObservationIgnored private var configURL: URL?
    @ObservationIgnored private var versionStatus: AppStatus?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var servicesStarting = false
    @ObservationIgnored private let onboarding = OnboardingStore()
    @ObservationIgnored private var didAttemptFirstRunWelcome = false
    /// In-app updater (inactive in local dev builds).
    @ObservationIgnored let updater = AppUpdater()
    /// Mode changes go to the key guide (Task 13).
    @ObservationIgnored var onModeChanged: ((String) -> Void)?

    init() {
        DiagLog.shared.configure(directory: DiagLog.defaultDirectory)
        if ProcessInfo.processInfo.environment["HANGAR_DEBUG"] == "1"
            || UserDefaults.standard.bool(forKey: "diagDebug") {
            DiagLog.shared.setDebugEnabled(true)
        }
        client = AeroSpaceClient(runner: HangGuardRunner(LoggedRunner(ProcessRunner(binary: nil)), health: health))
        DiagLog.shared.log("app", "launch")
    }

    var isReadOnly: Bool { status.isReadOnly }

    /// AeroSpace is there and answering.
    var isReachable: Bool { status.isReachable }

    func start() {
        guard !started else { return }
        started = true
        onModeChanged = { [weak self] mode in self?.modeChanged(mode) }
        let runner = client.runner
        let recovery = HangRecovery(health: health) { [runner] in _ = try? await runner.run(["list-monitors", "--count"]) }
        self.recovery = recovery
        health.onChange { [weak self] hung in
            Task { @MainActor in await self?.hangChanged(hung) }
            Task { await recovery.hungChanged(hung) }
        }
        let sync = LiveSync(
            makeEvents: { EventStream(binary: ProcessRunner.resolveBinary()).events() },
            probe: { (try? await runner.run(["list-monitors", "--count"]))?.exitCode == 0 },
            refresh: { [weak self] in await self?.refresh() },
            onEvent: { [weak self] event in await self?.handle(event) },
            onAvailability: { [weak self] up in await self?.availabilityChanged(up) })
        liveSync = sync
        Task { await sync.start() }
        workspaceLaunchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bid = app?.bundleIdentifier
            let name = app?.localizedName
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let bid, bid != Bundle.main.bundleIdentifier {
                    self.appRuleFollowTracker.recordUserAction(bundleId: bid, at: Date())
                }
                if bid == AeroSpaceInstallation.appBundleId || name == "AeroSpace" {
                    DiagLog.shared.log("health", "AeroSpace launched; refreshing health")
                    try? await Task.sleep(for: .milliseconds(500))
                    await self.recheckAeroSpaceHealth()
                }
            }
        }
        workspaceActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bid = app?.bundleIdentifier
            Task { @MainActor [weak self] in
                guard let self, let bid, bid != Bundle.main.bundleIdentifier else { return }
                self.appRuleFollowTracker.recordUserAction(bundleId: bid, at: Date())
            }
        }
        updater.start()
        // Fallback so first-run Welcome still appears cleanly if AeroSpace isn't running yet.
        Task {
            try? await Task.sleep(for: .milliseconds(1500))
            self.maybeShowFirstRunWelcome()
        }
    }

    /// The popover (or its window) appeared or went away. Closed and idle means no CLI calls at all.
    func setPopoverOpen(_ open: Bool) {
        guard open != popoverOpen else { return }
        popoverOpen = open
        Task { await liveSync?.setOpen(open) }
        if open {
            refreshLoginItem()
            refreshUndoTooltip()
        }
        if open { Task { await reloadSetups(); configProblem = await switcher?.configProblem() } }
    }

    /// Something visible may have changed: cheap while the popover is closed.
    private func invalidate() { Task { await liveSync?.invalidate() } }

    /// Two calls in a row got no answer, or AeroSpace answered again.
    private func hangChanged(_ hung: Bool) async {
        if hung {
            status = .notResponding
            return
        }
        status = versionStatus ?? .ok
        invalidate()
        if displaysPending {
            displaysPending = false
            await displaysChanged(DisplayWatcher.currentFingerprint())
        }
    }

    private func availabilityChanged(_ up: Bool) {
        guard !up else { return }
        // A probe that timed out says "not responding", not "not running": the guard owns that status.
        guard !health.isHung else { return }
        let probe = AeroSpaceInstallation.detectLive { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path }
        status = probe.isInstalled ? .notRunning : .notInstalled
        snapshot = nil
        versionStatus = nil
    }

    private func handle(_ event: AeroEvent) {
        switch event {
        case .modeChanged(let mode): onModeChanged?(mode)
        case .focusChanged(let id, let ws):
            if let id, id != focusedWindowId { focusedWindowId = id }
            if ws != focusedWorkspace { focusedWorkspace = ws }
            recordDesktopTouch(ws)
        case .focusedWorkspaceChanged(let ws, let prev):
            if ws != focusedWorkspace { focusedWorkspace = ws }
            recordDesktopTouch(ws)
            if let prev { recordDesktopTouch(prev) }
            showDesktopSwitchHUDIfNeeded(workspace: ws, previous: prev)
            scheduleOverflowCheck()
        case .focusedMonitorChanged(_, let ws):
            if ws != focusedWorkspace { focusedWorkspace = ws }
            recordDesktopTouch(ws)
        case .windowDetected(_, _, let bundleId, _):
            scheduleOverflowCheck()
            scheduleQuietWindowSnapshot()
            handleAppRuleFollowIfNeeded(bundleId: bundleId)
        default: break
        }
    }

    func refresh() async {
        let t0 = ContinuousClock.now
        let procs0 = ProcessCounter.shared.count
        do {
            if versionStatus == nil { versionStatus = AppStatus.forVersion(try await client.version()) }
            if configURL == nil { configURL = try? await client.configPath() }
            await ensureServices()
            async let monitors = client.monitors()
            async let workspaces = client.workspaces()
            async let windows = client.windows()
            async let focused = client.focusedWindowId()
            let (m, w, win, f) = try await (monitors, workspaces, windows, focused)
            let configText = configURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            let persistentList = configText.map { DesktopConfig.parsePersistentWorkspaces(in: $0) } ?? []
            if persistentList != persistentDesktopNames { persistentDesktopNames = persistentList }
            if let configText, let doc = try? ConfigDocument.parse(configText) {
                let parsedRules = AppRulesConfig.parse(baseText: doc.base)
                if parsedRules != appRuleEntries { appRuleEntries = parsedRules }
            }
            let persistent = Set(persistentList)
            let next = Snapshot.build(monitors: m, workspaces: w, windows: win, persistent: persistent)
            let snapshotChanged = next != snapshot
            if snapshotChanged { snapshot = next }
            refreshDesktopLayouts(for: next)
            if snapshotChanged {
                await balanceOverflowingDesktops(in: next)
                scheduleQuietWindowSnapshot()
            }
            let nextStatus = health.isHung ? AppStatus.notResponding : (versionStatus ?? .ok)
            if nextStatus != status { status = nextStatus }
            if let f, f != focusedWindowId { focusedWindowId = f }
            if popoverOpen {
                let problem = await switcher?.configProblem()
                if problem != configProblem { configProblem = problem }
            }
            if OverviewPanel.isOpen { updateOverviewIfOpen() }
        } catch {
            let probe = AeroSpaceInstallation.detectLive { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path }
            if let down = AppStatus.from(error: error, isInstalled: probe.isInstalled) {
                if down != status { status = down }
                snapshot = nil
                versionStatus = nil
            }
            // Any other failure: keep what we last showed.
        }
        let d = (ContinuousClock.now - t0).components
        let ms = d.seconds * 1000 + d.attoseconds / 1_000_000_000_000_000
        DiagLog.shared.log("refresh", "\(ms) ms, \(ProcessCounter.shared.count - procs0) processes")
        log.debug("refresh \(ms, privacy: .public) ms, \(ProcessCounter.shared.count - procs0, privacy: .public) processes, \(ProcessCounter.shared.count, privacy: .public) since launch")
    }

    // MARK: AeroSpace health actions

    func copyBrewInstallCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(AeroSpaceInstallation.brewInstallCommand, forType: .string)
        DiagLog.shared.log("health", "copied brew install command")
    }

    func openAeroSpaceGitHub() {
        if let url = URL(string: AeroSpaceInstallation.gitHubURLString) {
            NSWorkspace.shared.open(url)
        }
    }

    func openAeroSpace() {
        let probe = AeroSpaceInstallation.detectLive {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path
        }
        guard let path = probe.appPath else {
            status = probe.isInstalled ? .notRunning : .notInstalled
            showToast("AeroSpace.app wasn’t found in /Applications.")
            return
        }
        DiagLog.shared.log("health", "opening AeroSpace at \(path)")
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                Task { @MainActor in
                    self.showToast("Couldn’t open AeroSpace: \(error.localizedDescription)")
                }
            }
        }
    }

    func restartAeroSpace() async {
        DiagLog.shared.log("health", "restarting AeroSpace on user request")
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: AeroSpaceInstallation.appBundleId)
        for app in running {
            _ = app.terminate()
        }
        if !running.isEmpty {
            try? await Task.sleep(for: .milliseconds(900))
            for app in running where !app.isTerminated {
                _ = app.forceTerminate()
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        openAeroSpace()
        try? await Task.sleep(for: .milliseconds(700))
        await recheckAeroSpaceHealth()
    }

    func recheckAeroSpaceHealth() async {
        let probe = AeroSpaceInstallation.detectLive {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path
        }
        if !probe.isInstalled {
            status = .notInstalled
            snapshot = nil
            versionStatus = nil
            return
        }
        await refresh()
        if isReachable {
            invalidate()
        }
    }

    // MARK: Setups and undo

    private static var supportDir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(AppInfo.supportDirName)
    }

    /// Built once AeroSpace has told us its version and where its config lives.
    private func ensureServices() async {
        guard switcher == nil, !servicesStarting, let url = configURL else { return }
        servicesStarting = true // set before the first await: two refreshes must not both build services
        defer { servicesStarting = false }
        guard let version = try? await client.version(), switcher == nil else { return }
        let dir = Self.supportDir
        let writer = SafeWriter(configURL: url, backups: BackupStore(directory: dir.appendingPathComponent("backups")),
                                runner: client.runner, health: health)
        self.writer = writer
        switcher = SetupSwitcher(store: SetupStore(directory: dir), writer: writer, configURL: url, version: version,
                                 liveVersion: { [client] in try? await client.version() },
                                 fingerprintNow: { await MainActor.run { DisplayWatcher.currentFingerprint() } },
                                 health: health)
        await reloadSetups()
        await reloadShortcuts()
        maybeShowFirstRunWelcome()
        // Screens plugged in or out, or a wake from sleep → one quiet switch after things settle (the switcher
        // debounces, and reads who is plugged in once it is quiet).
        watcher?.stop()
        watcher = DisplayWatcher { [weak self] name, fp in
            DiagLog.shared.log("display", "\(name): \(fp.displays.count) screens now: \(fp.summary)")
            Task { await self?.displaysChanged(fp) }
        }
        Task { await displaysChanged(DisplayWatcher.currentFingerprint()) } // first run, or screens changed while we were off
    }

    // MARK: Key guide

    /// Any mode but main shows its keys; coming back to main hides them.
    private func modeChanged(_ mode: String) {
        currentMode = mode
        guard mode != "main" else { KeyGuidePanel.hide(); return }
        Task {
            guard let bindings = try? await client.bindings(mode: mode), currentMode == mode else { return }
            let info = ModeDescriptions.describe(mode: mode, shortcuts: shortcuts)
            let subtitle = [info.summary, info.exitHint].compactMap { $0 }.joined(separator: " · ")
            KeyGuidePanel.show(
                title: "\(info.title): pick a key",
                subtitle: subtitle,
                rows: KeyGuide.rows(bindings: bindings),
                interactive: false
            )
        }
    }

    /// «Show shortcuts»: the main mode's keys, until Esc or a click elsewhere.
    func showShortcuts() async {
        guard let bindings = try? await client.bindings(mode: "main") else {
            showToast("Couldn't read your shortcuts.")
            return
        }
        KeyGuidePanel.show(title: "Shortcuts", rows: KeyGuide.rows(bindings: bindings), interactive: true)
    }

    /// The last ~200 lines of the diagnostics log, for pasting into a bug report.
    static func loginStatus() -> LoginItemStatus {
        switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        case .notRegistered: .notRegistered
        @unknown default: .notRegistered
        }
    }

    func refreshLoginItem() {
        let next = LoginItemUI(Self.loginStatus())
        if next != loginItem { loginItem = next }
    }

    func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            DiagLog.shared.log("login", "open at login \(on ? "on" : "off") → \(Self.loginStatus())")
        } catch {
            DiagLog.shared.log("login", "open at login \(on ? "on" : "off") failed: \(error.localizedDescription)")
            showToast("Couldn't change Open at login: \(error.localizedDescription)")
        }
        refreshLoginItem() // show what the system says, not what was asked
    }

    func setAutoBalanceOverflow(_ on: Bool) {
        autoBalanceOverflow = on
        UserDefaults.standard.set(on, forKey: OverflowBalancer.defaultsKey)
        DiagLog.shared.log("layout", "auto-balance overflow \(on ? "on" : "off")")
    }

    func setDesktopLabel(_ raw: String, for desktopId: String) {
        let next = desktopLabels.setting(raw, for: desktopId)
        guard next != desktopLabels else { return }
        desktopLabels = next
        let store = DesktopLabelStore(directory: Self.supportDir)
        let saved = next
        Task.detached { try? store.save(saved) }
        if let label = next.label(for: desktopId) {
            DiagLog.shared.log("labels", "desktop \(desktopId) labeled \"\(label)\"")
        } else {
            DiagLog.shared.log("labels", "desktop \(desktopId) label cleared")
        }
        if OverviewPanel.isOpen { updateOverviewIfOpen() }
        if PalettePanel.isOpen { PalettePanel.update(items: paletteItems()) }
    }

    func setGlobalAppRuleFollow(_ on: Bool) {
        appRuleFollowSettings.globalEnabled = on
        let store = AppRuleFollowStore(directory: Self.supportDir)
        let saved = appRuleFollowSettings
        Task.detached { try? store.save(saved) }
        DiagLog.shared.log("follow", "global follow-to-desktop \(on ? "on" : "off")")
    }

    func isRuleFollowEnabled(for bundleId: String) -> Bool {
        appRuleFollowSettings.isRuleEnabled(for: bundleId)
    }

    func setRuleFollowEnabled(_ on: Bool, for bundleId: String) {
        appRuleFollowSettings.setRuleEnabled(on, for: bundleId)
        let store = AppRuleFollowStore(directory: Self.supportDir)
        let saved = appRuleFollowSettings
        Task.detached { try? store.save(saved) }
        DiagLog.shared.log("follow", "rule follow \(bundleId) \(on ? "on" : "off")")
    }

    private func handleAppRuleFollowIfNeeded(bundleId: String?) {
        let outcome = appRuleFollowTracker.evaluate(
            bundleId: bundleId,
            rules: appRuleEntries,
            settings: appRuleFollowSettings,
            currentFocusedWorkspace: focusedDesktop,
            isOverviewOpen: OverviewPanel.isOpen,
            isReadOnly: isReadOnly,
            now: Date()
        )
        switch outcome {
        case .follow(let workspace, let bid):
            DiagLog.shared.log("follow", "following \(bid) to desktop \(workspace)")
            Task { @MainActor [weak self] in
                await self?.perform(.focusWorkspace(workspace))
            }
        case .ignore:
            break
        }
    }

    func setAutoRestoreWindows(_ on: Bool) {
        autoRestoreWindows = on
        UserDefaults.standard.set(on, forKey: WindowRestorePlanner.autoRestoreDefaultsKey)
        DiagLog.shared.log("restore", "automatic window restore \(on ? "on" : "off")")
    }

    func dismissPendingWindowRestore() {
        if let plan = pendingWindowRestore {
            DiagLog.shared.log("restore", "dismissed offer for \(plan.setupName)")
        }
        pendingWindowRestore = nil
    }

    func applyPendingWindowRestore() async {
        guard let plan = pendingWindowRestore else { return }
        await applyWindowRestore(plan, automatic: false)
    }

    private func recordDesktopTouch(_ desktopId: String) {
        guard !desktopId.isEmpty else { return }
        recentlyTouchedDesktops[desktopId] = Date()
    }

    private func scheduleQuietWindowSnapshot() {
        quietWindowSnapshotTask?.cancel()
        quietWindowSnapshotTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(WindowRestorePlanner.quietCaptureSeconds))
            guard !Task.isCancelled, let self else { return }
            self.captureActiveSetupWindowSnapshot(reason: "quiet")
        }
    }

    private func captureActiveSetupWindowSnapshot(reason: String, allowMismatchWithCurrentDisplays: Bool = false) {
        guard let setupId = activeSetupId,
              let setup = setups.first(where: { $0.id == setupId }),
              let snap = snapshot
        else { return }
        if !allowMismatchWithCurrentDisplays {
            let liveFp = DisplayWatcher.currentFingerprint()
            guard setup.fingerprint.isSame(as: liveFp) else { return }
        }
        let captured = WindowRestorePlanner.capture(snapshot: snap, setupId: setupId, at: Date())
        let store = WindowSnapshotStore(directory: Self.supportDir)
        let setupName = setup.name
        Task.detached { try? store.save(captured) }
        DiagLog.shared.debug("restore", "captured \(captured.windows.count) windows for \"\(setupName)\" (\(reason))")
    }

    private func evaluateWindowRestoreForReturningSetup(setupId: UUID, setupName: String) async {
        guard !isReadOnly, !health.isHung, isReachable else { return }
        // Let AeroSpace finish moving desktops to their monitors after reload-config.
        try? await Task.sleep(for: .milliseconds(450))
        await refresh()
        guard let liveSnap = snapshot else { return }
        let store = WindowSnapshotStore(directory: Self.supportDir)
        guard let saved = store.snapshot(for: setupId) else { return }

        let plan = WindowRestorePlanner.plan(
            saved: saved,
            setupName: setupName,
            live: liveSnap,
            knownDesktops: Set(persistentDesktopNames),
            recentlyTouchedDesktops: recentlyTouchedDesktops,
            now: Date(),
            recentTouchWindowSeconds: WindowRestorePlanner.defaultRecentTouchSeconds,
            includeFloatingAndFullscreen: false
        )
        DiagLog.shared.log("restore", "plan \(plan.logSummary)")
        guard !plan.isEmpty else {
            pendingWindowRestore = nil
            return
        }

        if autoRestoreWindows {
            await applyWindowRestore(plan, automatic: true)
        } else {
            pendingWindowRestore = plan
            let toastText = plan.disclosureNote.map { "\(plan.offerTitle) · \($0)" } ?? plan.offerTitle
            showToast(toastText, action: (title: "Put windows back", run: { [weak self] in
                Task { await self?.applyPendingWindowRestore() }
            }))
        }
    }

    private func applyWindowRestore(_ plan: WindowRestorePlan, automatic: Bool) async {
        guard !isReadOnly else {
            showToast("Read-only: this AeroSpace version is newer than the app knows.")
            return
        }
        guard !health.isHung else {
            showToast("AeroSpace isn't responding. Nothing was changed.")
            return
        }
        pendingWindowRestore = nil

        var executed: [WindowRestoreMove] = []
        for move in plan.moves {
            do {
                try await client.perform(.moveWindow(move.windowId, toWorkspace: move.toDesktop))
                executed.append(move)
                DiagLog.shared.log("restore", "moved \(move.appName) (#\(move.windowId)) \(move.fromDesktop) -> \(move.toDesktop) [\(move.matchKind)]")
            } catch {
                DiagLog.shared.log("restore", "skipped \(move.appName) (#\(move.windowId)): \(error)")
            }
        }

        guard !executed.isEmpty else {
            showToast("No windows needed moving.")
            return
        }

        let undoActions = executed.reversed().map { AeroAction.moveWindow($0.windowId, toWorkspace: $0.fromDesktop) }
        lastWindowRestoreUndo = (setupName: plan.setupName, actions: undoActions, count: executed.count)
        lastUndoIsWindowRestore = true
        refreshUndoTooltip()

        let mode = automatic ? "auto" : "manual"
        DiagLog.shared.log("restore", "applied (\(mode)) \(executed.count) moves for \"\(plan.setupName)\"")

        let n = executed.count
        var msg = "Put \(n) \(n == 1 ? "window" : "windows") back"
        if let note = plan.disclosureNote {
            msg += " · \(note)"
        }
        showToast(msg, action: (title: "Undo", run: { [weak self] in
            Task { await self?.undoLastWindowRestore() }
        }))
        invalidate()
        if OverviewPanel.isOpen { await refresh() }
    }

    func undoLastWindowRestore() async {
        guard let undo = lastWindowRestoreUndo else { return }
        guard !isReadOnly, !health.isHung else {
            showToast("AeroSpace isn't ready. Nothing was changed.")
            return
        }
        var undone = 0
        for action in undo.actions {
            if (try? await client.perform(action)) != nil {
                undone += 1
            }
        }
        lastWindowRestoreUndo = nil
        lastUndoIsWindowRestore = false
        refreshUndoTooltip()
        DiagLog.shared.log("restore", "undid \(undone)/\(undo.count) window moves for \"\(undo.setupName)\"")
        showToast("Undid window restore (\(undone) \(undone == 1 ? "window" : "windows"))")
        invalidate()
        if OverviewPanel.isOpen { await refresh() }
    }

    func setShowDesktopSwitchHUD(_ on: Bool) {
        showDesktopSwitchHUD = on
        UserDefaults.standard.set(on, forKey: DesktopSwitchHUD.defaultsKey)
        if !on { DesktopSwitchHUDPanel.hide(animated: false) }
        DiagLog.shared.log("hud", "desktop switch indicator \(on ? "on" : "off")")
    }

    private func showDesktopSwitchHUDIfNeeded(workspace: String, previous: String?) {
        guard DesktopSwitchHUD.shouldShow(
            enabled: showDesktopSwitchHUD,
            isOverviewOpen: OverviewPanel.isOpen,
            workspace: workspace,
            previousWorkspace: previous
        ) else { return }

        let state = DesktopSwitchHUD.state(forWorkspace: workspace, in: snapshot, labels: desktopLabels)
        DesktopSwitchHUDPanel.show(state: state, screens: snapshot?.screens ?? [])

        // If the workspace wasn't in our cached snapshot yet (e.g. brand-new dynamic desktop),
        // refresh once and update the HUD in place if the user is still on that desktop.
        if state.screenId == nil, isReachable, !health.isHung {
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.refresh()
                guard self.focusedWorkspace == workspace,
                      self.showDesktopSwitchHUD,
                      !OverviewPanel.isOpen
                else { return }
                let updated = DesktopSwitchHUD.state(forWorkspace: workspace, in: self.snapshot, labels: self.desktopLabels)
                if updated.screenId != nil {
                    DesktopSwitchHUDPanel.show(state: updated, screens: self.snapshot?.screens ?? [])
                }
            }
        }
    }

    func openLoginItemsSettings() { SMAppService.openSystemSettingsLoginItems() }

    func copyDiagnostics() {
        Task.detached {
            let text = DiagLog.shared.tail(lines: 200)
            await MainActor.run {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text.isEmpty ? "(nothing logged yet)\n" : text, forType: .string)
                ToastPanel.show("Copied the last lines of the diagnostics log.", action: nil)
            }
        }
    }

    func refreshUndoTooltip() {
        if let reorder = lastDesktopReorderUndo {
            undoTooltip = "Undo: \(reorder.summary)"
            return
        }
        if lastUndoIsWindowRestore, let undo = lastWindowRestoreUndo {
            let n = undo.count
            undoTooltip = "Undo: Put \(n) \(n == 1 ? "window" : "windows") back (\(undo.setupName))"
            return
        }
        let latest = try? BackupStore(directory: Self.supportDir.appendingPathComponent("backups")).latest()?.lastPathComponent
        let next = UndoSummary.tooltip(backupFilename: latest)
        if next != undoTooltip { undoTooltip = next }
    }

    func openBackupsFolder() {
        let backups = Self.supportDir.appendingPathComponent("backups")
        if FileManager.default.fileExists(atPath: backups.path) {
            NSWorkspace.shared.open(backups)
        } else if FileManager.default.fileExists(atPath: Self.supportDir.path) {
            NSWorkspace.shared.open(Self.supportDir)
        } else {
            showToast("No backups have been created yet.")
        }
    }

    func showTips(initialStep: WelcomeStep = .welcome) {
        WelcomeWindow.show(model: self, initialStep: initialStep) { [weak self] in
            self?.onboarding.markCompleted()
        }
    }

    func showModesHelp() {
        showTips(initialStep: .modes)
    }

    private func maybeShowFirstRunWelcome() {
        guard !didAttemptFirstRunWelcome, onboarding.shouldShowOnLaunch else { return }
        didAttemptFirstRunWelcome = true
        showTips(initialStep: .welcome)
    }

    func displaysChanged(_ fp: ScreenFingerprint) async {
        if OverviewPanel.isOpen { closeOverview() }
        // Snapshot the previously-active setup right before acting on a display change.
        let previousSetupId = activeSetupId
        if let prevId = previousSetupId,
           let prevSetup = setups.first(where: { $0.id == prevId }),
           !prevSetup.fingerprint.isSame(as: fp) {
            captureActiveSetupWindowSnapshot(reason: "before-display-change", allowMismatchWithCurrentDisplays: true)
            pendingWindowRestore = nil
        }
        guard let switcher else { return }
        let notice = await switcher.displaysChanged(fp)
        if notice == .notResponding { displaysPending = true } // settle once more when it answers
        await show(notice, automatic: true)
        if case .switched(let name) = notice,
           let newId = activeSetupId,
           newId != previousSetupId {
            await evaluateWindowRestoreForReturningSetup(setupId: newId, setupName: name)
        }
        scheduleOverflowCheck(delayMs: 400)
    }

    /// The setup name as Overview shows it: flagged when the connected screens are not that setup's
    /// screens (AeroSpace is running the closest saved setup), so "Laptop only" never sits over three screens.
    var activeSetupOverviewLabel: String? {
        guard let name = activeSetupName else { return nil }
        guard let setup = setups.first(where: { $0.name == name }),
              setup.fingerprint.isSame(as: DisplayWatcher.currentFingerprint()) else {
            return "\(name) · closest match, not saved for these screens"
        }
        return name
    }

    func reloadSetups() async {
        setups = (try? SetupStore(directory: Self.supportDir).load()) ?? []
        activeSetupId = await switcher?.currentActiveSetupId()
        activeSetupName = await switcher?.activeSetupName()
    }

    func reloadShortcuts() async {
        guard let modes = try? await client.modes() else { return }
        var all: [String: [String: String]] = [:]
        for m in modes { all[m] = try? await client.bindings(mode: m) }
        liveBindingsByMode = all
        shortcuts = ShortcutIndex(modes: all)
        bindingKeys = all.values.flatMap(\.keys)
        setUpHotkeys()
        refreshMacOSShortcuts()
    }

    // MARK: Command palette & overview hotkeys

    private var historyStore: HistoryStore { HistoryStore(directory: Self.supportDir) }

    /// Picks keys no AeroSpace binding uses (and that don't clash with each other) and claims them.
    /// Runs again whenever the shortcuts are re-read, so a binding added later moves our hotkeys out of the way.
    func setUpHotkeys() {
        setUpPaletteHotkey()
        setUpOverviewHotkey()
        setUpOptionalHotkeys()
    }

    var paletteHotkeySpec: HotkeySpec? { hotkeys.current(for: .palette) }
    var overviewHotkeySpec: HotkeySpec? { hotkeys.current(for: .overview) }
    var allActiveAppHotkeys: [AppHotkeyAction: HotkeySpec] { hotkeys.registered }

    func hotkeySpec(for action: AppHotkeyAction) -> HotkeySpec? { hotkeys.current(for: action) }
    func hotkeyText(for action: AppHotkeyAction) -> String? { actionHotkeyTexts[action] }
    func hasCustomHotkey(for action: AppHotkeyAction) -> Bool { customHotkeyActions.contains(action) }

    func setPaletteHotkey(_ spec: HotkeySpec?) {
        setHotkey(spec, for: .palette)
    }

    func setOverviewHotkey(_ spec: HotkeySpec?) {
        setHotkey(spec, for: .overview)
    }

    func setHotkey(_ spec: HotkeySpec?, for action: AppHotkeyAction) {
        if let spec {
            UserDefaults.standard.set(spec.text, forKey: action.defaultsKey)
            customHotkeyActions.insert(action)
        } else {
            UserDefaults.standard.removeObject(forKey: action.defaultsKey)
            customHotkeyActions.remove(action)
        }
        hasCustomPaletteHotkey = customHotkeyActions.contains(.palette)
        hasCustomOverviewHotkey = customHotkeyActions.contains(.overview)
        hotkeyTrouble = nil
        overviewHotkeyTrouble = nil
        actionHotkeyTroubles.removeValue(forKey: action)
        setUpHotkeys()
    }

    private func setUpPaletteHotkey() {
        let preferred = UserDefaults.standard.string(forKey: AppHotkeyAction.palette.defaultsKey).flatMap { HotkeySpec(parsing: $0) }
        guard let choice = HotkeyChooser.choose(preferred: preferred, taken: bindingKeys) else {
            hotkeys.unregister(.palette)
            paletteHotkeyText = nil
            actionHotkeyTexts.removeValue(forKey: .palette)
            tell("Every key the palette could use is taken by your AeroSpace bindings, so it has no shortcut. Use the menu.")
            return
        }
        if hotkeys.current(for: .palette) == choice.spec {
            paletteHotkeyText = choice.spec.display
            actionHotkeyTexts[.palette] = choice.spec.display
            return
        }
        let hadPreferred = preferred != nil && !choice.usedPreferred
        if hotkeys.register(choice.spec, for: .palette, onPress: { [weak self] in self?.togglePalette() }) {
            paletteHotkeyText = choice.spec.display
            actionHotkeyTexts[.palette] = choice.spec.display
            DiagLog.shared.log("palette", "hotkey \(choice.spec.text)")
            if hadPreferred { tell("Your palette key is already an AeroSpace binding. Using \(choice.spec.display) instead.") }
        } else {
            paletteHotkeyText = nil
            actionHotkeyTexts.removeValue(forKey: .palette)
            DiagLog.shared.log("palette", "couldn't register \(choice.spec.text)")
            tell("Couldn't claim \(choice.spec.display) for the command palette: another app uses it. Open it from the menu.")
        }
    }

    private func setUpOverviewHotkey() {
        let taken = bindingKeys + (hotkeys.current(for: .palette).map { [$0.text] } ?? [])
        let preferred = UserDefaults.standard.string(forKey: AppHotkeyAction.overview.defaultsKey).flatMap { HotkeySpec(parsing: $0) }
        guard let choice = HotkeyChooser.choose(
            preferred: preferred,
            taken: taken,
            candidates: HotkeyChooser.overviewCandidates
        ) else {
            hotkeys.unregister(.overview)
            overviewHotkeyText = nil
            actionHotkeyTexts.removeValue(forKey: .overview)
            tellOverview("Every key the overview could use is already taken, so it has no shortcut. Use the menu.")
            return
        }
        if hotkeys.current(for: .overview) == choice.spec {
            overviewHotkeyText = choice.spec.display
            actionHotkeyTexts[.overview] = choice.spec.display
            return
        }
        let hadPreferred = preferred != nil && !choice.usedPreferred
        let registered = hotkeys.register(
            choice.spec,
            for: .overview,
            onPress: { [weak self] in self?.overviewHotkeyPressed() },
            onRelease: { [weak self] in self?.overviewHotkeyReleased() }
        )
        if registered {
            overviewHotkeyText = choice.spec.display
            actionHotkeyTexts[.overview] = choice.spec.display
            DiagLog.shared.log("overview", "hotkey \(choice.spec.text)")
            if hadPreferred { tellOverview("Your overview key is already taken. Using \(choice.spec.display) instead.") }
        } else {
            overviewHotkeyText = nil
            actionHotkeyTexts.removeValue(forKey: .overview)
            DiagLog.shared.log("overview", "couldn't register \(choice.spec.text)")
            tellOverview("Couldn't claim \(choice.spec.display) for the overview: another app uses it. Open it from the menu.")
        }
    }

    private func setUpOptionalHotkeys() {
        var taken = bindingKeys
        if let p = hotkeys.current(for: .palette) { taken.append(p.text) }
        if let o = hotkeys.current(for: .overview) { taken.append(o.text) }

        for action in AppHotkeyAction.optionalActions {
            let preferred = UserDefaults.standard.string(forKey: action.defaultsKey).flatMap { HotkeySpec(parsing: $0) }
            guard let preferred else {
                hotkeys.unregister(action)
                actionHotkeyTexts.removeValue(forKey: action)
                continue
            }
            guard let choice = AppHotkeyResolver.resolve(action: action, preferred: preferred, taken: taken) else {
                hotkeys.unregister(action)
                actionHotkeyTexts.removeValue(forKey: action)
                tellAction(action, "Your \(action.title) shortcut (\(preferred.display)) clashes with another shortcut. Pick a new key in Settings.")
                continue
            }
            taken.append(choice.spec.text)
            if hotkeys.current(for: action) == choice.spec {
                actionHotkeyTexts[action] = choice.spec.display
                continue
            }
            let ok = hotkeys.register(choice.spec, for: action, onPress: { [weak self] in
                self?.runAppHotkeyAction(action)
            })
            if ok {
                actionHotkeyTexts[action] = choice.spec.display
                DiagLog.shared.log("hotkey", "\(action.rawValue) \(choice.spec.text)")
            } else {
                actionHotkeyTexts.removeValue(forKey: action)
                DiagLog.shared.log("hotkey", "couldn't register \(action.rawValue) \(choice.spec.text)")
                tellAction(action, "Couldn't claim \(choice.spec.display) for \(action.title): another app uses it.")
            }
        }
    }

    private func runAppHotkeyAction(_ action: AppHotkeyAction) {
        switch action {
        case .palette: togglePalette()
        case .overview: toggleOverviewFromMenu()
        case .nextDesktop: Task { await perform(.focusNextWorkspace) }
        case .previousDesktop: Task { await perform(.focusPrevWorkspace) }
        case .backAndForthDesktop: Task { await perform(.workspaceBackAndForth) }
        case .settings: openSettings()
        case .showShortcuts: Task { await showShortcuts() }
        case .tips: showTips()
        case .undoLastChange: Task { await undoLastChange() }
        }
    }

    /// The same trouble is told once, not on every re-read.
    private func tell(_ text: String) {
        guard hotkeyTrouble != text else { return }
        hotkeyTrouble = text
        showToast(text)
    }

    private func tellOverview(_ text: String) {
        guard overviewHotkeyTrouble != text else { return }
        overviewHotkeyTrouble = text
        showToast(text)
    }

    private func tellAction(_ action: AppHotkeyAction, _ text: String) {
        guard actionHotkeyTroubles[action] != text else { return }
        actionHotkeyTroubles[action] = text
        showToast(text)
    }

    // MARK: URL scheme (hangar://) and Logi Options+ integration

    func handle(url: URL) {
        guard let action = HangarURL.parse(url, labels: desktopLabels) else {
            DiagLog.shared.log("url", "ignored unknown or malformed url: \(url.absoluteString)")
            return
        }
        DiagLog.shared.log("url", "open \(HangarURL.format(action))")
        runURLAction(action)
    }

    func runURLAction(_ action: HangarURLAction) {
        switch action {
        case .overview:
            toggleOverviewFromMenu()
        case .palette:
            togglePalette()
        case .settings(let section):
            let tab: SettingsTab = switch section {
            case .general: .general
            case .shortcuts, nil: .shortcuts
            case .appRules: .appRules
            case .logitech: .logitech
            case .macOSShortcuts: .macOS
            case .about: .about
            }
            openSettings(tab: tab)
        case .tips:
            showTips()
        case .shortcuts:
            Task { await showShortcuts() }
        case .undo:
            Task { await undoLastChange() }
        case .desktop(let name):
            Task { await perform(.focusWorkspace(name)) }
        case .nextDesktop:
            Task { await perform(.focusNextWorkspace) }
        case .previousDesktop:
            Task { await perform(.focusPrevWorkspace) }
        case .backAndForthDesktop:
            Task { await perform(.workspaceBackAndForth) }
        case .sendWindow(let desktop):
            Task { await runSendFocusedWindow(toDesktop: desktop) }
        case .layout(let command):
            Task { await runLayoutCommand(command) }
        case .setup(let target):
            Task { await runSwitchSetup(matching: target) }
        case .restoreMacOSShortcuts:
            Task { await restoreMacOSShortcuts() }
        }
    }

    private func runSendFocusedWindow(toDesktop desktop: String) async {
        guard !isReadOnly else {
            showToast("Read-only: this AeroSpace version is newer than the app knows.")
            return
        }
        guard !health.isHung else {
            showToast("AeroSpace isn't responding. Nothing was changed.")
            return
        }
        let liveId = (try? await client.focusedWindowId()) ?? focusedWindowId
        guard let winId = liveId else {
            showToast("No focused window to move.")
            return
        }
        _ = await perform(.moveWindow(winId, toWorkspace: desktop))
    }

    private func runLayoutCommand(_ command: HangarLayoutCommand) async {
        guard !isReadOnly else {
            showToast("Read-only: this AeroSpace version is newer than the app knows.")
            return
        }
        guard !health.isHung else {
            showToast("AeroSpace isn't responding. Nothing was changed.")
            return
        }
        switch command {
        case .balance, .flatten:
            if focusedDesktop == nil { await refresh() }
            guard let desk = focusedDesktop else {
                showToast("Couldn't find the current desktop.")
                return
            }
            let action: AeroAction = command == .balance ? .balanceSizes(workspace: desk) : .flatten(workspace: desk)
            _ = await perform(action)
        case .tiles, .accordion, .float, .fullscreen,
             .joinLeft, .joinRight, .joinUp, .joinDown,
             .swapLeft, .swapRight, .swapUp, .swapDown:
            let liveId = (try? await client.focusedWindowId()) ?? focusedWindowId
            guard let winId = liveId else {
                showToast("No focused window for that layout action.")
                return
            }
            let action: AeroAction = switch command {
            case .tiles: .toggleOrientation(winId)
            case .accordion: .toggleAccordion(winId)
            case .float: .toggleFloating(winId)
            case .fullscreen: .toggleFullscreen(winId)
            case .joinLeft: .joinWith(winId, .left)
            case .joinRight: .joinWith(winId, .right)
            case .joinUp: .joinWith(winId, .up)
            case .joinDown: .joinWith(winId, .down)
            case .swapLeft: .swap(winId, .left)
            case .swapRight: .swap(winId, .right)
            case .swapUp: .swap(winId, .up)
            case .swapDown: .swap(winId, .down)
            case .balance, .flatten: .balanceSizes(workspace: "") // unreachable
            }
            _ = await perform(action)
        }
    }

    private func runSwitchSetup(matching target: String) async {
        if switcher == nil { await refresh() }
        if setups.isEmpty { await reloadSetups() }
        guard let match = setups.first(where: {
            $0.id.uuidString.caseInsensitiveCompare(target) == .orderedSame
                || $0.name.caseInsensitiveCompare(target) == .orderedSame
        }) else {
            DiagLog.shared.log("url", "setup not found: \(target)")
            showToast("No saved setup named “\(target)”.")
            return
        }
        await chooseSetup(match.id)
    }

    func refreshLogiOptionsStatus() {
        let next = LogiOptionsDetector.detect(
            bundleURL: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path },
            fileExists: { FileManager.default.fileExists(atPath: $0) }
        )
        if next != logiOptionsStatus { logiOptionsStatus = next }
    }

    func openLogiOptionsPlus() {
        refreshLogiOptionsStatus()
        guard let path = logiOptionsStatus.appPath else {
            showToast("Logi Options+ wasn’t found on this Mac.")
            return
        }
        let appURL = URL(fileURLWithPath: path)
        NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                Task { @MainActor in
                    self.showToast("Couldn’t open Logi Options+: \(error.localizedDescription)")
                }
            }
        }
    }

    func togglePalette() {
        if PalettePanel.isOpen { PalettePanel.hide(); return }
        closeOverview()
        WelcomeWindow.close()
        if !paletteHistoryLoaded { paletteHistory = historyStore.load(); paletteHistoryLoaded = true }
        PalettePanel.show(items: paletteItems(), history: paletteHistory) { [weak self] item in self?.runPalette(item) }
        // The map's live sync sleeps while the popover is closed, so look again; the list swaps in what we find.
        Task {
            await refresh()
            if PalettePanel.isOpen { PalettePanel.update(items: paletteItems()) }
        }
    }

    private func paletteItems() -> [PaletteItem] {
        let backup = macOSShortcutsManager.loadActiveBackup()
        return PaletteBuilder.items(PaletteContext(
            snapshot: snapshot ?? Snapshot(screens: []), setups: setups, activeSetupName: activeSetupName,
            shortcuts: shortcuts, focusedWindowId: focusedWindowId, focusedDesktop: focusedDesktop,
            overviewHotkey: overviewHotkeyText,
            macOSShortcutsBackupCount: backup?.entries.count ?? 0,
            macOSShortcutsAddedBindingsCount: backup?.addedAeroSpaceBindings.count ?? 0,
            desktopLabels: desktopLabels,
            pendingWindowRestore: pendingWindowRestore))
    }

    func runPalette(_ item: PaletteItem) {
        paletteHistory.record(item.memoryKey)
        let history = paletteHistory
        let store = historyStore
        Task.detached { try? store.save(history) }
        switch item.command {
        case .aero(let action): Task { await perform(action) }
        case .chooseSetup(let id): Task { await chooseSetup(id) }
        case .undoLastChange: Task { await undoLastChange() }
        case .showShortcuts: Task { await showShortcuts() }
        case .openOverview: openOverviewFromPalette()
        case .openSettings: openSettings()
        case .openLogitechSettings: openSettings(tab: .logitech)
        case .openMacOSShortcuts: openSettings(tab: .macOS)
        case .restoreMacOSShortcuts: Task { await restoreMacOSShortcuts() }
        case .showTips: showTips()
        case .tidyUp(let desktop): Task { await tidyUp(desktop) }
        case .putWindowsBack: Task { await applyPendingWindowRestore() }
        }
    }

    // MARK: Overview

    func overviewHotkeyPressed() {
        applyOverview(overviewSession.hotkeyPressed(at: ProcessInfo.processInfo.systemUptime))
    }

    func overviewHotkeyReleased() {
        applyOverview(overviewSession.hotkeyReleased(at: ProcessInfo.processInfo.systemUptime))
    }

    func toggleOverviewFromMenu() {
        applyOverview(overviewSession.toggleFromMenu())
    }

    func openOverviewFromPalette() {
        applyOverview(overviewSession.openToggled())
    }

    func closeOverview() {
        guard overviewSession.isOpen || OverviewPanel.isOpen else { return }
        overviewSession.forceClose()
        OverviewPanel.hide()
    }

    private func applyOverview(_ effect: OverviewEffect) {
        switch effect {
        case .open:
            guard isReachable || snapshot != nil else {
                overviewSession.forceClose()
                showToast(status == .notResponding ? "AeroSpace isn't responding." : "AeroSpace isn't running.")
                return
            }
            PalettePanel.hide(animated: false)
            WelcomeWindow.close()
            if let snapshot { refreshDesktopLayouts(for: snapshot) }
            OverviewPanel.show(
                snapshot: snapshot ?? Snapshot(screens: []),
                layouts: desktopLayouts,
                persistentDesktopNames: persistentDesktopNames,
                desktopLabels: desktopLabels,
                activeSetupName: activeSetupOverviewLabel,
                focusedWindowId: focusedWindowId,
                focusedDesktopId: focusedDesktop,
                isReadOnly: isReadOnly,
                hotkeyText: overviewHotkeyText,
                shortcuts: shortcuts,
                showAccessibilityBanner: shouldShowAccessibilityBanner,
                onDragBegan: { [weak self] in self?.overviewSession.dragBegan() },
                onDragEnded: { [weak self] in
                    guard let self else { return }
                    self.applyOverview(self.overviewSession.dragEnded())
                },
                onFocusWindow: { [weak self] id in self?.overviewFocusWindow(id) },
                onFocusDesktop: { [weak self] desk in self?.overviewFocusDesktop(desk) },
                onDrop: { [weak self] id, hit in self?.dropWindowInOverview(id, on: hit) },
                onTidyUp: { [weak self] desk in self?.overviewTidyUp(desk) },
                onBackdropClick: { [weak self] in
                    guard let self else { return }
                    self.applyOverview(self.overviewSession.backdropClicked())
                },
                onAllowAccessibility: { [weak self] in self?.requestAccessibilityFromOverview() },
                onDismissAccessibility: { [weak self] in self?.dismissAccessibilityPrompt() },
                onAddDesktop: { [weak self] name, screen in
                    await self?.addDesktop(name: name, onScreen: screen)
                },
                onRemoveDesktop: { [weak self] id in
                    Task { await self?.removeEmptyDesktop(id) }
                },
                onRenameDesktop: { [weak self] oldName, newName in
                    await self?.renameDesktop(from: oldName, to: newName)
                },
                onSetDesktopLabel: { [weak self] id, label in
                    self?.setDesktopLabel(label, for: id)
                },
                onMoveDesktopToScreen: { [weak self] id, screen in
                    Task { await self?.moveDesktop(id, toScreen: screen) }
                },
                onReorderDesktop: { [weak self] id, index, screen in
                    Task { await self?.reorderDesktop(id, toIndex: index, onScreen: screen) }
                },
                onLayoutAction: { [weak self] action in
                    Task { await self?.runOverviewLayoutAction(action) }
                },
                onEditingChanged: { [weak self] editing in
                    self?.setOverviewEditingText(editing)
                },
                onUndo: { [weak self] in
                    Task { await self?.undoLastChange() }
                },
                onEscape: { [weak self] in
                    guard let self else { return }
                    self.applyOverview(self.overviewSession.escapePressed())
                }
            )
            // Refresh live data in case the popover was closed and live sync was sleeping.
            Task {
                await refresh()
                updateOverviewIfOpen()
            }
        case .close:
            OverviewPanel.hide()
        case .cancelDrag:
            _ = OverviewPanel.cancelDrag()
        case .cancelEditing:
            OverviewPanel.cancelEditing()
        case .none:
            break
        }
    }

    private func updateOverviewIfOpen() {
        guard OverviewPanel.isOpen, let snapshot else { return }
        OverviewPanel.update(
            snapshot: snapshot,
            layouts: desktopLayouts,
            persistentDesktopNames: persistentDesktopNames,
            desktopLabels: desktopLabels,
            activeSetupName: activeSetupOverviewLabel,
            focusedWindowId: focusedWindowId,
            isReadOnly: isReadOnly,
            shortcuts: shortcuts,
            showAccessibilityBanner: shouldShowAccessibilityBanner
        )
    }

    private func overviewFocusWindow(_ id: Int) {
        applyOverview(overviewSession.pickedTarget())
        Task { await perform(.focusWindow(id)) }
    }

    private func overviewFocusDesktop(_ desktop: String) {
        applyOverview(overviewSession.pickedTarget())
        Task { await perform(.focusWorkspace(desktop)) }
    }

    private func dropWindowInOverview(_ id: Int, on hit: OverviewDropHit) {
        guard let snapshot else { return }
        let actions = OverviewDropPlanner.actions(windowId: id, onto: hit, in: snapshot, layouts: desktopLayouts)
        guard !actions.isEmpty else { return }
        Task { await perform(actions) }
    }

    func refreshDesktopLayouts(for snap: Snapshot) {
        let trusted = WindowBoundsProvider.isAccessibilityTrusted
        if trusted != accessibilityTrusted { accessibilityTrusted = trusted }
        let bounds = WindowBoundsProvider.captureWindowBounds(for: snap)
        let displays = WindowBoundsProvider.captureDisplayBounds()
        let next = layoutCache.update(snapshot: snap, windowBounds: bounds, displayBounds: displays)
        if next != desktopLayouts { desktopLayouts = next }
    }

    func requestAccessibilityFromOverview() {
        if WindowBoundsProvider.isAccessibilityTrusted {
            accessibilityTrusted = true
            if let snapshot { refreshDesktopLayouts(for: snapshot) }
            updateOverviewIfOpen()
            return
        }
        // Overview covers every screen above normal windows, so the system prompt and System Settings
        // opened underneath it and "Allow…" looked like it did nothing. Close it first, then bring them up.
        closeOverview()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.accessibilityTrusted = WindowBoundsProvider.requestAccessibility()
        }
    }

    func dismissAccessibilityPrompt() {
        accessibilityPrompt.dismiss()
        updateOverviewIfOpen()
    }

    func setOverviewEditingText(_ editing: Bool) {
        overviewSession.setEditingText(editing)
    }

    var shouldShowAccessibilityBanner: Bool {
        accessibilityPrompt.shouldShowBanner(isTrusted: accessibilityTrusted)
    }

    /// Adds a new persistent desktop through the safe write path (backup, dry-run, reload, undo).
    /// When on a multi-screen setup and adding on a non-main screen, assigns it to that screen with `'main'` fallback.
    /// Returns a plain-English error string on failure, or nil on success.
    func addDesktop(name rawName: String, onScreen screen: Screen?) async -> String? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let switcher else { return "AeroSpace isn't ready yet." }
        let screensCount = snapshot?.screens.count ?? 0
        let displays = WindowBoundsProvider.captureDisplayBounds()
        let screenIsMain: Bool = {
            guard let screen else { return true }
            if let disp = displays.first(where: { $0.name == screen.name }) { return disp.isMain }
            return screen.id == 1
        }()
        let shouldPinScreen = screensCount > 1 && screen != nil && !screenIsMain
        let targetScreenName = screen?.name

        let result = await switcher.applyConfigEdit { base, managed in
            let nextBase: String
            switch DesktopConfig.add(name: name, to: base) {
            case .success(let b): nextBase = b
            case .failure(let err): return .failure(BaseEditError(err.message))
            }
            if shouldPinScreen, let monName = targetScreenName {
                if let managed {
                    let nextManaged = DesktopConfig.assignMonitor(
                        desktop: name, monitorName: monName, isMain: false, in: managed
                    )
                    return .success((nextBase, nextManaged))
                } else {
                    let pinnedBase = DesktopConfig.assignMonitor(
                        desktop: name, monitorName: monName, isMain: false, in: nextBase
                    )
                    return .success((pinnedBase, nil))
                }
            }
            return .success((nextBase, managed))
        }

        switch result {
        case .applied, .notConfirmed:
            showToast(result == .notConfirmed
                ? "Added Desktop \(name) (reload wasn't confirmed)"
                : "Added Desktop \(name)")
            await refreshAfterDesktopConfigEdit()
            return nil
        case .unchanged:
            return nil
        case .rejected(let why):
            return why
        case .readOnly(let v):
            return "Read-only for AeroSpace \(v)."
        case .notResponding:
            return "AeroSpace isn't responding."
        }
    }

    /// Removes an empty persistent desktop through the safe write path (backup, dry-run, reload, undo).
    func removeEmptyDesktop(_ id: String) async {
        guard let switcher else {
            showToast("AeroSpace isn't ready yet. Nothing was changed.")
            return
        }
        if let desktop = snapshot?.screens.lazy.flatMap(\.desktops).first(where: { $0.id == id }),
           !desktop.windows.isEmpty {
            showToast("Move windows off Desktop \(id) before removing it.")
            return
        }
        let result = await switcher.applyConfigEdit { base, managed in
            let nextBase: String
            switch DesktopConfig.remove(name: id, from: base) {
            case .success(let b): nextBase = DesktopConfig.removeMonitorAssignment(desktop: id, from: b)
            case .failure(let err): return .failure(BaseEditError(err.message))
            }
            let nextManaged = managed.map { DesktopConfig.removeMonitorAssignment(desktop: id, from: $0) }
            return .success((nextBase, nextManaged))
        }
        showToast(ToastCopy.baseEdit(result, saved: "Removed Desktop \(id)"))
        if result == .applied || result == .notConfirmed {
            await refreshAfterDesktopConfigEdit()
        }
    }

    /// Renames a desktop safely across persistent-workspaces, screen assignments, bindings, and simple app rules,
    /// then migrates any live windows sitting on the old desktop to the new name.
    func renameDesktop(from oldName: String, to rawNewName: String) async -> String? {
        let newName = rawNewName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard oldName != newName else { return nil }
        guard let switcher else { return "AeroSpace isn't ready yet." }

        let oldDesktop = snapshot?.screens.lazy.flatMap(\.desktops).first(where: { $0.id == oldName })
        let liveWindowIds = oldDesktop?.windows.map(\.id) ?? []
        let wasVisible = oldDesktop?.isVisible ?? false

        let result = await switcher.applyConfigEdit { base, managed in
            let nextBase: String
            switch DesktopConfig.rename(from: oldName, to: newName, in: base) {
            case .success(let r): nextBase = r.text
            case .failure(let err): return .failure(BaseEditError(err.message))
            }
            let nextManaged = managed.map { DesktopConfig.renameMonitorAssignment(from: oldName, to: newName, in: $0) }
            return .success((nextBase, nextManaged))
        }

        switch result {
        case .applied, .notConfirmed:
            let migratedLabels = desktopLabels.renamingDesktop(from: oldName, to: newName)
            if migratedLabels != desktopLabels {
                desktopLabels = migratedLabels
                let store = DesktopLabelStore(directory: Self.supportDir)
                Task.detached { try? store.save(migratedLabels) }
            }
            if !liveWindowIds.isEmpty {
                var actions = liveWindowIds.map { AeroAction.moveWindow($0, toWorkspace: newName) }
                if wasVisible { actions.append(.focusWorkspace(newName)) }
                await perform(actions)
            }
            showToast("Renamed Desktop \(oldName) to \(newName)")
            await refreshAfterDesktopConfigEdit()
            return nil
        case .unchanged:
            return nil
        case .rejected(let why):
            return why
        case .readOnly(let v):
            return "Read-only for AeroSpace \(v)."
        case .notResponding:
            return "AeroSpace isn't responding."
        }
    }

    /// Moves a whole desktop to another connected screen. When `[workspace-to-monitor-force-assignment]`
    /// pins that desktop, updates the assignment through the safe write path (so AeroSpace moves and
    /// remembers it, with Undo); otherwise runs `move-workspace-to-monitor` directly.
    func moveDesktop(_ id: String, toScreen target: Screen) async {
        let displays = WindowBoundsProvider.captureDisplayBounds()
        let isMain: Bool = {
            if let disp = displays.first(where: { $0.name == target.name }) { return disp.isMain }
            return target.id == 1
        }()
        let rawConfig = configURL.flatMap { try? String(contentsOf: $0.resolvingSymlinksInPath(), encoding: .utf8) } ?? ""
        let pinned = DesktopConfig.isForceAssigned(id, in: rawConfig)

        if pinned, let switcher {
            let result = await switcher.applyConfigEdit { base, managed in
                if let managed {
                    let nextManaged = DesktopConfig.assignMonitor(
                        desktop: id, monitorName: target.name, isMain: isMain, in: managed
                    )
                    return .success((base, nextManaged))
                } else {
                    let nextBase = DesktopConfig.assignMonitor(
                        desktop: id, monitorName: target.name, isMain: isMain, in: base
                    )
                    return .success((nextBase, nil))
                }
            }
            showToast(ToastCopy.baseEdit(result, saved: "Moved Desktop \(id) to \(target.name)"))
            if result == .applied || result == .notConfirmed {
                await refreshAfterDesktopConfigEdit()
            }
        } else {
            let ok = await perform(.moveWorkspaceToMonitor(workspace: id, monitor: String(target.id)))
            if ok {
                showToast("Moved Desktop \(id) to \(target.name)")
                if OverviewPanel.isOpen { await refresh() }
            }
        }
    }

    /// Reorders the desktops of one screen: `id` ends up at `index` among that screen's regular
    /// desktops. Slot names stay put; windows, Hangar labels and simple app rules travel with the
    /// content. Windows go first, so labels and config are never permuted over windows that stayed.
    func reorderDesktop(_ id: String, toIndex index: Int, onScreen screen: Screen) async {
        guard !isReorderingDesktops else { return }
        guard !isReadOnly else {
            showToast("Read-only: this AeroSpace version is newer than the app knows.")
            return
        }
        guard !health.isHung, let switcher else {
            showToast("AeroSpace isn't ready. Nothing was changed.")
            return
        }
        // Plan from the live screen, not the one the card was drawn with.
        let desktops = snapshot?.screens.first(where: { $0.id == screen.id })?.desktops ?? screen.desktops
        guard let plan = DesktopReorder.plan(desktops: desktops, moving: id, toIndex: index), !plan.isEmpty else { return }
        isReorderingDesktops = true
        defer { isReorderingDesktops = false }
        let summary = "Moved \(desktopLabels.desktopTitle(for: id)) to position \(index + 1)"
        let home = Dictionary(
            desktops.flatMap { d in d.windows.map { ($0.id, d.id) } }, uniquingKeysWith: { first, _ in first }
        )

        // 1. Windows. On any failure, put back the ones already moved and stop.
        var moved: [Int] = []
        func putWindowsBack() async {
            for windowId in moved.reversed() {
                if let from = home[windowId] { try? await client.perform(.moveWindow(windowId, toWorkspace: from)) }
            }
        }
        for action in plan.actions {
            guard case .moveWindow(let windowId, _) = action else { continue }
            do {
                try await client.perform(action)
                moved.append(windowId)
            } catch {
                DiagLog.shared.log("reorder", "window #\(windowId) didn't move (\(error)); putting \(moved.count) back")
                await putWindowsBack()
                showToast("Couldn't move every window, so the desktops were left as they were.")
                invalidate()
                await refresh()
                return
            }
        }

        // 2. Simple app rules, in one config edit through the safe write path.
        let mapping = plan.mapping
        let result = await switcher.applyConfigEdit { base, managed in
            .success((DesktopConfig.remapAppRuleTargets(mapping, in: base).text, managed))
        }
        switch result {
        case .applied, .notConfirmed, .unchanged:
            break
        case .rejected, .readOnly, .notResponding:
            await putWindowsBack()
            showToast(ToastCopy.baseEdit(result, saved: summary))
            invalidate()
            await refresh()
            return
        }
        let configEdited = result != .unchanged

        // 3. Labels.
        let permuted = desktopLabels.permuting(mapping)
        if permuted != desktopLabels {
            desktopLabels = permuted
            let store = DesktopLabelStore(directory: Self.supportDir)
            Task.detached { try? store.save(permuted) }
        }

        // 4. Keep showing the content that was visible.
        if case .focusWorkspace = plan.actions.last, let focus = plan.actions.last {
            try? await client.perform(focus)
        }

        DiagLog.shared.log("reorder", "\(mapping.count) desktops on screen \(screen.id), \(moved.count) windows, config \(result)")
        if configEdited {
            await refreshAfterDesktopConfigEdit()
        } else {
            invalidate()
            await refresh()
        }
        lastDesktopReorderUndo = (plan.inverseMapping, screen.id, configEdited, summary)
        refreshUndoTooltip()
        let text = result == .notConfirmed ? ToastCopy.baseEdit(result, saved: summary) : summary
        showToast(text, action: (title: "Undo", run: { [weak self] in
            Task { await self?.undoLastChange() }
        }))
        if PalettePanel.isOpen { PalettePanel.update(items: paletteItems()) }
    }

    /// Undo of a desktop reorder: the config backup first (when the reorder wrote one), then labels
    /// and windows with the inverse mapping, read from the live desktops.
    private func undoDesktopReorder(_ reorder: (inverse: [String: String], screenId: Int, configEdited: Bool, summary: String)) async {
        guard !isReadOnly, !health.isHung else {
            showToast("AeroSpace isn't ready. Nothing was changed.")
            return
        }
        if reorder.configEdited {
            guard let switcher else { return }
            let result = await switcher.undo()
            guard result == .write(.applied) || result == .write(.appliedNotConfirmed) else {
                showToast(ToastCopy.undo(result))
                return
            }
            if result == .write(.applied) { activeSetupName = nil } // same as a plain undo: the file no longer matches the chosen setup
        }
        await refresh()
        let desktops = snapshot?.screens.first(where: { $0.id == reorder.screenId })?.desktops ?? []
        for action in DesktopReorder.actions(for: reorder.inverse, in: desktops) {
            try? await client.perform(action)
        }
        let permuted = desktopLabels.permuting(reorder.inverse)
        if permuted != desktopLabels {
            desktopLabels = permuted
            let store = DesktopLabelStore(directory: Self.supportDir)
            Task.detached { try? store.save(permuted) }
        }
        await refreshAfterDesktopConfigEdit() // also clears the reorder undo
        showToast("Undid: \(reorder.summary)")
    }

    func runOverviewLayoutAction(_ action: AeroAction) async {
        _ = await perform(action)
        if OverviewPanel.isOpen { await refresh() }
    }

    private func refreshAfterDesktopConfigEdit() async {
        lastUndoIsWindowRestore = false
        await reloadSetups()
        await reloadShortcuts()
        refreshUndoTooltip()
        configProblem = await switcher?.configProblem()
        if SettingsWindow.isOpen { await refreshSettingsData() }
        await refresh()
        invalidate()
    }

    private func overviewTidyUp(_ desktop: String) {
        Task {
            await tidyUp(desktop)
            if OverviewPanel.isOpen { await refresh() }
        }
    }

    func chooseSetup(_ id: UUID) async {
        guard let switcher else { return }
        let previousId = activeSetupId
        if let prevId = previousId, prevId != id {
            captureActiveSetupWindowSnapshot(reason: "before-manual-switch", allowMismatchWithCurrentDisplays: true)
            pendingWindowRestore = nil
        }
        let notice = await switcher.choose(id)
        await show(notice)
        if case .switched(let name) = notice, id != previousId {
            await evaluateWindowRestoreForReturningSetup(setupId: id, setupName: name)
        }
    }

    func saveCurrentScreensAsNew(name: String, fingerprint: ScreenFingerprint? = nil) async {
        guard let switcher else { return }
        await show(await switcher.saveAsNew(name: name, fingerprint: fingerprint ?? DisplayWatcher.currentFingerprint()))
        captureActiveSetupWindowSnapshot(reason: "new-setup")
    }

    func undoLastChange() async {
        if let reorder = lastDesktopReorderUndo {
            await undoDesktopReorder(reorder)
            return
        }
        if lastUndoIsWindowRestore, lastWindowRestoreUndo != nil {
            await undoLastWindowRestore()
            return
        }
        guard let switcher else { return }
        let result = await switcher.undo()
        showToast(ToastCopy.undo(result))
        await reloadSetups()
        if result == .write(.applied) { activeSetupName = nil } // the file no longer matches the setup we chose
        await reloadShortcuts()
        configProblem = await switcher.configProblem()
        if SettingsWindow.isOpen { await refreshSettingsData() }
        invalidate()
    }

    // MARK: Settings (Shortcuts & App Rules)

    var canSaveSettings: Bool {
        !isReadOnly && isReachable && settingsLoadError == nil && switcher != nil
    }

    var activeAppHotkeys: [(surface: String, spec: HotkeySpec)] {
        AppHotkeyAction.allCases.compactMap { action in
            guard let spec = hotkeys.current(for: action) else { return nil }
            return (action.title, spec)
        }
    }

    var availableDesktops: [String] {
        var set = PersistentWorkspaces.parse(configText: settingsBaseText)
        if let snapshot {
            for d in snapshot.screens.flatMap(\.desktops) where !d.isStray { set.insert(d.id) }
        }
        if set.isEmpty { set = ["1", "2", "3", "4", "5", "6"] }
        return set.sorted { $0.compare($1, options: .numeric) == .orderedAscending }
    }

    var appNameMap: [String: String] {
        var out: [String: String] = [:]
        for app in runningApps { out[app.bundleId] = app.name }
        for rule in appRuleEntries {
            let bid: String? = switch rule {
            case .managed(let r): r.bundleId
            case .custom(let r): r.bundleId
            }
            if let bid, out[bid] == nil { out[bid] = displayName(forBundleId: bid) }
        }
        return out
    }

    func displayName(forBundleId bundleId: String) -> String {
        if let hit = runningApps.first(where: { $0.bundleId == bundleId }), !hit.name.isEmpty { return hit.name }
        if let win = snapshot?.screens.lazy.flatMap(\.desktops).flatMap(\.windows)
            .first(where: { $0.bundleId == bundleId }), !win.appName.isEmpty {
            return win.appName
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            let name = FileManager.default.displayName(atPath: url.path)
            return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        }
        return bundleId
    }

    func openSettings(tab: SettingsTab = .shortcuts) {
        SettingsWindow.show(model: self, tab: tab)
    }

    func refreshSettingsData() async {
        refreshLogiOptionsStatus()
        if configURL == nil || switcher == nil { await refresh() }
        if let url = configURL {
            do {
                let text = try String(contentsOf: url.resolvingSymlinksInPath(), encoding: .utf8)
                let doc = try ConfigDocument.parse(text)
                settingsBaseText = doc.base
                shortcutBindings = ShortcutConfig.parse(baseText: doc.base)
                appRuleEntries = AppRulesConfig.parse(baseText: doc.base)
                settingsLoadError = nil
            } catch ConfigDocument.ParseError.oddMarkers {
                settingsLoadError = "The managed block in your config is damaged. Fix or remove its markers before editing settings."
            } catch {
                settingsLoadError = "Couldn’t read the AeroSpace config file."
            }
        } else {
            settingsLoadError = isReachable ? "Couldn’t find the AeroSpace config path." : nil
        }

        let cliApps = (try? await client.apps()) ?? []
        let workspaceApps: [RunningApp] = NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let bid = app.bundleIdentifier, !bid.isEmpty else { return nil }
            return RunningApp(bundleId: bid, name: app.localizedName ?? "")
        }
        let windowApps: [RunningApp] = (snapshot?.screens.flatMap(\.desktops).flatMap(\.windows) ?? []).compactMap { w in
            guard let bid = w.bundleId, !bid.isEmpty else { return nil }
            return RunningApp(bundleId: bid, name: w.appName)
        }
        runningApps = RunningApp.merged([cliApps, workspaceApps, windowApps])
        refreshMacOSShortcuts()
    }

    // MARK: macOS desktop (Spaces) shortcuts takeover & restore

    private var macOSConfigEditor: SetupSwitcherBaseConfigEditor? {
        guard let switcher, let url = configURL else { return nil }
        return SetupSwitcherBaseConfigEditor(switcher: switcher, configURL: url)
    }

    private func currentMacOSBindingContext() -> (bindings: [ShortcutBinding], workspaces: Set<String>) {
        let liveBase: String
        let liveManaged: String?
        if let url = configURL,
           let raw = try? String(contentsOf: url.resolvingSymlinksInPath(), encoding: .utf8),
           let doc = try? ConfigDocument.parse(raw) {
            liveBase = doc.base
            liveManaged = doc.managed
        } else {
            liveBase = settingsBaseText
            liveManaged = nil
        }
        let bindings = liveBase.isEmpty ? shortcutBindings : ShortcutConfig.parse(baseText: liveBase)
        let liveNames = snapshot?.screens.flatMap(\.desktops).map(\.id) ?? []
        let workspaces = MacOSHandoverPlanner.knownWorkspaces(
            baseText: liveBase,
            managedText: liveManaged,
            liveWorkspaceNames: liveNames
        )
        return (bindings, workspaces)
    }

    func refreshMacOSShortcuts() {
        do {
            let ctx = currentMacOSBindingContext()
            let report: MacOSShortcutsReport
            if !liveBindingsByMode.isEmpty {
                report = try macOSShortcutsManager.detect(
                    aeroSpaceModes: liveBindingsByMode,
                    appHotkeys: activeAppHotkeys
                )
            } else {
                report = try macOSShortcutsManager.detect(
                    shortcutBindings: ctx.bindings,
                    appHotkeys: activeAppHotkeys
                )
            }
            macOSShortcutsReport = report
            macOSShortcutsBackup = macOSShortcutsManager.loadActiveBackup()
            macOSShortcutsRestorePreview = try macOSShortcutsManager.planRestore(liveBindings: ctx.bindings)
            macOSShortcutsMissingBindingsPlan = macOSShortcutsManager.planMissingAeroSpaceBindings(
                existingBindings: ctx.bindings,
                knownWorkspaces: ctx.workspaces
            )
            macOSShortcutsError = nil
        } catch {
            macOSShortcutsError = "Couldn’t read macOS shortcut preferences."
        }
    }

    func planMacOSShortcutsTakeover(
        includeConfusingSpaces: Bool,
        includeMissionControl: Bool = false
    ) -> MacOSShortcutsTakeoverPlan {
        guard let report = macOSShortcutsReport else { return MacOSShortcutsTakeoverPlan(changes: []) }
        let ctx = currentMacOSBindingContext()
        return macOSShortcutsManager.planTakeover(
            report: report,
            includeConfusingSpaces: includeConfusingSpaces,
            includeMissionControl: includeMissionControl,
            existingBindings: ctx.bindings,
            knownWorkspaces: ctx.workspaces
        )
    }

    func applyMacOSShortcutsTakeover(
        includeConfusingSpaces: Bool,
        includeMissionControl: Bool = false
    ) async {
        if switcher == nil || configURL == nil { await refresh() }
        refreshMacOSShortcuts()
        let plan = planMacOSShortcutsTakeover(
            includeConfusingSpaces: includeConfusingSpaces,
            includeMissionControl: includeMissionControl
        )
        guard !plan.isEmpty else {
            showToast("No macOS shortcuts need changing.")
            return
        }
        do {
            let result = try await macOSShortcutsManager.applyTakeover(
                plan: plan,
                configEditor: macOSConfigEditor
            )
            if result.aeroSpaceEditResult != nil {
                await reloadShortcuts()
                await refreshSettingsData()
                refreshUndoTooltip()
                configProblem = await switcher?.configProblem()
                invalidate()
            }
            let n = result.applied.count
            let b = result.addedBindings.count
            let macPart = n > 0 ? "Disabled \(n) macOS \(n == 1 ? "shortcut" : "shortcuts")" : nil
            let aeroPart: String? = b > 0
                ? "added \(b) AeroSpace \(b == 1 ? "binding" : "bindings") (\(result.addedBindings.map(\.keyDisplay).joined(separator: ", ")))"
                : nil
            let summary = [macPart, aeroPart].compactMap { $0 }.joined(separator: " and ")

            switch result.activation {
            case .activated:
                macOSShortcutsNeedsLogout = false
                if result.aeroSpaceEditResult == .notConfirmed {
                    macOSShortcutsStatusNote = "\(summary). AeroSpace didn’t confirm the reload — reload its config to be sure."
                } else {
                    macOSShortcutsStatusNote = "\(summary) and reloaded live. Backup saved for one-click restore."
                }
                showToast(summary)
            case .needsLogout(let reason):
                macOSShortcutsNeedsLogout = true
                macOSShortcutsStatusNote = "\(summary). Log out and back in for macOS to finish applying (\(reason))."
                showToast("\(summary) — log out and back in to apply")
            }
            macOSShortcutsError = nil
        } catch MacOSShortcutsError.aeroSpaceEditFailed(let reason) {
            macOSShortcutsError = "Couldn’t update AeroSpace bindings: \(reason)"
            showToast("Couldn’t update AeroSpace bindings.")
        } catch {
            macOSShortcutsError = "Couldn’t update macOS shortcuts: \(error.localizedDescription)"
            showToast("Couldn’t update macOS shortcuts.")
        }
        refreshMacOSShortcuts()
    }

    func addMissingMacOSAeroSpaceBindings() async {
        if switcher == nil || configURL == nil { await refresh() }
        refreshMacOSShortcuts()
        guard let plan = macOSShortcutsMissingBindingsPlan, !plan.isEmpty else {
            showToast("All AeroSpace bindings are already in place.")
            return
        }
        guard let editor = macOSConfigEditor else {
            macOSShortcutsError = "AeroSpace isn’t ready to edit your config. Start AeroSpace and try again."
            showToast("AeroSpace isn’t ready yet.")
            return
        }
        do {
            let result = try await macOSShortcutsManager.addMissingAeroSpaceBindings(plan: plan, configEditor: editor)
            await reloadShortcuts()
            await refreshSettingsData()
            refreshUndoTooltip()
            configProblem = await switcher?.configProblem()
            invalidate()

            let b = result.addedBindings.count
            let keys = result.addedBindings.map(\.keyDisplay).joined(separator: ", ")
            let note = result.aeroSpaceEditResult == .notConfirmed
                ? "Added \(b) AeroSpace \(b == 1 ? "binding" : "bindings") (\(keys)), but AeroSpace didn’t confirm the reload."
                : "Added \(b) AeroSpace \(b == 1 ? "binding" : "bindings") (\(keys)) and updated your backup for one-click restore."
            macOSShortcutsNeedsLogout = false
            macOSShortcutsStatusNote = note
            macOSShortcutsError = nil
            showToast("Added \(b) AeroSpace \(b == 1 ? "binding" : "bindings") (\(keys))")
        } catch MacOSShortcutsError.aeroSpaceEditFailed(let reason) {
            macOSShortcutsError = "Couldn’t add AeroSpace bindings: \(reason)"
            showToast("Couldn’t add AeroSpace bindings.")
        } catch {
            macOSShortcutsError = "Couldn’t add AeroSpace bindings: \(error.localizedDescription)"
            showToast("Couldn’t add AeroSpace bindings.")
        }
        refreshMacOSShortcuts()
    }

    func restoreMacOSShortcuts() async {
        if switcher == nil || configURL == nil { await refresh() }
        do {
            let result = try await macOSShortcutsManager.restore(configEditor: macOSConfigEditor)
            guard result.hadBackup else {
                macOSShortcutsStatusNote = "No saved macOS shortcuts backup to restore."
                showToast("No saved macOS shortcuts backup to restore.")
                refreshMacOSShortcuts()
                return
            }
            if result.aeroSpaceEditResult != nil {
                await reloadShortcuts()
                await refreshSettingsData()
                refreshUndoTooltip()
                configProblem = await switcher?.configProblem()
                invalidate()
            }

            let restoredCount = result.restored.count
            let skippedMacCount = result.skippedHandEdited.count
            let removedCount = result.removedBindings.count
            let skippedBindCount = result.skippedHandEditedBindings.count
            let needsLogout = result.activation?.needsLogout == true
            macOSShortcutsNeedsLogout = needsLogout

            var parts: [String] = []
            if restoredCount > 0 {
                parts.append("Restored \(restoredCount) macOS \(restoredCount == 1 ? "shortcut" : "shortcuts")")
            }
            if removedCount > 0 {
                parts.append("removed \(removedCount) AeroSpace \(removedCount == 1 ? "binding" : "bindings")")
            }
            if parts.isEmpty {
                parts.append("Nothing was overwritten")
            }
            if skippedMacCount > 0 {
                let names = result.skippedHandEdited.map(\.name).joined(separator: ", ")
                parts.append("kept \(skippedMacCount) macOS \(skippedMacCount == 1 ? "key" : "keys") changed by hand (\(names))")
            }
            if skippedBindCount > 0 {
                let keys = result.skippedHandEditedBindings.map(\.keyDisplay).joined(separator: ", ")
                parts.append("kept \(skippedBindCount) AeroSpace \(skippedBindCount == 1 ? "binding" : "bindings") changed since (\(keys))")
            }
            if needsLogout {
                parts.append("log out and back in to finish applying")
            }
            let message = parts.joined(separator: " · ") + "."
            macOSShortcutsStatusNote = message
            macOSShortcutsError = nil
            showToast(message)
        } catch MacOSShortcutsError.aeroSpaceEditFailed(let reason) {
            macOSShortcutsError = "Couldn’t remove AeroSpace bindings: \(reason)"
            showToast("Couldn’t restore macOS shortcuts.")
        } catch {
            macOSShortcutsError = "Couldn’t restore macOS shortcuts: \(error.localizedDescription)"
            showToast("Couldn’t restore macOS shortcuts.")
        }
        refreshMacOSShortcuts()
    }

    func openDesktopAndDockSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Overflow auto-balance (visible tiled windows spilling off-screen)

    private func scheduleOverflowCheck(delayMs: Int = 350) {
        guard autoBalanceOverflow else { return }
        overflowCheckTask?.cancel()
        overflowCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, let self else { return }
            await self.fetchAndBalanceOverflowingDesktops()
        }
    }

    private func fetchAndBalanceOverflowingDesktops() async {
        guard autoBalanceOverflow, !isReadOnly, !health.isHung, isReachable else { return }
        do {
            async let monitors = client.monitors()
            async let workspaces = client.workspaces()
            async let windows = client.windows()
            let (m, w, win) = try await (monitors, workspaces, windows)
            let snap = Snapshot.build(monitors: m, workspaces: w, windows: win, persistent: Set(persistentDesktopNames))
            if snap != snapshot { snapshot = snap }
            await balanceOverflowingDesktops(in: snap)
        } catch {
            // Best-effort check; never disturb the user on transient CLI errors.
        }
    }

    private func balanceOverflowingDesktops(in snap: Snapshot) async {
        guard autoBalanceOverflow, !isReadOnly, !health.isHung, isReachable else { return }
        let bounds = WindowBoundsProvider.captureWindowBounds(for: snap)
        let displays = WindowBoundsProvider.captureDisplayBounds()
        let triggers = overflowBalancer.check(
            snapshot: snap,
            windowBounds: bounds,
            displayBounds: displays,
            enabled: autoBalanceOverflow
        )
        guard !triggers.isEmpty else { return }
        for trigger in triggers {
            DiagLog.shared.log("layout", trigger.logMessage)
            _ = try? await client.perform(.balanceSizes(workspace: trigger.desktopId))
        }
    }

    func saveShortcutEdits(_ edits: [ShortcutEdit]) async -> BaseEditResult {
        guard let switcher else {
            showToast("AeroSpace isn’t ready yet. Nothing was changed.")
            return .rejected("AeroSpace isn’t ready yet.")
        }
        let result = await switcher.applyBaseEdit { base in
            ShortcutConfig.applying(edits, to: base).mapError { BaseEditError($0.message) }
        }
        showToast(ToastCopy.baseEdit(result, saved: "Saved shortcuts"))
        if result == .applied || result == .notConfirmed {
            lastUndoIsWindowRestore = false
            await reloadShortcuts()
            await refreshSettingsData()
            refreshUndoTooltip()
            configProblem = await switcher.configProblem()
            invalidate()
        }
        return result
    }

    func saveAppRuleEdits(_ edits: [AppRuleEdit]) async -> BaseEditResult {
        guard let switcher else {
            showToast("AeroSpace isn’t ready yet. Nothing was changed.")
            return .rejected("AeroSpace isn’t ready yet.")
        }
        let result = await switcher.applyBaseEdit { base in
            AppRulesConfig.applying(edits, to: base).mapError { BaseEditError($0.message) }
        }
        showToast(ToastCopy.baseEdit(result, saved: "Saved app rules"))
        if result == .applied || result == .notConfirmed {
            lastUndoIsWindowRestore = false
            await refreshSettingsData()
            refreshUndoTooltip()
            configProblem = await switcher.configProblem()
            invalidate()
        }
        return result
    }

    /// Notice → quiet toast (with «Save as new setup» when the screens are new) plus one
    /// deduplicated macOS user notification when an automatic display-change switch is refused.
    func show(_ notice: SwitchNotice, automatic: Bool = false) async {
        let problem = await switcher?.configProblem()
        if problem != configProblem { configProblem = problem }

        switch switchRefusalTracker.evaluate(notice: notice, problem: problem, automatic: automatic) {
        case .post(let alert):
            SwitchRefusalNotificationCenter.post(alert)
        case .clear:
            SwitchRefusalNotificationCenter.clear()
        case .ignore:
            break
        }

        if let copy = ToastCopy.make(for: notice) {
            if let fp = copy.saveFingerprint {
                showToast(copy.text, action: (title: "Save as new setup", run: { [weak self] in
                    Task { await self?.saveCurrentScreensAsNew(name: suggestedName(for: fp), fingerprint: fp) }
                }))
            } else if case .rejected = notice, case .baseTables = problem {
                showToast(copy.text, action: (title: "Move into setup", run: { [weak self] in
                    Task { await self?.moveBaseTablesIntoSetup() }
                }))
            } else {
                showToast(copy.text)
            }
        }
        // A quiet settle (nothing changed) costs nothing: no re-reads, no CLI calls.
        if notice == .none { return }
        if notice.changedConfig {
            lastUndoIsWindowRestore = false
            refreshUndoTooltip()
        }
        await reloadSetups()
        if notice.changedConfig { await reloadShortcuts() }
        invalidate()
    }

    /// «Move them into this setup»: the user asked for it, so the tables above the block go into the setup.
    func moveBaseTablesIntoSetup() async {
        guard let switcher else { return }
        await show(await switcher.moveBaseTablesIntoSetup())
    }

    /// Where the layout buttons that act on a whole desktop point: the focused window's, else the focused one.
    var focusedDesktop: String? {
        if let id = focusedWindowId,
           let d = snapshot?.screens.flatMap(\.desktops).first(where: { $0.windows.contains { $0.id == id } }) {
            return d.id
        }
        return focusedWorkspace
    }

    /// A chip dragged onto a desktop card or a screen's empty area.
    func dropWindow(_ id: Int, on hit: DropHit) {
        guard let snapshot else { return }
        let action: AeroAction?
        switch hit {
        case .desktop(let d): action = DropPlanner.action(payload: String(id), onDesktop: d, in: snapshot)
        case .screen(let s): action = DropPlanner.action(payload: String(id), onScreen: s, in: snapshot)
        }
        if let action { Task { await perform(action) } }
    }

    @discardableResult
    func perform(_ action: AeroAction) async -> Bool {
        if isReadOnly {
            showToast("Read-only: this AeroSpace version is newer than the app knows.")
            return false
        }
        if health.isHung {
            DiagLog.shared.log("action", "not tried, AeroSpace isn't responding: \(action.args.joined(separator: " "))")
            showToast("AeroSpace isn't responding. Nothing was changed.")
            return false
        }
        var succeeded = false
        do {
            try await client.perform(action)
            succeeded = true
        } catch ActionError.windowGone {
            showToast("That window is gone")
        } catch let error as CLIError {
            showToast(Self.plain(error))
        } catch {
            showToast("Couldn't do that.")
        }
        invalidate()
        return succeeded
    }

    /// Runs a sequence of actions (such as moving a window across desktops then joining it),
    /// stopping at the first failure so we never chain onto a missing window or spam toasts.
    func perform(_ actions: [AeroAction]) async {
        for action in actions {
            if !(await perform(action)) { break }
        }
        if OverviewPanel.isOpen { await refresh() }
    }

    /// «Tidy up»: moves a stray desktop's windows to a regular desktop on the same screen.
    func tidyUp(_ desktopId: String) async {
        guard let snapshot else { return }
        let actions = TidyUp.actions(for: desktopId, in: snapshot)
        await perform(actions)
    }

    func showToast(_ text: String, action: (title: String, run: () -> Void)? = nil) {
        ToastPanel.show(text, action: action)
    }

    func checkForUpdates() {
        if !updater.checkForUpdates(), let note = updater.statusNote {
            showToast(note)
        }
    }

    static func plain(_ error: CLIError) -> String {
        switch error {
        case .notInstalled: return "AeroSpace isn't installed."
        case .notRunning: return "AeroSpace isn't running."
        case .timedOut: return "AeroSpace didn't answer."
        case .failed(let r):
            let line = r.stderr.split(separator: "\n").first.map(String.init) ?? ""
            return line.isEmpty ? "Couldn't do that." : "Couldn't do that: \(line)"
        }
    }
}
