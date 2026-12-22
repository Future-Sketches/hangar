import Foundation

/// Read-only detection of whether AeroSpace (CLI and/or app bundle) is installed on this Mac.
public enum AeroSpaceInstallation {
    public static let brewInstallCommand = "brew install --cask nikitabobko/tap/aerospace"
    public static let gitHubURLString = "https://github.com/nikitabobko/AeroSpace"
    public static let appBundleId = "bobko.aerospace"
    public static let standardAppPath = "/Applications/AeroSpace.app"
    public static let knownCLIPaths = [
        "/opt/homebrew/bin/aerospace",
        "/usr/local/bin/aerospace",
        "/Applications/AeroSpace.app/Contents/MacOS/aerospace",
    ]

    public struct Probe: Equatable, Sendable {
        public let cliPath: String?
        public let appPath: String?

        public init(cliPath: String?, appPath: String?) {
            self.cliPath = cliPath
            self.appPath = appPath
        }

        /// True when either the `aerospace` CLI or `AeroSpace.app` is present at a known path.
        public var isInstalled: Bool {
            cliPath != nil || appPath != nil
        }
    }

    public static func detect(
        pathEnv: String,
        isExecutable: (String) -> Bool,
        appExists: (String) -> Bool,
        bundleAppPath: (String) -> String? = { _ in nil }
    ) -> Probe {
        var foundCLI: String?
        for rawDir in pathEnv.split(separator: ":") where !rawDir.isEmpty {
            let dir = String(rawDir)
            let candidate = dir.hasSuffix("/") ? "\(dir)aerospace" : "\(dir)/aerospace"
            if isExecutable(candidate) {
                foundCLI = candidate
                break
            }
        }
        if foundCLI == nil {
            for path in knownCLIPaths where isExecutable(path) {
                foundCLI = path
                break
            }
        }

        var foundApp: String?
        if appExists(standardAppPath) {
            foundApp = standardAppPath
        } else if let fromBundle = bundleAppPath(appBundleId), !fromBundle.isEmpty, appExists(fromBundle) {
            foundApp = fromBundle
        }

        return Probe(cliPath: foundCLI, appPath: foundApp)
    }

    public static func detectLive(bundleAppPath: (String) -> String? = { _ in nil }) -> Probe {
        let fm = FileManager.default
        return detect(
            pathEnv: ProcessInfo.processInfo.environment["PATH"] ?? "",
            isExecutable: { fm.isExecutableFile(atPath: $0) },
            appExists: { fm.fileExists(atPath: $0) },
            bundleAppPath: bundleAppPath
        )
    }
}

/// Pure health-state derivation shared by the menu bar, Welcome tour, and `--selftest`.
public enum AeroSpaceHealth {
    /// Resolves the current `AppStatus` from installation presence, hang state, and CLI probe errors/version.
    public static func evaluate(
        installation: AeroSpaceInstallation.Probe?,
        isHung: Bool,
        version: SemVer? = nil,
        error: Error? = nil
    ) -> AppStatus {
        if isHung { return .notResponding }
        if let error {
            if let cliError = error as? CLIError {
                switch cliError {
                case .timedOut:
                    return .notResponding
                case .notRunning:
                    return .notRunning
                case .notInstalled:
                    return (installation?.isInstalled == true) ? .notRunning : .notInstalled
                case .failed:
                    break
                }
            }
        }
        if let version {
            return AppStatus.forVersion(version)
        }
        if let installation, !installation.isInstalled {
            return .notInstalled
        }
        return .notRunning
    }

    /// Plain-language health summary for `--selftest` and diagnostics.
    public static func selfTestSummary(for status: AppStatus, version: SemVer? = nil) -> String {
        switch status {
        case .ok:
            if let version {
                return "running (AeroSpace \(version.description), writes allowed)"
            }
            return "running (writes allowed)"
        case .notInstalled:
            return "not installed (no aerospace CLI or /Applications/AeroSpace.app found; install with `\(AeroSpaceInstallation.brewInstallCommand)`)"
        case .notRunning:
            return "installed, not running"
        case .notResponding:
            return "running, not responding"
        case .readOnly(let why):
            return "read-only (\(why))"
        }
    }

    /// The Welcome tour's first screen holds users before config-changing steps until AeroSpace answers.
    /// Users can always skip the tour regardless of state.
    public static func canContinueWelcome(from step: WelcomeStep, status: AppStatus) -> Bool {
        if step == .welcome {
            return status.isReachable
        }
        return true
    }
}
