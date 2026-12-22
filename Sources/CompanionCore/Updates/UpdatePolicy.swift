import Foundation

/// How Hangar checks for and installs updates.
public enum UpdateMode: String, CaseIterable, Equatable, Sendable, Identifiable {
    /// Default: check once a day, show what's new, and wait for the user to click Install.
    case semiAutomatic = "semi-automatic"
    /// Check once a day and download & install updates automatically.
    case automatic = "automatic"
    /// Never check automatically (manual "Check for Updates…" still works in release builds).
    case off = "off"

    public var id: String { rawValue }

    public static let defaultsKey = "updateMode"
    public static let defaultMode: UpdateMode = .semiAutomatic
    /// Once per day (24 hours), in seconds.
    public static let dailyCheckInterval: TimeInterval = 86_400

    public var automaticallyChecksForUpdates: Bool {
        self != .off
    }

    public var automaticallyDownloadsUpdates: Bool {
        self == .automatic
    }

    public var title: String {
        switch self {
        case .semiAutomatic: "Check automatically, ask before installing"
        case .automatic: "Download and install automatically"
        case .off: "Off"
        }
    }

    public var detail: String {
        switch self {
        case .semiAutomatic:
            "Checks once a day, shows what’s new, and waits for you to click Install."
        case .automatic:
            "Checks once a day and installs new releases automatically when you quit or relaunch."
        case .off:
            "Never checks in the background. You can still check manually at any time."
        }
    }

    public static func fromStored(_ raw: String?) -> UpdateMode {
        guard let raw, let mode = UpdateMode(rawValue: raw) else {
            return defaultMode
        }
        return mode
    }
}

/// Read-only classification of `SUPublicEDKey` in `Info.plist`.
public enum UpdatePublicKeyState: Equatable, Sendable {
    case configured
    case placeholder
    case missing
    case invalid(String)
}

/// Snapshot of update-related bundle metadata read without touching the network.
public struct UpdateBundleInfo: Equatable, Sendable {
    public let feedURL: String?
    public let publicEDKey: String?
    public let shortVersion: String?
    public let buildVersion: String?
    public let isAppBundle: Bool
    public let hasSparkleFramework: Bool

    public init(
        feedURL: String?,
        publicEDKey: String?,
        shortVersion: String?,
        buildVersion: String?,
        isAppBundle: Bool,
        hasSparkleFramework: Bool
    ) {
        self.feedURL = feedURL
        self.publicEDKey = publicEDKey
        self.shortVersion = shortVersion
        self.buildVersion = buildVersion
        self.isAppBundle = isAppBundle
        self.hasSparkleFramework = hasSparkleFramework
    }

    /// Reads update metadata from a bundle (such as `Bundle.main`), strictly read-only.
    public static func fromBundle(_ bundle: Bundle = .main) -> UpdateBundleInfo {
        let info = bundle.infoDictionary ?? [:]
        let feedURL = (info["SUFeedURL"] as? String) ?? AppInfo.updateFeedURL
        let publicEDKey = info["SUPublicEDKey"] as? String
        let shortVersion = info["CFBundleShortVersionString"] as? String
        let buildVersion = info["CFBundleVersion"] as? String
        let isAppBundle = bundle.bundleURL.pathExtension == "app"
        let hasSparkleFramework: Bool = {
            guard isAppBundle, let frameworks = bundle.privateFrameworksURL else { return false }
            let sparklePath = frameworks.appendingPathComponent("Sparkle.framework").path
            return FileManager.default.fileExists(atPath: sparklePath)
        }()
        return UpdateBundleInfo(
            feedURL: feedURL,
            publicEDKey: publicEDKey,
            shortVersion: shortVersion,
            buildVersion: buildVersion,
            isAppBundle: isAppBundle,
            hasSparkleFramework: hasSparkleFramework
        )
    }
}

/// Result of evaluating an app bundle's update configuration.
public struct UpdateConfigEvaluation: Equatable, Sendable {
    public let isFeedValid: Bool
    public let feedURL: String?
    public let keyState: UpdatePublicKeyState
    public let canEnableUpdater: Bool
    public let disabledReason: String?
    public let selfTestPassed: Bool
    public let selfTestDetail: String
}

/// Pure, network-free evaluator shared by the app updater and `Hangar --selftest`.
public enum UpdateConfigEvaluator {
    public static func classifyPublicKey(_ raw: String?) -> UpdatePublicKeyState {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            return .missing
        }
        if trimmed == AppInfo.updatePublicEDKeyPlaceholder || trimmed.hasPrefix("REPLACE_WITH_") {
            return .placeholder
        }
        guard let decoded = Data(base64Encoded: trimmed) else {
            return .invalid("SUPublicEDKey is not valid Base64")
        }
        guard decoded.count == 32 else {
            return .invalid("SUPublicEDKey decoded to \(decoded.count) bytes (expected 32-byte Ed25519 key)")
        }
        return .configured
    }

    public static func evaluate(_ info: UpdateBundleInfo) -> UpdateConfigEvaluation {
        let trimmedFeed = info.feedURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedFeed = trimmedFeed.flatMap { URL(string: $0) }
        let isFeedValid: Bool = {
            guard let parsedFeed,
                  parsedFeed.scheme?.lowercased() == "https",
                  let host = parsedFeed.host, !host.isEmpty
            else { return false }
            return true
        }()

        let keyState = classifyPublicKey(info.publicEDKey)
        let isDevBuild = !info.isAppBundle || !info.hasSparkleFramework

        let disabledReason: String?
        if isDevBuild {
            disabledReason = "Disabled in local dev builds (build a release bundle with scripts/release.sh to test updates)."
        } else if !isFeedValid {
            disabledReason = "Update feed URL is missing or not a valid HTTPS URL."
        } else {
            switch keyState {
            case .configured:
                disabledReason = nil
            case .placeholder, .missing:
                disabledReason = "Update verification key (SUPublicEDKey) is not configured yet. Run Sparkle’s generate_keys once before releasing."
            case .invalid(let reason):
                disabledReason = reason
            }
        }

        let canEnableUpdater = disabledReason == nil

        let selfTestPassed: Bool
        let selfTestDetail: String
        if !isFeedValid {
            selfTestPassed = false
            if let trimmedFeed, !trimmedFeed.isEmpty {
                selfTestDetail = "invalid feed URL \"\(trimmedFeed)\" (must be an HTTPS URL)"
            } else {
                selfTestDetail = "SUFeedURL is not configured"
            }
        } else {
            let feed = trimmedFeed!
            let buildSuffix = isDevBuild ? ", dev build (checks off)" : ""
            switch keyState {
            case .configured:
                selfTestPassed = true
                selfTestDetail = "feed \(feed), EdDSA public key configured\(buildSuffix)"
            case .placeholder, .missing:
                selfTestPassed = true
                selfTestDetail = "feed \(feed), SUPublicEDKey missing (run generate_keys once before releasing)\(buildSuffix)"
            case .invalid(let reason):
                selfTestPassed = false
                selfTestDetail = "feed \(feed), \(reason)\(buildSuffix)"
            }
        }

        return UpdateConfigEvaluation(
            isFeedValid: isFeedValid,
            feedURL: trimmedFeed,
            keyState: keyState,
            canEnableUpdater: canEnableUpdater,
            disabledReason: disabledReason,
            selfTestPassed: selfTestPassed,
            selfTestDetail: selfTestDetail
        )
    }
}
