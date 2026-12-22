import Foundation

/// What the switcher must remember across launches (next to setups.json).
public struct SwitcherState: Codable, Equatable, Sendable {
    /// Hash of the config file as the app last left it (or last absorbed it).
    public var lastWrittenHash: String?
    public var activeSetupId: UUID?
    /// The first write moves the base's [gaps]/[workspace-to-monitor-force-assignment] into the
    /// setup; after that, such tables in the base are refused.
    public var baseTablesStripped = false
    /// Hash of the file as the app itself last wrote it (not as it later absorbed a hand edit). Undo
    /// only runs over a file that still has this hash. Optional, so an older state.json still loads.
    public var lastAppWriteHash: String?

    public init() {}
}

public struct SetupStore: Sendable {
    private let file: URL
    private let stateFile: URL

    public init(directory: URL) {
        self.file = directory.appendingPathComponent("setups.json")
        self.stateFile = directory.appendingPathComponent("state.json")
    }

    public func loadState() -> SwitcherState {
        (try? JSONDecoder().decode(SwitcherState.self, from: Data(contentsOf: stateFile))) ?? SwitcherState()
    }

    public func saveState(_ state: SwitcherState) {
        try? FileManager.default.createDirectory(at: stateFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(state).write(to: stateFile, options: .atomic)
    }

    public func load() throws -> [Setup] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([Setup].self, from: Data(contentsOf: file))
    }

    public func save(_ setups: [Setup]) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(setups).write(to: file, options: .atomic)
    }
}
