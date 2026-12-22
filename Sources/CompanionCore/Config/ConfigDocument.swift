import Foundation

/// The live config as text: the user's base, verbatim, plus one managed block at the end.
/// No TOML re-serialiser: comments and unknown keys survive by construction.
public struct ConfigDocument: Sendable, Equatable {
    public static let startMarker = "# >>> aerospace-companion: managed, do not edit"
    public static let endMarker = "# <<< aerospace-companion"

    public var base: String
    /// Text between the markers; nil if there is no block.
    public var managed: String?
    /// The file exactly as read, cut at the markers. Present only on a parsed document; it lets an
    /// unchanged document render byte for byte, and lets the block be swapped without touching a
    /// single byte outside it. Never part of equality.
    private var raw: Raw?

    private struct Raw: Sendable {
        var original: String
        var base: String
        var managed: String?
        /// Everything before the start-marker line, or the whole file when there is no block.
        var head: String
        var startLine: String
        var managedRaw: String
        var endLine: String
        /// Everything after the end-marker line.
        var tail: String
    }

    public init(base: String, managed: String?) {
        self.base = base
        self.managed = managed
    }

    public static func == (a: ConfigDocument, b: ConfigDocument) -> Bool { a.base == b.base && a.managed == b.managed }

    static func eol(of text: String) -> String { text.contains("\r\n") ? "\r\n" : "\n" }

    private static func stripped(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Lines with their own terminators ("\n", "\r\n" or none on a last line), split on bytes so that a
    /// combining mark right after a newline can't hide it.
    private static func segments(_ text: String) -> [(content: String, term: String)] {
        var out: [(String, String)] = []
        let bytes = Array(text.utf8)
        var from = 0
        for i in bytes.indices where bytes[i] == 0x0A {
            let crlf = i > from && bytes[i - 1] == 0x0D
            out.append((String(decoding: bytes[from..<(crlf ? i - 1 : i)], as: UTF8.self), crlf ? "\r\n" : "\n"))
            from = i + 1
        }
        if from < bytes.count { out.append((String(decoding: bytes[from...], as: UTF8.self), "")) }
        return out
    }

    public enum ParseError: Error, Equatable, Sendable {
        /// Not exactly one start marker followed by exactly one end marker (or neither).
        case oddMarkers
    }

    /// Splits off the managed block. Zero markers → no block; exactly one start marker then one
    /// end marker → the block; anything else throws (never guess what is the app's text).
    /// Text after the end marker is kept in `base`; `replacingManaged` leaves it where it was.
    public static func parse(_ text: String) throws -> ConfigDocument {
        let segs = segments(text)
        let starts = segs.indices.filter { stripped(segs[$0].content) == startMarker }
        let ends = segs.indices.filter { stripped(segs[$0].content) == endMarker }
        func raw(_ r: Range<Int>) -> String { segs[r].map { $0.content + $0.term }.joined() }
        if starts.isEmpty && ends.isEmpty {
            var doc = ConfigDocument(base: text, managed: nil)
            doc.raw = Raw(original: text, base: text, managed: nil, head: text, startLine: "", managedRaw: "", endLine: "", tail: "")
            return doc
        }
        guard starts.count == 1, ends.count == 1, starts[0] < ends[0] else { throw ParseError.oddMarkers }
        let start = starts[0], end = ends[0]
        let eol = eol(of: text)
        let before = raw(0..<start)
        let after = raw((end + 1)..<segs.count)
        let managed = segs[(start + 1)..<end].map { $0.content + eol }.joined()
        var base = normalizedBase(before, eol: eol)
        if !after.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            base = normalizedBase(base + (base.isEmpty ? "" : eol) + after, eol: eol)
        }
        var doc = ConfigDocument(base: base, managed: managed)
        doc.raw = Raw(original: text, base: base, managed: managed, head: before,
                      startLine: segs[start].content + segs[start].term,
                      managedRaw: raw((start + 1)..<end),
                      endLine: segs[end].content + segs[end].term, tail: after)
        return doc
    }

    /// Trailing blank lines go, the last real line is kept as it is and ends with one newline.
    /// The start of the text is never touched.
    private static func normalizedBase(_ s: String, eol: String) -> String {
        var segs = segments(s)
        while let last = segs.last, stripped(last.content).isEmpty { segs.removeLast() }
        guard !segs.isEmpty else { return "" }
        return segs.map { $0.content + ($0.term.isEmpty ? eol : $0.term) }.joined()
    }

