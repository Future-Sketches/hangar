import Testing
@testable import CompanionCore

/// SplitMix64: seeded, deterministic, no Foundation.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// One generated config: the text, and which lines are the markers (nil: none).
struct GeneratedConfig {
    var lines: [(text: String, term: String)]
    var start: Int?
    var end: Int?
    var text: String { lines.map { $0.text + $0.term }.joined() }
    var outside: [String] {
        lines.indices.filter { i in
            guard let s = start, let e = end else { return true }
            return i < s || i > e
        }.map { lines[$0].text + lines[$0].term }
    }
}

enum ConfigGen {
    static let pool = [
        "# a comment", "key = 'value'", "[gaps]", "[[on-window-detected]]", "  indented = 1", "\tif.app-id = 'x'",
        "name = 'caf\u{E9}'", "name = 'cafe\u{301}'", "emoji = '🎉'", "trailing = 1   ", "[workspace-to-monitor-force-assignment]",
        "inner.horizontal = 8", "# >>> aerospace-companion: managed", "# <<< not ours", "", "   ", "\u{301}odd", "# fim sem quebra",
        "mode.main.binding.alt-h = 'focus left'", "[mode.main.binding]",
    ]
    static let markerStyles: [[String]] = [["", ""], ["  ", ""], ["", "   "], ["\t", "\t"]]

    static func pick<T>(_ a: [T], _ g: inout SplitMix64) -> T { a[Int(g.next() % UInt64(a.count))] }
    static func chance(_ n: UInt64, _ g: inout SplitMix64) -> Bool { g.next() % n == 0 }

    static func block(_ g: inout SplitMix64, _ eol: () -> String, into out: inout [(text: String, term: String)], style: [String]) -> (Int, Int) {
        let s = out.count
        out.append((style[0] + ConfigDocument.startMarker + style[1], eol()))
        for _ in 0..<Int(g.next() % 5) { out.append((pick(pool, &g), eol())) }
        let e = out.count
        out.append((style[0] + ConfigDocument.endMarker + style[1], eol()))
        return (s, e)
    }

    static func make(_ g: inout SplitMix64, withBlock: Bool?) -> GeneratedConfig {
        let mode = g.next() % 3 // 0 LF, 1 CRLF, 2 mixed
        var eg = SplitMix64(seed: g.next())
        func eol() -> String {
            switch mode {
            case 0: return "\n"
            case 1: return "\r\n"
            default: return chance(2, &eg) ? "\n" : "\r\n"
            }
        }
        var lines: [(text: String, term: String)] = []
        for _ in 0..<Int(g.next() % 12) { lines.append((pick(pool, &g), eol())) }
        var cfg = GeneratedConfig(lines: [], start: nil, end: nil)
        if withBlock ?? chance(2, &g) {
            if chance(3, &g) { lines.append(("", eol())) }
            let style = pick(markerStyles, &g)
            let (s, e) = block(&g, eol, into: &lines, style: style)
            cfg.start = s; cfg.end = e
            for _ in 0..<Int(g.next() % 4) { lines.append((pick(pool, &g), eol())) } // text after the block
        }
        if chance(4, &g), let last = lines.indices.last, last != cfg.end { lines[last].term = "" } // no final newline
        cfg.lines = lines
        return cfg
    }

    /// parse() hands the block back with the dominant line ending of the whole file.
    static func asParsed(_ text: String, in file: String) -> String {
        let eol = file.contains("\r\n") ? "\r\n" : "\n"
        return text.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map { $0 + eol }.joined()
    }

