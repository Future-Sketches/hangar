import Foundation

/// User-assigned desktop names (e.g. "1" → "Mail", "2" → "Notes") stored in Hangar's own
/// Application Support directory so AeroSpace workspace names and `~/.aerospace.toml` stay untouched.
public struct DesktopLabels: Codable, Equatable, Sendable {
    public static let empty = DesktopLabels()
    public static let maxLength = 40

    public private(set) var labels: [String: String]

    public init(_ raw: [String: String] = [:]) {
        var cleaned: [String: String] = [:]
        for (desktopId, label) in raw {
            let trimmedId = desktopId.trimmingCharacters(in: .whitespacesAndNewlines)
            let sanitized = Self.sanitize(label)
            if !trimmedId.isEmpty && !sanitized.isEmpty {
                cleaned[trimmedId] = sanitized
            }
        }
        self.labels = cleaned
    }

    public var isEmpty: Bool { labels.isEmpty }

    public func label(for desktopId: String) -> String? {
        labels[desktopId]
    }

    public mutating func setLabel(_ raw: String, for desktopId: String) {
        let trimmedId = desktopId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedId.isEmpty else { return }
        let sanitized = Self.sanitize(raw)
        if sanitized.isEmpty {
            labels.removeValue(forKey: trimmedId)
        } else {
            labels[trimmedId] = sanitized
        }
    }

    public func setting(_ raw: String, for desktopId: String) -> DesktopLabels {
        var copy = self
        copy.setLabel(raw, for: desktopId)
        return copy
    }

    /// Moves a label along when the user renames an AeroSpace workspace in config.
    public func renamingDesktop(from oldId: String, to newId: String) -> DesktopLabels {
        guard let existing = labels[oldId], oldId != newId else { return self }
        var copy = self
        copy.labels.removeValue(forKey: oldId)
        copy.labels[newId] = existing
        return copy
    }

    /// Moves labels along when desktops are reordered: every `old → new` entry is applied at once,
    /// so a swap or a cycle never loses a label. A slot whose new content has no label ends unlabeled.
    public func permuting(_ mapping: [String: String]) -> DesktopLabels {
        var copy = self
        for old in mapping.keys { copy.labels.removeValue(forKey: old) }
        for (old, new) in mapping {
            if let label = labels[old] { copy.labels[new] = label }
        }
        return copy
    }

    /// Compact badge text for menu-map cards: `"1 · Mail"` when labeled, `"1"` when unlabeled.
    public func badgeText(for desktopId: String) -> String {
        if let label = label(for: desktopId) {
            return "\(desktopId) · \(label)"
        }
        return desktopId
    }

    /// Full desktop title for menus, palette, Overview, and previews: `"Desktop 1 · Mail"` or `"Desktop 1"`.
    public func desktopTitle(for desktopId: String) -> String {
        if let label = label(for: desktopId) {
            return "Desktop \(desktopId) · \(label)"
        }
        return "Desktop \(desktopId)"
    }

    /// HUD title: `"Desktop 1 · Mail"` for numeric desktops, `"code · Mail"` for named desktops.
    public func hudTitle(for desktopId: String) -> String {
        let base = Int(desktopId) != nil ? "Desktop \(desktopId)" : desktopId
        if let label = label(for: desktopId) {
            return "\(base) · \(label)"
        }
        return base
    }

    /// Finds the AeroSpace workspace ID whose Hangar label matches `query` (exact case-insensitive first,
    /// then whitespace/hyphen/underscore normalized). Ties break by numeric workspace order.
    public func desktopId(matchingLabel query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let sortedIds = labels.keys.sorted { $0.compare($1, options: .numeric) == .orderedAscending }
        for id in sortedIds {
            if let value = labels[id], value.caseInsensitiveCompare(trimmed) == .orderedSame {
                return id
            }
        }
        let normalizedQuery = Self.normalizeForMatching(trimmed)
        guard !normalizedQuery.isEmpty else { return nil }
        for id in sortedIds {
            if let value = labels[id], Self.normalizeForMatching(value) == normalizedQuery {
                return id
            }
        }
        return nil
    }

    /// Resolves a URL or command token to an AeroSpace workspace ID.
    /// Exact known workspace IDs win first, then Hangar desktop labels, then valid dynamic workspace names.
    public func resolveWorkspace(for token: String, knownWorkspaces: [String] = []) -> String? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if knownWorkspaces.contains(trimmed) { return trimmed }
        if let byLabel = desktopId(matchingLabel: trimmed) { return byLabel }
        if case .success = DesktopConfig.validateName(trimmed, existing: []) {
            return trimmed
        }
        return nil
    }

    /// Returns another desktop ID that already uses `rawLabel` (case-insensitively), if any.
    public func duplicateDesktopId(for rawLabel: String, excluding desktopId: String) -> String? {
        let sanitized = Self.sanitize(rawLabel)
        guard !sanitized.isEmpty else { return nil }
        let sortedIds = labels.keys.sorted { $0.compare($1, options: .numeric) == .orderedAscending }
        return sortedIds.first { id in
            id != desktopId && labels[id]?.caseInsensitiveCompare(sanitized) == .orderedSame
        }
    }

    public static func sanitize(_ raw: String) -> String {
        let stripped = raw.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar) && scalar != "/"
        }
        let collapsed = String(String.UnicodeScalarView(stripped))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        if collapsed.count <= maxLength { return collapsed }
        return String(collapsed.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
    }

    private static func normalizeForMatching(_ s: String) -> String {
        s.lowercased()
            .components(separatedBy: CharacterSet(charactersIn: " -_\t"))
            .filter { !$0.isEmpty }
            .joined(separator: "-")
    }
}

/// Atomic JSON persistence for Hangar-only desktop labels (`<supportDir>/desktop-labels.json`).
public struct DesktopLabelStore: Sendable {
    public static let filename = "desktop-labels.json"
    private let file: URL

    public init(directory: URL) {
        self.file = directory.appendingPathComponent(Self.filename)
    }

    public func load() -> DesktopLabels {
        guard FileManager.default.fileExists(atPath: file.path),
              let data = try? Data(contentsOf: file),
              let decoded = try? JSONDecoder().decode(DesktopLabels.self, from: data)
        else { return .empty }
        return decoded
    }

    public func save(_ labels: DesktopLabels) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(labels).write(to: file, options: .atomic)
    }
}
