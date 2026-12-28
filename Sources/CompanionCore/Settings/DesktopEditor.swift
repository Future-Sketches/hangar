import Foundation

public enum DesktopEditError: Error, Equatable, Sendable {
    case invalidName(String)
    case duplicateName(String)
    case notFound(String)
    case cannotRemoveLast
    case requiresConfigVersion2

    public var message: String {
        switch self {
        case .invalidName(let why): why
        case .duplicateName(let name): "Desktop \"\(name)\" already exists."
        case .notFound(let name): "Desktop \"\(name)\" wasn't found in persistent-workspaces."
        case .cannotRemoveLast: "Can't remove the last remaining desktop."
        case .requiresConfigVersion2:
            "Adding persistent desktops requires `config-version = 2` in your AeroSpace config."
        }
    }
}

/// Pure, comment-preserving TOML editor for AeroSpace desktops (`persistent-workspaces`,
/// `[workspace-to-monitor-force-assignment]`, and targeted rename updates in bindings / app rules).
public enum DesktopConfig {
    /// Exact reserved workspace names enforced by AeroSpace `WorkspaceName.parse` (v0.21.3-Beta).
    private static let reservedNames: Set<String> = [
        "focused", "non-focused",
        "visible", "invisible", "non-visible",
        "active", "non-active", "inactive",
        "back-and-forth", "back_and_forth", "previous",
        "prev", "next",
        "monitor", "workspace",
        "monitors", "workspaces",
        "all", "none",
        "mouse", "target",
    ]