    /// The file's lines without the ones between the markers (inclusive), found the same way parse() does.
    static func outside(of text: String) -> String {
        var lines: [String] = []
        var cur: [UInt8] = []
        for b in text.utf8 { cur.append(b); if b == 0x0A { lines.append(String(decoding: cur, as: UTF8.self)); cur = [] } }
        if !cur.isEmpty { lines.append(String(decoding: cur, as: UTF8.self)) }
        func trimmed(_ l: String) -> String {
            var u = Array(l.utf8)
            while let c = u.last, c == 0x0A || c == 0x0D || c == 0x20 || c == 0x09 { u.removeLast() }
            while let c = u.first, c == 0x20 || c == 0x09 { u.removeFirst() }
            return String(decoding: u, as: UTF8.self)
        }
        let s = lines.firstIndex { trimmed($0) == ConfigDocument.startMarker }
        let e = lines.firstIndex { trimmed($0) == ConfigDocument.endMarker }
        guard let s, let e else { return text }
        return (lines[..<s] + lines[(e + 1)...]).joined()
    }

    static func managed(_ g: inout SplitMix64) -> String {
        var s = ""
        for _ in 0..<Int(g.next() % 5) { s += pick(pool.filter { !$0.contains("aerospace-companion") }, &g) + "\n" }
        return s
    }
}

func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }

@Suite struct ConfigDocumentFuzzTests {
    static let cases = 1500

    @Test func anUntouchedFileRendersByteForByte() throws {
        var g = SplitMix64(seed: 20_261_218)
        for i in 0..<Self.cases {
            let cfg = ConfigGen.make(&g, withBlock: nil)
            let x = cfg.text
            let out = try ConfigDocument.parse(x).render()
            #expect(bytes(out) == bytes(x), "seed 20261218 case \(i): \(x.debugDescription) came back as \(out.debugDescription)")
        }
    }

    @Test func oddMarkersAlwaysThrow() {
        var g = SplitMix64(seed: 7)
        let s = ConfigDocument.startMarker, e = ConfigDocument.endMarker
        let shapes: [[String]] = [[s], [e], [e, s], [s, e, s, e], [s, s, e], [s, e, e], [e, s, e], [s, s]]
        for i in 0..<Self.cases {
            let eols = ["\n", "\r\n"]
            var lines: [String] = []
            for _ in 0..<Int(g.next() % 5) { lines.append(ConfigGen.pick(ConfigGen.pool, &g)) }
            for m in ConfigGen.pick(shapes, &g) {
                let st = ConfigGen.pick(ConfigGen.markerStyles, &g); lines.append(st[0] + m + st[1])
                for _ in 0..<Int(g.next() % 3) { lines.append(ConfigGen.pick(ConfigGen.pool, &g)) }
            }
            let eol = ConfigGen.pick(eols, &g)
            let x = lines.map { $0 + eol }.joined()
            #expect(throws: ConfigDocument.ParseError.self, "case \(i): \(x.debugDescription)") { try ConfigDocument.parse(x) }
        }
    }
}

@Suite struct ConfigDocumentReplaceTests {
    @Test func replacingTheBlockTouchesNothingOutsideIt() throws {
        var g = SplitMix64(seed: 99)
        for i in 0..<ConfigDocumentFuzzTests.cases {
            let cfg = ConfigGen.make(&g, withBlock: nil)
            let x = cfg.text
            let new = ConfigGen.managed(&g)
            let doc = try ConfigDocument.parse(x)
            let out = doc.replacingManaged(new)
            let note = "case \(i): \(x.debugDescription) + \(new.debugDescription) gave \(out.debugDescription)"
            let again = try ConfigDocument.parse(out)
            #expect(again.managed == ConfigGen.asParsed(new, in: out), Comment(rawValue: note))
            if cfg.start != nil {
                let outsideBefore = cfg.outside.joined()
                let outsideAfter = ConfigGen.outside(of: out)
                #expect(bytes(outsideAfter) == bytes(outsideBefore), Comment(rawValue: note))
                // the same block put back changes nothing at all
                #expect(bytes(doc.replacingManaged(doc.managed!)) == bytes(x), Comment(rawValue: note))
            } else {
                let eol = x.isEmpty || x.utf8.last == 0x0A ? "" : (x.contains("\r\n") ? "\r\n" : "\n")
                #expect(out.utf8.starts(with: bytes(x + eol)), Comment(rawValue: note))
            }
        }
    }
}
