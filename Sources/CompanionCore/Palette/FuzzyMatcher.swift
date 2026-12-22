import Foundation

public struct FuzzyMatch: Equatable, Sendable {
    public let score: Int
    /// Character offsets in the text, for highlighting.
    public let positions: [Int]

    public init(score: Int, positions: [Int]) {
        self.score = score
        self.positions = positions
    }
}

/// Subsequence matching in the style of fzf: the query's letters must appear in order; word starts and
/// runs of neighbours score higher. A query of several words needs every word to match.
public enum FuzzyMatcher {
    public static func match(query: String, in text: String) -> FuzzyMatch? {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let chars = fold(text)
        if words.isEmpty { return FuzzyMatch(score: 0, positions: []) }
        var score = 0
        var positions = Set<Int>()
        for word in words {
            guard let m = matchWord(fold(word), in: chars) else { return nil }
            score += m.score
            positions.formUnion(m.positions)
        }
        // A shorter text is a tighter match for the same letters.
        score -= min(chars.count, 60) / 4
        return FuzzyMatch(score: score, positions: positions.sorted())
    }

    private static func fold(_ s: String) -> [Character] {
        Array(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil))
    }

    private static func isWordStart(_ text: [Character], _ i: Int) -> Bool {
        guard i > 0 else { return true }
        let p = text[i - 1]
        return p.isWhitespace || "-_./:·,".contains(p)
    }

    /// Best alignment of `q` inside `text`: dynamic programming over the positions where each letter occurs.
    private static func matchWord(_ q: [Character], in text: [Character]) -> FuzzyMatch? {
        guard !q.isEmpty else { return FuzzyMatch(score: 0, positions: []) }
        guard q.count <= text.count else { return nil }
        let n = text.count
        let noScore = Int.min
        // best[i][j]: best score matching q[0...i] with q[i] sitting at text[j].
        var best = Array(repeating: Array(repeating: noScore, count: n), count: q.count)
        var from = Array(repeating: Array(repeating: -1, count: n), count: q.count)
        for i in 0..<q.count {
            for j in i..<n where text[j] == q[i] {
                var here = 10
                if isWordStart(text, j) { here += 12 }
                if j == 0 { here += 6 }
                if i == 0 {
                    best[0][j] = here - min(j, 6) // starting late costs a little
                    continue
                }
                var top = noScore
                var topFrom = -1
                for k in (i - 1)..<j where best[i - 1][k] != noScore {
                    let gap = j - k - 1
                    let s = best[i - 1][k] + (gap == 0 ? 14 : -min(gap, 8))
                    if s > top { top = s; topFrom = k }
                }
                if topFrom >= 0 { best[i][j] = top + here; from[i][j] = topFrom }
            }
        }
        let last = q.count - 1
        guard let end = (0..<n).filter({ best[last][$0] != noScore }).max(by: { best[last][$0] < best[last][$1] })
        else { return nil }
        var positions = [end]
        var j = end
        for i in stride(from: last, to: 0, by: -1) {
            j = from[i][j]
            positions.append(j)
        }
        return FuzzyMatch(score: best[last][end], positions: positions.reversed())
    }
}
