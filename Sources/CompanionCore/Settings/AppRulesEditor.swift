import Foundation

/// What a simple `[[on-window-detected]]` rule does for an app.
public enum AppRuleAction: Equatable, Hashable, Sendable {
    case desktop(String)
    case alwaysFloating

    public var tomlCommand: String {
        switch self {
        case .desktop(let ws): return "move-node-to-workspace \(ws)"
        case .alwaysFloating: return "layout floating"
        }
    }

    public var shortDescription: String {
        switch self {
        case .desktop(let ws): return "desktop \(ws)"
        case .alwaysFloating: return "always floating"
        }
    }
}

/// A simple `[[on-window-detected]]` rule that Hangar understands and can edit safely in-place.
public struct ManagedAppRule: Equatable, Sendable, Identifiable {
    public let id: String
    public let bundleId: String
    public let action: AppRuleAction
    /// 0-based line range of the `[[on-window-detected]]` block in the base text.
    public let lineRange: Range<Int>
    /// 0-based line index of the `run = ...` line inside `lineRange`.
    public let runLineIndex: Int
}

/// An `[[on-window-detected]]` rule with conditions or commands Hangar does not edit (e.g. title regex,
/// `check-further-callbacks`, multi-command `run`, `[on-window-detected.if]`). Always preserved verbatim.
public struct CustomAppRule: Equatable, Sendable, Identifiable {
    public let id: String
    public let bundleId: String?
    public let rawText: String
    public let summary: String
    public let lineRange: Range<Int>
}

public enum AppRuleEntry: Equatable, Sendable, Identifiable {
    case managed(ManagedAppRule)
    case custom(CustomAppRule)

    public var id: String {
        switch self {
        case .managed(let r): return r.id
        case .custom(let r): return r.id
        }
    }

    public var managed: ManagedAppRule? {
        if case .managed(let r) = self { return r }
        return nil
    }

    public var custom: CustomAppRule? {
        if case .custom(let r) = self { return r }
        return nil
    }
}

public enum AppRuleEdit: Equatable, Sendable {
    case update(id: String, action: AppRuleAction)
    case add(bundleId: String, action: AppRuleAction)
    case remove(id: String)
}

public enum AppRuleEditError: Error, Equatable, Sendable {
    case ruleNotFound(String)
    case emptyBundleId

    public var message: String {
        switch self {
        case .ruleNotFound:
            return "That app rule is no longer editable in your config. Reload settings and try again."
        case .emptyBundleId:
            return "Pick an app before adding a rule."
        }
    }
}

/// Parses and performs targeted, comment- and custom-rule-preserving edits on `[[on-window-detected]]` blocks.
public enum AppRulesConfig {
    /// Parses every `[[on-window-detected]]` block in `baseText`, separating simple editable rules
    /// from custom/unknown rules that must never be modified or lost.
    public static func parse(baseText: String) -> [AppRuleEntry] {
        let lines = TOMLLines.split(baseText)
        var out: [AppRuleEntry] = []
        var i = 0
        while i < lines.count {
            let trimmed = lines[i].content.trimmingCharacters(in: .whitespaces)
            guard isOnWindowDetectedHeader(trimmed) else { i += 1; continue }
            var j = i + 1
            var hasSubtable = false
            while j < lines.count {
                let t = lines[j].content.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("[") {
                    if isOnWindowDetectedSubtable(t) {
                        hasSubtable = true
                    } else {
                        break
                    }
                }
                j += 1
            }
            // Trim trailing blank lines and comments that describe the next block/table.
            var end = j
            while end > i + 1 {
                let t = lines[end - 1].content.trimmingCharacters(in: .whitespaces)
                if t.isEmpty || t.hasPrefix("#") { end -= 1 } else { break }
            }
            let blockRange = i..<end
            out.append(classifyBlock(lines: lines, range: blockRange, hasSubtable: hasSubtable))
            i = j
        }
        return out
    }