    /// Validates a candidate desktop name using AeroSpace 0.21.3's exact `WorkspaceName` rules.
    public static func validateName(_ raw: String, existing: Set<String>) -> Result<String, DesktopEditError> {
        if raw.isEmpty {
            return .failure(.invalidName("Enter a desktop name."))
        }
        if raw.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
            return .failure(.invalidName("Desktop names can't contain spaces."))
        }
        if raw.contains(",") {
            return .failure(.invalidName("Desktop names can't contain commas."))
        }
        if raw.hasPrefix("-") {
            return .failure(.invalidName("Desktop names can't start with a dash (-)."))
        }
        if raw.hasPrefix("_") {
            return .failure(.invalidName("Desktop names can't start with an underscore (_)."))
        }
        if reservedNames.contains(raw) {
            return .failure(.invalidName("\"\(raw)\" is a reserved AeroSpace name."))
        }
        if existing.contains(raw) {
            return .failure(.duplicateName(raw))
        }
        return .success(raw)
    }

    /// Suggests the next unused numeric desktop name (e.g. "7" when "1"..."6" exist).
    public static func suggestNextName(existing: [String]) -> String {
        let used = Set(existing)
        let maxNum = existing.compactMap { Int($0) }.filter { $0 > 0 }.max() ?? 0
        var candidate = max(1, maxNum + 1)
        while used.contains(String(candidate)) { candidate += 1 }
        return String(candidate)
    }

    /// Parses `persistent-workspaces = [...]` preserving declared order.
    public static func parsePersistentWorkspaces(in baseText: String) -> [String] {
        guard let loc = findPersistentWorkspaces(in: TOMLLines.split(baseText)) else { return [] }
        return loc.names
    }

    /// Appends `name` to `persistent-workspaces` while preserving formatting, quote style, and comments.
    public static func add(name: String, to baseText: String) -> Result<String, DesktopEditError> {
        var lines = TOMLLines.split(baseText)
        let eol = ConfigDocument.eol(of: baseText)
        let loc = findPersistentWorkspaces(in: lines)
        let existing = Set(loc?.names ?? [])
        switch validateName(name, existing: existing) {
        case .failure(let err): return .failure(err)
        case .success: break
        }

        if let loc {
            let quoted = quoteWorkspace(name, preferDouble: loc.usesDoubleQuotes)
            if loc.startLine == loc.endLine {
                let line = lines[loc.startLine].content
                if let closeIdx = closingBracketIndex(in: line) {
                    let before = String(line[..<closeIdx])
                    let after = String(line[closeIdx...])
                    let trimmedBefore = before.trimmingCharacters(in: .whitespaces)
                    let needsComma = !trimmedBefore.hasSuffix("[") && !trimmedBefore.hasSuffix(",")
                    let insert = (needsComma ? ", " : "") + quoted
                    lines[loc.startLine].content = before + insert + after
                    return .success(TOMLLines.join(lines))
                }
            } else {
                // Multi-line array: insert an indented line right before the closing `]` line.
                let indent = itemIndentation(in: lines, start: loc.startLine, end: loc.endLine)
                // Ensure the previous last item line ends with a comma before any inline comment.
                if let prevItem = lastItemLine(in: lines, start: loc.startLine, end: loc.endLine) {
                    lines[prevItem].content = ensureTrailingComma(in: lines[prevItem].content)
                }
                lines.insert((indent + quoted + ",", eol), at: loc.endLine)
                return .success(TOMLLines.join(lines))
            }
        }

        // No `persistent-workspaces` key yet: requires `config-version = 2`.
        guard let cvIdx = configVersion2Line(in: lines) else {
            return .failure(.requiresConfigVersion2)
        }
        let quoted = quoteWorkspace(name, preferDouble: false)
        if lines[cvIdx].term.isEmpty { lines[cvIdx].term = eol }
        lines.insert(("persistent-workspaces = [\(quoted)]", eol), at: cvIdx + 1)
        return .success(TOMLLines.join(lines))
    }

    /// Removes `name` from `persistent-workspaces`, refusing to delete the very last persistent desktop.
    public static func remove(name: String, from baseText: String) -> Result<String, DesktopEditError> {
        var lines = TOMLLines.split(baseText)
        guard let loc = findPersistentWorkspaces(in: lines) else {
            return .failure(.notFound(name))
        }
        guard loc.names.contains(name) else {
            return .failure(.notFound(name))
        }
        guard loc.names.count > 1 else {
            return .failure(.cannotRemoveLast)
        }
        let remaining = loc.names.filter { $0 != name }

        if loc.startLine == loc.endLine {
            let line = lines[loc.startLine].content
            guard let openIdx = line.firstIndex(of: "["),
                  let closeIdx = closingBracketIndex(in: line),
                  openIdx < closeIdx
            else { return .failure(.notFound(name)) }
            let formatted = remaining.map { quoteWorkspace($0, preferDouble: loc.usesDoubleQuotes) }.joined(separator: ", ")
            let prefix = String(line[...openIdx])
            let suffix = String(line[closeIdx...])
            lines[loc.startLine].content = prefix + formatted + suffix
            return .success(TOMLLines.join(lines))
        }

        // Multi-line array: remove the exact element token (or whole line if it only holds that element).
        for idx in (loc.startLine + 1)..<loc.endLine {
            let content = lines[idx].content
            let code = ShortcutConfig.stripInlineComment(content)
            let strings = ShortcutConfig.extractTOMLStrings(from: code)
            if strings == [name] {
                lines.remove(at: idx)
                return .success(TOMLLines.join(lines))
            }
            if strings.contains(name) {
                lines[idx].content = removeNameFromInlineSegment(name, in: content, preferDouble: loc.usesDoubleQuotes)
                return .success(TOMLLines.join(lines))
            }
        }
        return .failure(.notFound(name))
    }

    /// Renames desktop `oldName` to `newName` across `persistent-workspaces`, any inline
    /// `[workspace-to-monitor-force-assignment]` table in `baseText`, simple `[[on-window-detected]]`
    /// rules, and matching `[mode.*.binding]` workspace commands. Preserves comments & custom rules.
    public static func rename(
        from oldName: String,
        to newName: String,
        in baseText: String
    ) -> Result<(text: String, updatedBindings: Int, updatedRules: Int), DesktopEditError> {
        let existing = Set(parsePersistentWorkspaces(in: baseText))
        var checkExisting = existing
        checkExisting.remove(oldName)
        switch validateName(newName, existing: checkExisting) {
        case .failure(let err): return .failure(err)
        case .success: break
        }
        if oldName == newName {
            return .success((baseText, 0, 0))
        }

        var text = baseText
        // 1. Update `persistent-workspaces` entry if present.
        if existing.contains(oldName) {
            text = replaceNameInPersistentWorkspaces(from: oldName, to: newName, in: text)
        }

        // 2. Update any `[workspace-to-monitor-force-assignment]` key in `baseText`.
        text = renameMonitorAssignment(from: oldName, to: newName, in: text)

        // 3. Update simple `[[on-window-detected]]` rules targeting `oldName`.
        let ruleEntries = AppRulesConfig.parse(baseText: text)
        var ruleEdits: [AppRuleEdit] = []
        for entry in ruleEntries {
            if case .managed(let rule) = entry, rule.action == .desktop(oldName) {
                ruleEdits.append(.update(id: rule.id, action: .desktop(newName)))
            }
        }
        if !ruleEdits.isEmpty, case .success(let updated) = AppRulesConfig.applying(ruleEdits, to: text) {
            text = updated
        }

        // 4. Update `[mode.*.binding]` lines referencing `workspace <oldName>` or `move-node-to-workspace ... <oldName>`.
        let (reboundText, bindingCount) = renameWorkspaceInBindings(from: oldName, to: newName, in: text)
        text = reboundText

        return .success((text, bindingCount, ruleEdits.count))
    }

    /// Rewrites the target of simple `[[on-window-detected]]` rules with a whole `old → new` mapping at
    /// once (reordering desktops), so a swap never collapses two desktops into one name. Bindings,
    /// `persistent-workspaces`, force assignments and rules Hangar doesn't understand stay untouched.
    public static func remapAppRuleTargets(
        _ mapping: [String: String],
        in baseText: String
    ) -> (text: String, updatedRules: Int) {
        var lines = TOMLLines.split(baseText)
        var count = 0
        for entry in AppRulesConfig.parse(baseText: baseText) {
            guard case .managed(let rule) = entry, case .desktop(let old) = rule.action,
                  let new = mapping[old], new != old,
                  let eqIdx = lines[rule.runLineIndex].content.firstIndex(of: "=")
            else { continue }
            let line = lines[rule.runLineIndex].content
            let (rhs, changed) = rewriteWorkspaceCommands(in: String(line[line.index(after: eqIdx)...]), from: old, to: new)
            guard changed else { continue }
            lines[rule.runLineIndex].content = String(line[...eqIdx]) + rhs
            count += 1
        }
        return (count == 0 ? baseText : TOMLLines.join(lines), count)
    }

    // MARK: [workspace-to-monitor-force-assignment] helpers

    /// Whether `text` (managed block or base) contains a force-assignment entry for `desktop`.
    public static func isForceAssigned(_ desktop: String, in text: String) -> Bool {
        let lines = TOMLLines.split(text)
        guard let range = forceAssignmentTableRange(in: lines) else { return false }
        return findForceAssignmentLine(for: desktop, in: lines, range: range) != nil
    }

    /// Sets or updates `desktop`'s screen assignment inside `[workspace-to-monitor-force-assignment]`
    /// with a `'main'` fallback (per `docs/design.md` Decision 3). Preserves comments and other keys.
    public static func assignMonitor(
        desktop: String,
        monitorName: String,
        isMain: Bool,
        in text: String
    ) -> String {
        var lines = TOMLLines.split(text)
        let eol = ConfigDocument.eol(of: text)
        let key = formatTableKey(desktop)
        let value = formatMonitorValue(monitorName: monitorName, isMain: isMain)

        if let range = forceAssignmentTableRange(in: lines) {
            if let existingIdx = findForceAssignmentLine(for: desktop, in: lines, range: range) {
                lines[existingIdx].content = replaceRHS(in: lines[existingIdx].content, newValue: value)
                return TOMLLines.join(lines)
            }
            // Insert right after the last non-blank line in the table.
            var insertAt = range.upperBound
            while insertAt > range.lowerBound + 1,
                  lines[insertAt - 1].content.trimmingCharacters(in: .whitespaces).isEmpty {
                insertAt -= 1
            }
            if insertAt > 0, lines[insertAt - 1].term.isEmpty { lines[insertAt - 1].term = eol }
            lines.insert(("\(key) = \(value)", eol), at: insertAt)
            return TOMLLines.join(lines)
        }

        // No `[workspace-to-monitor-force-assignment]` table yet: append cleanly.
        if let last = lines.last, last.term.isEmpty { lines[lines.count - 1].term = eol }
        if let last = lines.last, !last.content.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.append(("", eol))
        }
        lines.append(("[workspace-to-monitor-force-assignment]", eol))
        lines.append(("\(key) = \(value)", eol))
        return TOMLLines.join(lines)
    }

    /// Removes `desktop`'s line from `[workspace-to-monitor-force-assignment]` if present.
    public static func removeMonitorAssignment(desktop: String, from text: String) -> String {
        var lines = TOMLLines.split(text)
        guard let range = forceAssignmentTableRange(in: lines),
              let idx = findForceAssignmentLine(for: desktop, in: lines, range: range)
        else { return text }
        lines.remove(at: idx)
        return TOMLLines.join(lines)
    }

    /// Renames `oldName` → `newName` inside `[workspace-to-monitor-force-assignment]` if present.
    public static func renameMonitorAssignment(from oldName: String, to newName: String, in text: String) -> String {
        var lines = TOMLLines.split(text)
        guard let range = forceAssignmentTableRange(in: lines),
              let idx = findForceAssignmentLine(for: oldName, in: lines, range: range),
              let eqIdx = lines[idx].content.firstIndex(of: "=")
        else { return text }
        let line = lines[idx].content
        let leadingWS = line.prefix(while: { $0 == " " || $0 == "\t" })
        let rhs = String(line[eqIdx...])
        lines[idx].content = String(leadingWS) + formatTableKey(newName) + " " + rhs
        return TOMLLines.join(lines)
    }

    // MARK: Internals

    private struct PersistentLocation {
        let startLine: Int
        let endLine: Int
        let names: [String]
        let usesDoubleQuotes: Bool
    }

    private static func findPersistentWorkspaces(in lines: [(content: String, term: String)]) -> PersistentLocation? {
        var inTopLevel = true
        var i = 0
        while i < lines.count {
            let trimmed = lines[i].content.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") { inTopLevel = false; i += 1; continue }
            guard inTopLevel, !trimmed.hasPrefix("#") else { i += 1; continue }
            guard let eqIdx = trimmed.firstIndex(of: "=") else { i += 1; continue }
            let key = trimmed[..<eqIdx].trimmingCharacters(in: .whitespaces)
            guard key == "persistent-workspaces" else { i += 1; continue }

            let rhs = String(trimmed[trimmed.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
            guard rhs.hasPrefix("[") else { i += 1; continue }
            var end = i
            var bodyParts: [String] = []
            while end < lines.count {
                let code = ShortcutConfig.stripInlineComment(lines[end].content)
                bodyParts.append(code)
                if closingBracketIndex(in: code) != nil { break }
                end += 1
            }
            guard end < lines.count else { return nil }
            let joined = bodyParts.joined(separator: "\n")
            guard let open = joined.firstIndex(of: "["), let close = joined.lastIndex(of: "]"), open < close else {
                return nil
            }
            let inner = String(joined[joined.index(after: open)..<close])
            let names = ShortcutConfig.extractTOMLStrings(from: inner)
            let usesDouble = inner.contains("\"") && !inner.contains("'")
            return PersistentLocation(startLine: i, endLine: end, names: names, usesDoubleQuotes: usesDouble)
        }
        return nil
    }

    private static func configVersion2Line(in lines: [(content: String, term: String)]) -> Int? {
        for (i, line) in lines.enumerated() {
            let trimmed = line.content.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") { break }
            if trimmed.hasPrefix("#") { continue }
            let code = ShortcutConfig.stripInlineComment(trimmed).trimmingCharacters(in: .whitespaces)
            if code.wholeMatch(of: /config-version\s*=\s*2/) != nil { return i }
        }
        return nil
    }

    private static func quoteWorkspace(_ name: String, preferDouble: Bool) -> String {
        if preferDouble || name.contains("'") {
            let escaped = name.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
            return "\"\(escaped)\""
        }
        return "'\(name)'"
    }

    private static func formatTableKey(_ name: String) -> String {
        if name.wholeMatch(of: /[A-Za-z0-9_-]+/) != nil { return name }
        return quoteWorkspace(name, preferDouble: false)
    }

    private static func formatMonitorValue(monitorName: String, isMain: Bool) -> String {
        if isMain { return "'main'" }
        if monitorName.lowercased().contains("built-in") { return "['built-in', 'main']" }
        return "[\(ShortcutConfig.tomlString(monitorName)), 'main']"
    }

    private static func closingBracketIndex(in line: String) -> String.Index? {
        var inSingle = false
        var inDouble = false
        var escaped = false
        for i in line.indices {
            let ch = line[i]
            if escaped { escaped = false; continue }
            if inDouble {
                if ch == "\\" { escaped = true } else if ch == "\"" { inDouble = false }
                continue
            }
            if inSingle {
                if ch == "'" { inSingle = false }
                continue
            }
            if ch == "#" { break }
            if ch == "'" { inSingle = true }
            else if ch == "\"" { inDouble = true }
            else if ch == "]" { return i }
        }
        return nil
    }

    private static func itemIndentation(in lines: [(content: String, term: String)], start: Int, end: Int) -> String {
        for idx in (start + 1)..<end {
            let content = lines[idx].content
            let trimmed = content.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty && !trimmed.hasPrefix("#") {
                return String(content.prefix(while: { $0 == " " || $0 == "\t" }))
            }
        }
        return "  "
    }

    private static func lastItemLine(in lines: [(content: String, term: String)], start: Int, end: Int) -> Int? {
        for idx in stride(from: end - 1, through: start + 1, by: -1) {
            let code = ShortcutConfig.stripInlineComment(lines[idx].content).trimmingCharacters(in: .whitespaces)
            if !code.isEmpty { return idx }
        }
        return nil
    }

    private static func ensureTrailingComma(in line: String) -> String {
        let code = ShortcutConfig.stripInlineComment(line)
        let trimmed = code.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix(",") || trimmed.hasSuffix("[") { return line }
        let comment = String(line.dropFirst(code.count))
        let trimmedEnd = code.replacingOccurrences(of: #"[ \t]+$"#, with: "", options: .regularExpression)
        let trailingWS = String(code.dropFirst(trimmedEnd.count))
        return trimmedEnd + "," + trailingWS + comment
    }

    private static func removeNameFromInlineSegment(_ name: String, in line: String, preferDouble: Bool) -> String {
        let code = ShortcutConfig.stripInlineComment(line)
        let comment = String(line.dropFirst(code.count))
        let indent = String(code.prefix(while: { $0 == " " || $0 == "\t" }))
        let hadTrailingComma = code.trimmingCharacters(in: .whitespaces).hasSuffix(",")
        let kept = ShortcutConfig.extractTOMLStrings(from: code).filter { $0 != name }
        let body = kept.map { quoteWorkspace($0, preferDouble: preferDouble) }.joined(separator: ", ")
        return indent + body + (hadTrailingComma && !body.isEmpty ? "," : "") + comment
    }

    private static func replaceNameInPersistentWorkspaces(from oldName: String, to newName: String, in baseText: String) -> String {
        var lines = TOMLLines.split(baseText)
        guard let loc = findPersistentWorkspaces(in: lines) else { return baseText }
        for idx in loc.startLine...loc.endLine {
            lines[idx].content = replaceQuotedToken(in: lines[idx].content, from: oldName, to: newName, preferDouble: loc.usesDoubleQuotes)
        }
        return TOMLLines.join(lines)
    }

    private static func replaceQuotedToken(in line: String, from oldName: String, to newName: String, preferDouble: Bool) -> String {
        let code = ShortcutConfig.stripInlineComment(line)
        let comment = String(line.dropFirst(code.count))
        var out = ""
        var i = code.startIndex
        while i < code.endIndex {
            let ch = code[i]
            if ch == "'" || ch == "\"" {
                let quote = ch
                var j = code.index(after: i)
                var value = ""
                var escaped = false
                while j < code.endIndex {
                    let c = code[j]
                    if quote == "\"" && escaped {
                        value.append(c)
                        escaped = false
                    } else if quote == "\"" && c == "\\" {
                        escaped = true
                    } else if c == quote {
                        break
                    } else {
                        value.append(c)
                    }
                    j = code.index(after: j)
                }
                if j < code.endIndex {
                    if value == oldName {
                        out.append(quoteWorkspace(newName, preferDouble: quote == "\"" || preferDouble))
                    } else {
                        out.append(contentsOf: code[i...j])
                    }
                    i = code.index(after: j)
                    continue
                }
            }
            out.append(ch)
            i = code.index(after: i)
        }
        return out + comment
    }

    private static func forceAssignmentTableRange(in lines: [(content: String, term: String)]) -> Range<Int>? {
        for i in lines.indices {
            let trimmed = lines[i].content.trimmingCharacters(in: .whitespaces)
            if trimmed.wholeMatch(of: /\[\s*workspace-to-monitor-force-assignment\s*\]\s*(?:#.*)?/) != nil {
                var j = i + 1
                while j < lines.count {
                    let t = lines[j].content.trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix("[") { break }
                    j += 1
                }
                return i..<j
            }
        }
        return nil
    }

    private static func findForceAssignmentLine(
        for desktop: String,
        in lines: [(content: String, term: String)],
        range: Range<Int>
    ) -> Int? {
        for i in (range.lowerBound + 1)..<range.upperBound {
            let trimmed = lines[i].content.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            guard let eqIdx = trimmed.firstIndex(of: "=") else { continue }
            let rawKey = trimmed[..<eqIdx].trimmingCharacters(in: .whitespaces)
            if unquoteKey(rawKey) == desktop { return i }
        }
        return nil
    }

    private static func unquoteKey(_ raw: String) -> String {
        if (raw.hasPrefix("'") && raw.hasSuffix("'")) || (raw.hasPrefix("\"") && raw.hasSuffix("\"")), raw.count >= 2 {
            return String(raw.dropFirst().dropLast())
        }
        return raw
    }

    private static func replaceRHS(in line: String, newValue: String) -> String {
        guard let eqIdx = line.firstIndex(of: "=") else { return line }
        let prefix = String(line[...eqIdx])
        let rhs = String(line[line.index(after: eqIdx)...])
        let leadingWS = rhs.prefix(while: { $0 == " " || $0 == "\t" })
        let code = ShortcutConfig.stripInlineComment(rhs)
        let comment = String(rhs.dropFirst(code.count))
        let commentPrefix = comment.isEmpty ? "" : " "
        return prefix + String(leadingWS) + newValue + commentPrefix + comment
    }

    private static func renameWorkspaceInBindings(
        from oldName: String,
        to newName: String,
        in baseText: String
    ) -> (String, Int) {
        var lines = TOMLLines.split(baseText)
        var inBindingTable = false
        var count = 0

        for i in lines.indices {
            let trimmed = lines[i].content.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") {
                inBindingTable = trimmed.wholeMatch(of: /\[\s*mode\.[^\[\]\s]+\.binding\s*\]\s*(?:#.*)?/) != nil
                continue
            }
            guard inBindingTable, !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            guard let eqIdx = lines[i].content.firstIndex(of: "=") else { continue }
            let prefix = String(lines[i].content[...eqIdx])
            let rhs = String(lines[i].content[lines[i].content.index(after: eqIdx)...])
            let (newRHS, changed) = rewriteWorkspaceCommands(in: rhs, from: oldName, to: newName)
            if changed {
                lines[i].content = prefix + newRHS
                count += 1
            }
        }
        return (TOMLLines.join(lines), count)
    }

    private static func rewriteWorkspaceCommands(in rhs: String, from oldName: String, to newName: String) -> (String, Bool) {
        let code = ShortcutConfig.stripInlineComment(rhs)
        let comment = String(rhs.dropFirst(code.count))
        var out = ""
        var changed = false
        var i = code.startIndex
        while i < code.endIndex {
            let ch = code[i]
            if ch == "'" || ch == "\"" {
                let quote = ch
                var j = code.index(after: i)
                var value = ""
                var escaped = false
                while j < code.endIndex {
                    let c = code[j]
                    if quote == "\"" && escaped {
                        value.append(c); escaped = false
                    } else if quote == "\"" && c == "\\" {
                        escaped = true
                    } else if c == quote {
                        break
                    } else {
                        value.append(c)
                    }
                    j = code.index(after: j)
                }
                if j < code.endIndex {
                    if let rewritten = rewriteCommandString(value, from: oldName, to: newName) {
                        out.append(quoteWorkspace(rewritten, preferDouble: quote == "\""))
                        changed = true
                    } else {
                        out.append(contentsOf: code[i...j])
                    }
                    i = code.index(after: j)
                    continue
                }
            }
            out.append(ch)
            i = code.index(after: i)
        }
        return (out + comment, changed)
    }

    private static func rewriteCommandString(_ cmd: String, from oldName: String, to newName: String) -> String? {
        let tokens = cmd.split(whereSeparator: \.isWhitespace).map(String.init)
        guard tokens.count >= 2 else { return nil }
        if tokens[0] == "workspace" || tokens[0] == "move-node-to-workspace" {
            // Find the positional workspace argument (last non-flag token).
            if let lastIdx = tokens.indices.last, !tokens[lastIdx].hasPrefix("-"), tokens[lastIdx] == oldName {
                var updated = tokens
                updated[lastIdx] = newName
                return updated.joined(separator: " ")
            }
        }
        return nil
    }
}
