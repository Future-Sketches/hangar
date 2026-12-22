/// What the menu-bar window says about AeroSpace.
public enum AppStatus: Equatable, Sendable {
    case ok
    /// Neither the `aerospace` CLI at known paths nor `/Applications/AeroSpace.app` was found.
    case notInstalled
    /// AeroSpace is installed, but its server isn't running.
    case notRunning
    /// Running, but not answering (known to happen with 0.22 after a display is unplugged).
    case notResponding
    case readOnly(String)

    /// Earliest AeroSpace version Hangar supports for config edits (needs `subscribe`, `--dry-run`, and layout format fields).
    public static let minimumSupportedVersion = SemVer(0, 20, 0)

    /// AeroSpace answered and the map can be shown (`.ok` or `.readOnly`).
    public var isReachable: Bool {
        switch self {
        case .ok, .readOnly: true
        case .notInstalled, .notRunning, .notResponding: false
        }
    }

    public var isReadOnly: Bool {
        if case .readOnly = self { return true }
        return false
    }

    /// Errors that mean "AeroSpace isn't there"; anything else is not a status change. A timeout alone is
    /// not one: two in a row make `.notResponding`, which `CLIHealth` decides.
    public static func from(error: Error, isInstalled: Bool = false) -> AppStatus? {
        switch error as? CLIError {
        case .notRunning: return .notRunning
        case .notInstalled: return isInstalled ? .notRunning : .notInstalled
        default: return nil
        }
    }

    /// True when Hangar allows writing config changes against `v`.
    public static func isSupportedVersion(_ v: SemVer) -> Bool {
        v.major == 0 && v >= minimumSupportedVersion
    }

    /// Unknown major version or version below the supported minimum → read-only.
    public static func forVersion(_ v: SemVer) -> AppStatus {
        if v.major != 0 {
            return .readOnly("AeroSpace \(v.description) is newer than this app knows. Showing the map only.")
        }
        if v < minimumSupportedVersion {
            return .readOnly("AeroSpace \(v.description) is older than Hangar supports. AeroSpace \(minimumSupportedVersion.description) or later is needed for config edits.")
        }
        return .ok
    }
}

/// Collapses bursts of `trigger()` into one `action` per `interval` (trailing edge).
public actor RefreshCoalescer {
    private let interval: Duration
    private let action: @Sendable () async -> Void
    private var pending = false
    private var running = false

    public init(interval: Duration = .milliseconds(150), action: @escaping @Sendable () async -> Void) {
        self.interval = interval
        self.action = action
    }

    public func trigger() {
        pending = true
        guard !running else { return }
        running = true
        Task { await loop() }
    }

    private func loop() async {
        while pending {
            try? await Task.sleep(for: interval)
            pending = false
            await action()
        }
        running = false
    }
}