    /// Applies edits to managed rules in `baseText`. Custom rules, comments, unrelated tables, and
    /// line endings are preserved verbatim.
    public static func applying(_ edits: [AppRuleEdit], to baseText: String) -> Result<String, AppRuleEditError> {
        guard !edits.isEmpty else { return .success(baseText) }
        let entries = parse(baseText: baseText)
        let managed = entries.compactMap(\.managed)
        let managedById = Dictionary(uniqueKeysWithValues: managed.map { ($0.id, $0) })

        var updates: [String: AppRuleAction] = [:]
        var removals = Set<String>()
        var additions: [(bundleId: String, action: AppRuleAction)] = []

        for edit in edits {
            switch edit {
            case .update(let id, let action):
                guard managedById[id] != nil else { return .failure(.ruleNotFound(id)) }
                removals.remove(id)
                updates[id] = action
            case .remove(let id):
                guard managedById[id] != nil else { return .failure(.ruleNotFound(id)) }
                updates.removeValue(forKey: id)
                removals.insert(id)
            case .add(let rawBundleId, let action):
                let bundleId = rawBundleId.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !bundleId.isEmpty else { return .failure(.emptyBundleId) }
                // If an active managed rule already exists for this bundleId, update it in place;
                // never touch or overwrite a custom rule for the same bundleId.
                if let existing = managed.first(where: { $0.bundleId == bundleId && !removals.contains($0.id) }) {
                    updates[existing.id] = action
                } else if let idx = additions.firstIndex(where: { $0.bundleId == bundleId }) {
                    additions[idx].action = action
                } else {
                    additions.append((bundleId, action))
                }
            }
        }

        var lines = TOMLLines.split(baseText)
        let eol = ConfigDocument.eol(of: baseText)

        // 1. Update `run = ...` lines in-place (preserving indentation and any inline comment).
        for (id, action) in updates {
            guard let rule = managedById[id] else { continue }
            lines[rule.runLineIndex].content = replaceRunValue(in: lines[rule.runLineIndex].content, action: action)
        }

        // 2. Remove deleted managed blocks in descending line order.
        var deleteIndices = Set<Int>()
        for id in removals {
            guard let rule = managedById[id] else { continue }
            for idx in rule.lineRange { deleteIndices.insert(idx) }
        }
        for idx in deleteIndices.sorted(by: >) {
            lines.remove(at: idx)
        }

        // 3. Append new simple blocks at the end of `baseText`.
        for add in additions {
            if let last = lines.last, last.term.isEmpty { lines[lines.count - 1].term = eol }
            if let last = lines.last, !last.content.trimmingCharacters(in: .whitespaces).isEmpty {
                lines.append(("", eol))
            }
            for line in formattedBlockLines(bundleId: add.bundleId, action: add.action) {
                lines.append((line, eol))
            }
        }

        return .success(TOMLLines.join(lines))
    }

