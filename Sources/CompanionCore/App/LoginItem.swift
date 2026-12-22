/// `SMAppService.Status`, without the framework, so the words and the switch can be tested.
public enum LoginItemStatus: Equatable, Sendable {
    case notRegistered, enabled, requiresApproval, notFound
}

/// What the «Open at login» row shows for the real status. Never remembers anything itself: the
/// system is asked each time the window opens.
public struct LoginItemUI: Equatable, Sendable {
    public let isOn: Bool
    /// The system won't let the app register itself (not found, or waiting for the user in Settings).
    public let note: String?
    public let needsApproval: Bool
    public let canToggle: Bool

    public init(_ status: LoginItemStatus) {
        switch status {
        case .enabled:
            (isOn, note, needsApproval, canToggle) = (true, nil, false, true)
        case .notRegistered:
            (isOn, note, needsApproval, canToggle) = (false, nil, false, true)
        case .requiresApproval:
            (isOn, note, needsApproval, canToggle) = (false, "Waiting for you to allow it in System Settings → General → Login Items.", true, true)
        case .notFound:
            (isOn, note, needsApproval, canToggle) = (false, "macOS can't find the app to register. Move it to Applications and open it from there.", false, false)
        }
    }

    public static let unknown = LoginItemUI(.notRegistered)
}