    /// base (trailing blank lines dropped, one newline kept) + blank line + markers around `managed`.
    /// Line endings follow the base (CRLF in, CRLF out). A parsed document that was not changed renders
    /// exactly the text it was parsed from.
    public func render() -> String {
        if let raw, raw.base == base, raw.managed == managed { return raw.original }
        let eol = Self.eol(of: base)
        let head = Self.normalizedBase(base, eol: eol)
        guard let managed else { return head }
        var body = managed
        // utf8 check: Swift treats "\r\n" as one Character, so hasSuffix("\n") is false for CRLF.
        if let last = body.utf8.last, last != 0x0A { body += eol }
        let prefix = head.isEmpty ? "" : head + eol
        return prefix + Self.startMarker + eol + body + Self.endMarker + eol
    }

    /// The file with only the block swapped. Everything outside it stays byte for byte, including where
    /// it sits (text after the end marker stays after it). No block yet: one is added at the end.
    public func replacingManaged(_ new: String) -> String {
        guard let raw else { return ConfigDocument(base: base, managed: new).render() }
        if raw.managed == nil {
            // No block: the file as it is, a line end if it lacked one, a blank line, the block.
            let eol = Self.eol(of: raw.original)
            var out = raw.original
            if let last = out.utf8.last, last != 0x0A { out += eol }
            let hasBlankLine = Self.segments(out).last.map { Self.stripped($0.content).isEmpty } ?? true
            if !hasBlankLine { out += eol }
            return out + Self.block(new, eol: eol)
        }
        if new == raw.managed { return raw.original }
        let eol = raw.startLine.hasSuffix("\r\n") ? "\r\n" : "\n"
        return raw.head + raw.startLine + Self.body(new, eol: eol) + raw.endLine + raw.tail
    }

    /// The file with only the base replaced. The managed block (markers, body, line endings) stays
    /// byte for byte. If `newBase` matches `base`, the original file comes back byte for byte.
    public func replacingBase(_ newBase: String) -> String {
        guard let raw else { return ConfigDocument(base: newBase, managed: managed).render() }
        if newBase == raw.base { return raw.original }
        guard raw.managed != nil else { return newBase }
        let eol = raw.startLine.hasSuffix("\r\n") ? "\r\n" : Self.eol(of: newBase)
        let head = Self.normalizedBase(newBase, eol: eol)
        let prefix = head.isEmpty ? "" : head + eol
        // Non-whitespace text after the end marker was folded into `base`, so don't duplicate it.
        let tail = raw.tail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? raw.tail : ""
        return prefix + raw.startLine + raw.managedRaw + raw.endLine + tail
    }

    private static func body(_ text: String, eol: String) -> String {
        segments(text).map { $0.content + eol }.joined()
    }

    private static func block(_ text: String, eol: String) -> String {
        startMarker + eol + body(text, eol: eol) + endMarker + eol
    }

    private static func isHeader(_ line: String) -> Bool {
        stripped(line).hasPrefix("[")
    }

    private static func isComment(_ line: String) -> Bool {
        stripped(line).hasPrefix("#")
    }

