import Foundation

/// What the user has picked before, so the usual rows come first. Keys are `PaletteItem.memoryKey`.
public struct PaletteHistory: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var count: Int
        /// Position in the order of use (higher = later).
        public var last: Int
    }

    public static let cap = 100
    public private(set) var entries: [String: Entry] = [:]
    private var clock = 0

    public init() {}

    public mutating func record(_ key: String) {
        clock += 1
        entries[key] = Entry(count: (entries[key]?.count ?? 0) + 1, last: clock)
        if entries.count > Self.cap, let oldest = entries.min(by: { $0.value.last < $1.value.last })?.key {
            entries[oldest] = nil
        }
    }

    /// 0 for an unused item; up to 30 for how often, up to 20 for how recently.
    public func bonus(for key: String) -> Int {
        guard let e = entries[key] else { return 0 }
        let newer = entries.values.filter { $0.last > e.last }.count
        return min(e.count, 10) * 3 + max(0, 5 - newer) * 4
    }
}

public struct HistoryStore: Sendable {
    public let file: URL

    public init(directory: URL) { file = directory.appendingPathComponent("palette-history.json") }

    /// Missing or damaged → empty: history is a convenience, never a reason to fail.
    public func load() -> PaletteHistory {
        guard let data = try? Data(contentsOf: file), let h = try? JSONDecoder().decode(PaletteHistory.self, from: data)
        else { return PaletteHistory() }
        return h
    }

    public func save(_ history: PaletteHistory) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(history).write(to: file, options: .atomic)
    }
}