    /// Plain-language previews and exact before/after TOML lines for pending app rule edits.
    public static func preview(
        edits: [AppRuleEdit],
        entries: [AppRuleEntry],
        baseText: String,
        appNames: [String: String],
        snapshot: Snapshot?,
        desktopLabels: DesktopLabels = .empty
    ) -> [SettingChangePreview] {
        let managed = entries.compactMap(\.managed)
        let managedById = Dictionary(uniqueKeysWithValues: managed.map { ($0.id, $0) })
        let lines = TOMLLines.split(baseText)

        func appLabel(_ bundleId: String) -> String {
            if let name = appNames[bundleId], !name.isEmpty { return name }
            return bundleId.split(separator: ".").last.map(String.init) ?? bundleId
        }

        func screenSuffix(for action: AppRuleAction) -> String {
            guard case .desktop(let ws) = action, let snapshot, snapshot.screens.count > 1 else { return "" }
            let titles = MoveTargets.screenTitles(snapshot.screens)
            guard let screen = snapshot.screens.first(where: { $0.desktops.contains { $0.id == ws } }),
                  let name = titles[screen.id]
            else { return "" }
            return ", on \(name)"
        }

        func actionSentence(app: String, action: AppRuleAction, previous: AppRuleAction?) -> String {
            let prev = previous.map { " (was \($0.shortDescription))" } ?? ""
            switch action {
            case .desktop(let ws):
                let dest = desktopLabels.label(for: ws).map { "desktop \(ws) (\($0))" } ?? "desktop \(ws)"
                return "\(app) will open on \(dest)\(screenSuffix(for: action))\(prev)."
            case .alwaysFloating:
                return "\(app) will always open floating\(prev)."
            }
        }

        var out: [SettingChangePreview] = []
        for (idx, edit) in edits.enumerated() {
            switch edit {
            case .update(let id, let action):
                guard let rule = managedById[id] else { continue }
                let oldLine = lines[rule.runLineIndex].content
                let newLine = replaceRunValue(in: oldLine, action: action)
                out.append(SettingChangePreview(
                    id: "update:\(id)",
                    summary: actionSentence(app: appLabel(rule.bundleId), action: action, previous: rule.action),
                    beforeLines: [oldLine],
                    afterLines: [newLine]
                ))
            case .add(let bundleId, let action):
                if let existing = managed.first(where: { $0.bundleId == bundleId }) {
                    let oldLine = lines[existing.runLineIndex].content
                    let newLine = replaceRunValue(in: oldLine, action: action)
                    out.append(SettingChangePreview(
                        id: "add-update:\(bundleId)",
                        summary: actionSentence(app: appLabel(bundleId), action: action, previous: existing.action),
                        beforeLines: [oldLine],
                        afterLines: [newLine]
                    ))
                } else {
                    out.append(SettingChangePreview(
                        id: "add:\(idx):\(bundleId)",
                        summary: actionSentence(app: appLabel(bundleId), action: action, previous: nil),
                        beforeLines: [],
                        afterLines: formattedBlockLines(bundleId: bundleId, action: action)
                    ))
                }
            case .remove(let id):
                guard let rule = managedById[id] else { continue }
                let oldLines = rule.lineRange.map { lines[$0].content }
                out.append(SettingChangePreview(
                    id: "remove:\(id)",
                    summary: "\(appLabel(rule.bundleId)) will no longer have an automatic rule (was \(rule.action.shortDescription)).",
                    beforeLines: oldLines,
                    afterLines: []
                ))
            }
        }
        return out
    }

    // MARK: Internals