    /// Cuts `[workspace-to-monitor-force-assignment]` and `[gaps]` (header line through the line
    /// before the next line starting with `[`), verbatim, in original order. Comment lines right
    /// before the next table stay in the base. Dotted `gaps.*` keys at the top level stay too.
    public static func extractSetupTables(from base: String) -> (base: String, setupText: String, notes: [String]) {
        let lines = base.components(separatedBy: "\n")
        let eol = eol(of: base)
        var kept: [String] = []
        var moved: [String] = []
        var notes: [String] = []
        var seenHeader = false
        var i = 0
        while i < lines.count {
            let line = lines[i]
            if isHeader(line) {
                seenHeader = true
                if stripped(line).wholeMatch(of: /\[(?:gaps|workspace-to-monitor-force-assignment)\]\s*(?:#.*)?/) != nil {
                    var j = i + 1
                    while j < lines.count && !isHeader(lines[j]) { j += 1 }
                    var block = Array(lines[i..<j])
                    // Give trailing comment lines back: they describe the next table.
                    var giveBack: [String] = []
                    while let last = block.last, block.count > 1, isComment(last) {
                        giveBack.insert(block.removeLast(), at: 0)
                    }
                    // The very last "line" of a file ending in newline is an empty string, not a blank line.
                    var tail: [String] = []
                    if j == lines.count, let last = block.last, last.isEmpty, block.count > 1 {
                        tail = [block.removeLast()]
                    }
                    moved.append(contentsOf: block)
                    kept.append(contentsOf: giveBack)
                    kept.append(contentsOf: tail)
                    i = j
                    continue
                }
            } else if !seenHeader, stripped(line).hasPrefix("gaps."), !notes.contains(dottedNote) {
                notes.append(dottedNote)
            }
            kept.append(line)
            i += 1
        }
        // Something was cut and the line before it had no newline of its own: give it one.
        if !moved.isEmpty, let last = kept.last, !last.isEmpty { kept.append("") }
        let setupText = moved.map { ($0.hasSuffix("\r") ? String($0.dropLast()) : $0) + eol }.joined()
        return (kept.joined(separator: "\n"), setupText, notes)
    }

    private static let dottedNote = "gaps written as dotted keys; left in base"

    // MARK: Merging moved tables into a setup's block

    public struct MergeConflict: Error, Equatable, Sendable {
        /// e.g. `[gaps] inner.horizontal`
        public let keys: [String]
    }

    private static func tableName(_ line: String) -> String? {
        stripped(line).firstMatch(of: /^\[([^\[\]]+)\]/).map { String($0.1) }
    }

    private static func keyName(_ line: String) -> String? {
        let t = stripped(line)
        guard !t.isEmpty, !t.hasPrefix("#"), let eq = t.firstIndex(of: "=") else { return nil }
        return t[..<eq].trimmingCharacters(in: .whitespaces)
    }

    /// Puts tables cut from the base into a setup's block. A table the block lacks is appended whole;
    /// one it has gets the missing keys. A key both define is never guessed at: it comes back as a conflict.
    public static func merge(moved: String, into managed: String) -> Result<String, MergeConflict> {
        let eol = eol(of: managed.isEmpty ? moved : managed)
        func lines(_ t: String) -> [String] {
            var ls = t.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
            if ls.last == "" { ls.removeLast() }
            return ls
        }
        var out = lines(managed)
        var conflicts: [String] = []
        // sections of the moved text
        var sections: [(name: String, header: String, body: [String])] = []
        for l in lines(moved) {
            if let n = tableName(l) { sections.append((n, l, [])) }
            else if !sections.isEmpty { sections[sections.count - 1].body.append(l) }
        }
        for sec in sections {
            if let start = out.firstIndex(where: { tableName($0) == sec.name }) {
                var end = start + 1
                while end < out.count, tableName(out[end]) == nil { end += 1 }
                // A key the setup already has with the same value is a duplicate, not a clash: after an
                // Undo past adoption the config holds the very tables the setup keeps.
                func value(_ l: String) -> String {
                    guard let eq = l.firstIndex(of: "=") else { return "" }
                    return stripped(String(l[l.index(after: eq)...])).filter { !$0.isWhitespace }
                }
                var have: [String: String] = [:]
                for l in out[(start + 1)..<end] { if let k = keyName(l) { have[k] = value(l) } }
                var add: [String] = []
                for l in sec.body {
                    guard let k = keyName(l) else { if !stripped(l).isEmpty { add.append(l) }; continue }
                    if let old = have[k] {
                        if old != value(l) { conflicts.append("[\(sec.name)] \(k)") }
                    } else { add.append(l) }
                }
                // after the last non-blank line of the section
                var at = end
                while at > start + 1, stripped(out[at - 1]).isEmpty { at -= 1 }
                out.insert(contentsOf: add, at: at)
            } else {
                if let last = out.last, !stripped(last).isEmpty { out.append("") }
                out.append(sec.header)
                var body = sec.body
                while let last = body.last, stripped(last).isEmpty { body.removeLast() }
                out.append(contentsOf: body)
            }
        }
        if !conflicts.isEmpty { return .failure(MergeConflict(keys: conflicts)) }
        return .success(out.map { $0 + eol }.joined())
    }

    /// Table headers in `text`, as written: `[gaps]`.
    public static func tableHeaders(in text: String) -> [String] {
        text.components(separatedBy: "\n").compactMap { tableName($0).map { "[\($0)]" } }
    }
}
