import Foundation

/// Payload for a single macOS user notification when an automatic display-change setup switch is refused.
public struct SwitchRefusalNotification: Equatable, Sendable {
    public static let identifier = "hangar.switch-refused"

    public let id: String
    public let title: String
    public let body: String
    public let problem: ConfigProblem?

    public init(
        id: String = Self.identifier,
        title: String,
        body: String,
        problem: ConfigProblem?
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.problem = problem
    }
}

public enum SwitchRefusalDecision: Equatable, Sendable {
    case post(SwitchRefusalNotification)
    case clear
    case ignore
}

/// Deduplicates user notifications for refused automatic display-change switches so a persistent
/// config problem posts one notification instead of spamming on every wake or display event.
public struct SwitchRefusalTracker: Equatable, Sendable {
    private var lastNotifiedKey: String?

    public init() {}

    public mutating func evaluate(
        notice: SwitchNotice,
        problem: ConfigProblem?,
        automatic: Bool
    ) -> SwitchRefusalDecision {
        guard automatic else {
            switch notice {
            case .switched, .usingClosest, .movedTables, .firstRunImported:
                if lastNotifiedKey != nil {
                    lastNotifiedKey = nil
                    return .clear
                }
            default:
                break
            }
            return .ignore
        }

        switch notice {
        case .rejected(let reason):
            let key = "rejected:\(problem.map { "\($0)" } ?? reason)"
            guard lastNotifiedKey != key else { return .ignore }
            lastNotifiedKey = key
            let body = problem?.message ?? reason
            return .post(SwitchRefusalNotification(
                title: "Couldn’t switch screen setup",
                body: body,
                problem: problem
            ))
        case .readOnly(let version):
            let key = "readOnly:\(version)"
            guard lastNotifiedKey != key else { return .ignore }
            lastNotifiedKey = key
            return .post(SwitchRefusalNotification(
                title: "Automatic setup switching is paused",
                body: "AeroSpace \(version) is newer than Hangar knows. Nothing was changed.",
                problem: nil
            ))
        case .switched, .usingClosest, .movedTables, .firstRunImported:
            if lastNotifiedKey != nil {
                lastNotifiedKey = nil
                return .clear
            }
            return .ignore
        case .none:
            if problem == nil && lastNotifiedKey != nil {
                lastNotifiedKey = nil
                return .clear
            }
            return .ignore
        case .importedHandEdit, .notConfirmed, .notResponding:
            return .ignore
        }
    }
}
