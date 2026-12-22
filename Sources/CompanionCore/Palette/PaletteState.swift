import Foundation

/// The palette's text, rows and highlighted row, without any view.
public struct PaletteState: Equatable, Sendable {
    public private(set) var query = ""
    public private(set) var results: [PaletteResult] = []
    public private(set) var selectedIndex = 0
    private var items: [PaletteItem]
    private let history: PaletteHistory
    private let limit: Int

    public init(items: [PaletteItem], history: PaletteHistory, limit: Int = 50) {
        self.items = items
        self.history = history
        self.limit = limit
        results = PaletteSearch.search(items, query: "", history: history, limit: limit)
    }

    public var selected: PaletteItem? { results.indices.contains(selectedIndex) ? results[selectedIndex].item : nil }

    public mutating func setQuery(_ text: String) {
        query = text
        results = PaletteSearch.search(items, query: text, history: history, limit: limit)
        selectedIndex = 0
    }

    public mutating func moveSelection(by step: Int) {
        guard !results.isEmpty else { return }
        selectedIndex = ((selectedIndex + step) % results.count + results.count) % results.count
    }

    /// New data (a refresh landed): same query, same row when it still exists.
    public mutating func setItems(_ fresh: [PaletteItem]) {
        let keep = selected?.id
        items = fresh
        results = PaletteSearch.search(fresh, query: query, history: history, limit: limit)
        selectedIndex = keep.flatMap { id in results.firstIndex { $0.item.id == id } } ?? 0
    }
}
