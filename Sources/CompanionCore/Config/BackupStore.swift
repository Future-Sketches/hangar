import Foundation

public struct BackupStore: Sendable {
    private let directory: URL
    private let keep: Int
    private let trash: @Sendable (URL) throws -> Void

    /// Over `keep`, the oldest backups go to the Trash (never `removeItem`).
    public init(
        directory: URL,
        keep: Int = 20,
        trash: @escaping @Sendable (URL) throws -> Void = {
            try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
        }
    ) {
        self.directory = directory
        self.keep = keep
        self.trash = trash
    }

    private static func name(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return "aerospace-\(f.string(from: date)).toml"
    }

    /// Saves `text` as a new backup; names sort by time and never collide.
    @discardableResult
    public func save(_ text: String, rotate: Bool = true) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let newest = try list().first?.lastPathComponent
        var date = Date()
        var name = Self.name(for: date)
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
            || (newest.map { name <= $0 } ?? false)
        {
            date = date.addingTimeInterval(0.001)
            name = Self.name(for: date)
        }
        let url = directory.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        if rotate { try self.rotate() }
        return url
    }

    /// Over `keep`, the oldest go to the Trash.
    public func rotate() throws {
        for old in try list().dropFirst(keep) { try trash(old) }
    }

    /// Backs `text` up unless the newest backup already holds exactly it. `created` tells the
    /// caller whether the file is new (and so ours to drop again). Rotation is left to the caller:
    /// a write that gets rejected must not push older backups into the Trash.
    func saveIfNew(_ text: String) throws -> (url: URL, created: Bool) {
        if let newest = try list().first, (try? String(contentsOf: newest, encoding: .utf8)) == text {
            return (newest, false)
        }
        return (try save(text, rotate: false), true)
    }

    /// Newest first.
    public func list() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("aerospace-") && $0.hasSuffix(".toml") }
            .sorted(by: >)
            .map { directory.appendingPathComponent($0) }
    }

    public func latest() throws -> URL? { try list().first }

    /// Drops a backup this app made a moment ago for a write that did not happen. Only ever called
    /// on such a file, and only when the live file holds the same text: nothing is lost, and the
    /// Trash is not filled by a storm of rejected writes.
    func discard(_ url: URL) throws { try FileManager.default.removeItem(at: url) }
}

/// Formats human-readable Undo tooltips from `BackupStore` filenames.
public enum UndoSummary {
    public static let defaultTooltip = "Restore the previous AeroSpace config backup and reload"

    public static func timestamp(fromFilename filename: String) -> Double? {
        guard filename.hasPrefix("aerospace-"), filename.hasSuffix(".toml") else { return nil }
        let stamp = String(filename.dropFirst("aerospace-".count).dropLast(".toml".count))
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return f.date(from: stamp)?.timeIntervalSince1970
    }

    public static func tooltip(backupFilename: String?, nowEpoch: Double) -> String {
        guard let backupFilename, let ts = timestamp(fromFilename: backupFilename) else {
            return defaultTooltip
        }
        let delta = max(0, nowEpoch - ts)
        if delta < 45 {
            return "Restore config backup from just now"
        } else if delta < 3600 {
            let mins = max(1, Int(delta / 60))
            return "Restore config backup from \(mins) min ago"
        } else if delta < 86_400 {
            let hours = max(1, Int(delta / 3600))
            return "Restore config backup from \(hours) \(hours == 1 ? "hour" : "hours") ago"
        } else {
            let days = max(1, Int(delta / 86_400))
            return "Restore config backup from \(days) \(days == 1 ? "day" : "days") ago"
        }
    }

    public static func tooltip(backupFilename: String?, now: Date = Date()) -> String {
        tooltip(backupFilename: backupFilename, nowEpoch: now.timeIntervalSince1970)
    }
}