    private static func isOnWindowDetectedHeader(_ trimmed: String) -> Bool {
        trimmed.wholeMatch(of: /\[\[\s*on-window-detected\s*\]\]\s*(?:#.*)?/) != nil
    }

    private static func isOnWindowDetectedSubtable(_ trimmed: String) -> Bool {
        trimmed.wholeMatch(of: /\[\s*on-window-detected\.[A-Za-z0-9_.-]+\s*\]\s*(?:#.*)?/) != nil
    }

    private static func formattedBlockLines(bundleId: String, action: AppRuleAction) -> [String] {
        [
            "[[on-window-detected]]",
            "if.app-id = \(ShortcutConfig.tomlString(bundleId))",
            "run = \(ShortcutConfig.tomlString(action.tomlCommand))",
        ]
    }

    private static func classifyBlock(
        lines: [(content: String, term: String)],
        range: Range<Int>,
        hasSubtable: Bool
    ) -> AppRuleEntry {
        let start = range.lowerBound
        let rawText = range.map { lines[$0].content }.joined(separator: "\n")

        var bundleId: String?
        var runAction: AppRuleAction?
        var runLineIndex: Int?
        var hasUnknownOrComplex = hasSubtable
        var extraKeys: [String] = []

        var i = start + 1
        while i < range.upperBound {
            let line = lines[i].content
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            if trimmed.hasPrefix("[") {
                hasUnknownOrComplex = true
                i += 1
                continue
            }
            guard let eqIdx = line.firstIndex(of: "=") else {
                hasUnknownOrComplex = true
                i += 1
                continue
            }
            let key = line[..<eqIdx].trimmingCharacters(in: .whitespaces)
            let rhsRaw = String(line[line.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
            let rhsClean = ShortcutConfig.stripInlineComment(rhsRaw).trimmingCharacters(in: .whitespaces)

            // Multi-line array value inside `on-window-detected` -> always treat as custom.
            if rhsClean.hasPrefix("[") && !rhsClean.contains("]") {
                hasUnknownOrComplex = true
                while i + 1 < range.upperBound && !lines[i].content.contains("]") { i += 1 }
                i += 1
                continue
            }

            if key == "if.app-id" {
                let strings = ShortcutConfig.extractTOMLStrings(from: rhsClean)
                if bundleId == nil && strings.count == 1 && !strings[0].isEmpty {
                    bundleId = strings[0]
                } else {
                    hasUnknownOrComplex = true
                }
            } else if key == "run" {
                let strings = ShortcutConfig.extractTOMLStrings(from: rhsClean)
                if runAction == nil && strings.count == 1, let parsed = parseAction(strings[0]) {
                    runAction = parsed
                    runLineIndex = i
                } else {
                    hasUnknownOrComplex = true
                    extraKeys.append("run")
                }
            } else {
                hasUnknownOrComplex = true
                extraKeys.append(key)
                if key == "app-id", bundleId == nil {
                    let strings = ShortcutConfig.extractTOMLStrings(from: rhsClean)
                    if strings.count == 1 && !strings[0].isEmpty { bundleId = strings[0] }
                }
            }
            i += 1
        }

        if !hasUnknownOrComplex, let bundleId, let action = runAction, let runLineIndex {
            return .managed(ManagedAppRule(
                id: "rule:\(start)",
                bundleId: bundleId,
                action: action,
                lineRange: range,
                runLineIndex: runLineIndex
            ))
        }

        let summary = extraKeys.isEmpty
            ? "Custom rule (kept as written)"
            : "Custom rule (\(extraKeys.joined(separator: ", ")))"
        return .custom(CustomAppRule(
            id: "custom:\(start)",
            bundleId: bundleId,
            rawText: rawText,
            summary: summary,
            lineRange: range
        ))
    }

    private static func parseAction(_ command: String) -> AppRuleAction? {
        let tokens = command.split(whereSeparator: \.isWhitespace).map(String.init)
        if tokens == ["layout", "floating"] { return .alwaysFloating }
        if tokens.count == 2 && tokens[0] == "move-node-to-workspace" && !tokens[1].hasPrefix("--") {
            return .desktop(tokens[1])
        }
        return nil
    }

    private static func replaceRunValue(in line: String, action: AppRuleAction) -> String {
        guard let eqIdx = line.firstIndex(of: "=") else {
            return "run = \(ShortcutConfig.tomlString(action.tomlCommand))"
        }
        let prefix = String(line[...eqIdx])
        let rhs = String(line[line.index(after: eqIdx)...])
        let leadingWS = rhs.prefix(while: { $0 == " " || $0 == "\t" })
        let afterValue = trailingComment(in: rhs)
        return prefix + String(leadingWS) + ShortcutConfig.tomlString(action.tomlCommand) + afterValue
    }

    private static func trailingComment(in rhs: String) -> String {
        var inSingle = false
        var inDouble = false
        var escaped = false
        for i in rhs.indices {
            let ch = rhs[i]
            if escaped { escaped = false; continue }
            if inDouble {
                if ch == "\\" { escaped = true }
                else if ch == "\"" { inDouble = false }
                continue
            }
            if inSingle {
                if ch == "'" { inSingle = false }
                continue
            }
            if ch == "#" {
                // Keep whitespace right before `#` so `run = '...' # comment` stays aligned.
                var wsStart = i
                while wsStart > rhs.startIndex {
                    let prev = rhs.index(before: wsStart)
                    if rhs[prev] == " " || rhs[prev] == "\t" { wsStart = prev } else { break }
                }
                return String(rhs[wsStart...])
            }
            if ch == "'" { inSingle = true }
            else if ch == "\"" { inDouble = true }
        }
        return ""
    }
}
