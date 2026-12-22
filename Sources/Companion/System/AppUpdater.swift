import AppKit
import CompanionCore
import Foundation
import Observation
import Sparkle

/// Isolated Sparkle 2 update controller for Hangar.
///
/// Local dev builds (`scripts/bundle.sh`) do not embed `Sparkle.framework` (it is weak-linked),
/// and bundles without a configured `SUPublicEDKey` never start Sparkle or touch the network.
@MainActor @Observable
final class AppUpdater {
    var mode: UpdateMode
    var canCheckForUpdates = false
    var lastCheckDate: Date?

    let bundleInfo: UpdateBundleInfo
    let evaluation: UpdateConfigEvaluation

    // Stored as AnyObject so dev builds without embedded Sparkle.framework never trigger
    // Sparkle class metadata resolution when `AppUpdater` is instantiated.
    @ObservationIgnored private var controllerBox: AnyObject?
    @ObservationIgnored private var delegateBox: AnyObject?
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?
    @ObservationIgnored private var started = false

    init(bundle: Bundle = .main) {
        let info = UpdateBundleInfo.fromBundle(bundle)
        self.bundleInfo = info
        self.evaluation = UpdateConfigEvaluator.evaluate(info)
        self.mode = UpdateMode.fromStored(UserDefaults.standard.string(forKey: UpdateMode.defaultsKey))
    }

    var versionSummary: String {
        let short = bundleInfo.shortVersion ?? "dev"
        if let build = bundleInfo.buildVersion, !build.isEmpty {
            return "\(short) (\(build))"
        }
        return short
    }

    var statusNote: String? {
        evaluation.disabledReason
    }

    func start() {
        guard !started else { return }
        started = true

        guard evaluation.canEnableUpdater else {
            DiagLog.shared.log("updates", "inactive: \(evaluation.disabledReason ?? "not configured")")
            return
        }
        guard NSClassFromString("SPUStandardUpdaterController") != nil else {
            DiagLog.shared.log("updates", "inactive: Sparkle.framework not loaded")
            return
        }

        let feedURL = evaluation.feedURL ?? AppInfo.updateFeedURL
        let delegate = SparkleDelegateBridge(feedURL: feedURL) { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshLastCheckDate()
            }
        }
        let controller = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: delegate,
            userDriverDelegate: nil
        )
        applyMode(mode, to: controller.updater)

        canCheckObservation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            Task { @MainActor [weak self] in
                self?.canCheckForUpdates = updater.canCheckForUpdates
                self?.lastCheckDate = updater.lastUpdateCheckDate
            }
        }

        delegateBox = delegate
        controllerBox = controller
        controller.startUpdater()
        lastCheckDate = controller.updater.lastUpdateCheckDate
        DiagLog.shared.log("updates", "started mode=\(mode.rawValue) feed=\(feedURL)")
    }

    func setMode(_ newMode: UpdateMode) {
        mode = newMode
        UserDefaults.standard.set(newMode.rawValue, forKey: UpdateMode.defaultsKey)
        if let controller = controllerBox as? SPUStandardUpdaterController {
            applyMode(newMode, to: controller.updater)
        }
        DiagLog.shared.log("updates", "mode -> \(newMode.rawValue)")
    }

    /// Triggers an interactive Sparkle update check. Returns `false` if updates are disabled in this build.
    @discardableResult
    func checkForUpdates() -> Bool {
        guard let controller = controllerBox as? SPUStandardUpdaterController,
              controller.updater.canCheckForUpdates
        else {
            return false
        }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
        DiagLog.shared.log("updates", "manual check requested")
        return true
    }

    private func applyMode(_ mode: UpdateMode, to updater: SPUUpdater) {
        updater.automaticallyChecksForUpdates = mode.automaticallyChecksForUpdates
        updater.automaticallyDownloadsUpdates = mode.automaticallyDownloadsUpdates
        updater.updateCheckInterval = UpdateMode.dailyCheckInterval
    }

    private func refreshLastCheckDate() {
        if let controller = controllerBox as? SPUStandardUpdaterController {
            lastCheckDate = controller.updater.lastUpdateCheckDate
        }
    }
}

private final class SparkleDelegateBridge: NSObject, SPUUpdaterDelegate {
    private let feedURL: String
    private let onCycleFinished: @Sendable () -> Void

    init(feedURL: String, onCycleFinished: @escaping @Sendable () -> Void) {
        self.feedURL = feedURL
        self.onCycleFinished = onCycleFinished
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        feedURL
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        DiagLog.shared.log("updates", "found update \(item.displayVersionString) (\(item.versionString))")
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        DiagLog.shared.log("updates", "up to date")
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        if let error {
            DiagLog.shared.log("updates", "check finished with error: \(error.localizedDescription)")
        }
        onCycleFinished()
    }
}
