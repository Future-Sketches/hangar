import Foundation

public struct PaletteResult: Equatable, Sendable, Identifiable {
    public let item: PaletteItem
    public let score: Int
    /// Character offsets in the title to highlight.
    public let titleMatches: [Int]
    public var id: String { item.id }
}

public enum PaletteSearch {
    /// Words of the query are matched against the title first (full weight), then against the subtitle and the
    /// hidden keywords (half weight, nothing to highlight). Every word must match somewhere.
    public static func search(_ items: [PaletteItem], query: String, history: PaletteHistory, limit: Int = 50) -> [PaletteResult] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        var scored: [(index: Int, result: PaletteResult)] = []
        for (index, item) in items.enumerated() {
            let bonus = history.bonus(for: item.memoryKey)
            if words.isEmpty {
                scored.append((index, PaletteResult(item: item, score: bonus, titleMatches: [])))
                continue
            }
            let extra = ([item.subtitle].compactMap { $0 } + item.keywords).joined(separator: " ")
            var total = 0
            var positions = Set<Int>()
            var ok = true
            for word in words {
                if let m = FuzzyMatcher.match(query: word, in: item.title) {
                    total += m.score
                    positions.formUnion(m.positions)
                } else if let m = FuzzyMatcher.match(query: word, in: extra) {
                    total += m.score / 2 - 10
                } else { ok = false; break }
            }
            if ok { scored.append((index, PaletteResult(item: item, score: total + bonus / 2, titleMatches: positions.sorted()))) }
        }
        scored.sort { $0.result.score != $1.result.score ? $0.result.score > $1.result.score : $0.index < $1.index }
        return scored.prefix(limit).map(\.result)
    }

    /// Groups empty-query results into lightweight category sections (with history-boosted items in `Recent`
    /// and never duplicated below). Non-empty queries return empty so the view keeps flat ranked fuzzy results.
    public static func sections(for results: [PaletteResult], isQueryEmpty: Bool) -> [PaletteSection] {
        guard isQueryEmpty, !results.isEmpty else { return [] }
        var recent: [PaletteSectionEntry] = []
        var byCategory: [PaletteCategory: [PaletteSectionEntry]] = [:]
        for (idx, result) in results.enumerated() {
            let entry = PaletteSectionEntry(flatIndex: idx, result: result)
            if result.score > 0 {
                recent.append(entry)
            } else {
                byCategory[result.item.category, default: []].append(entry)
            }
        }
        var out: [PaletteSection] = []
        if !recent.isEmpty {
            out.append(PaletteSection(category: .recent, entries: recent))
        }
        for category in PaletteCategory.allCases where category != .recent {
            if let entries = byCategory[category], !entries.isEmpty {
                out.append(PaletteSection(category: category, entries: entries))
            }
        }
        return out
    }
}

public struct PaletteSectionEntry: Equatable, Sendable, Identifiable {
    public let flatIndex: Int
    public let result: PaletteResult
    public var id: String { result.id }

    public init(flatIndex: Int, result: PaletteResult) {
        self.flatIndex = flatIndex
        self.result = result
    }
}

public struct PaletteSection: Equatable, Sendable, Identifiable {
    public let category: PaletteCategory
    public let entries: [PaletteSectionEntry]
    public var id: String { category.id }

    public init(category: PaletteCategory, entries: [PaletteSectionEntry]) {
        self.category = category
        self.entries = entries
    }
}
