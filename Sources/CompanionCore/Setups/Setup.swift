import Foundation

public struct Setup: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var fingerprint: ScreenFingerprint
    /// The screen-dependent part of the config (force-assignment + gaps), verbatim.
    public var managedText: String
    public var lastUsed: Date

    public init(id: UUID, name: String, fingerprint: ScreenFingerprint, managedText: String, lastUsed: Date) {
        self.id = id
        self.name = name
        self.fingerprint = fingerprint
        self.managedText = managedText
        self.lastUsed = lastUsed
    }
}

public enum SetupMatch: Equatable, Sendable {
    case exact(Setup)
    case closest(Setup, newFingerprint: ScreenFingerprint)
    case none
}

/// Exact = same screens. Otherwise the setup with the most screens in common, ties to the
/// most recently used; with nothing in common the most recent one is still returned.
public func match(_ fp: ScreenFingerprint, in setups: [Setup]) -> SetupMatch {
    if let exact = setups.filter({ $0.fingerprint.isSame(as: fp) }).max(by: { $0.lastUsed < $1.lastUsed }) {
        return .exact(exact)
    }
    let best = setups.max { a, b in
        let oa = a.fingerprint.overlap(with: fp), ob = b.fingerprint.overlap(with: fp)
        return oa != ob ? oa < ob : a.lastUsed < b.lastUsed
    }
    guard let best else { return .none }
    return .closest(best, newFingerprint: fp)
}
