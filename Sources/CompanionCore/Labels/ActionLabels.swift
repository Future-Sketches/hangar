public enum ActionLabels {
    /// Plain-English label for a binding command like `join-with left; mode main`.
    /// Unknown commands are returned as written.
    public static func label(forCommand command: String) -> String {
        let parts = command.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { return command }
        // `mode main` after another command only means "go back": drop it.
        let kept = parts.count > 1 ? parts.filter { $0 != "mode main" } : parts
        return kept.map(labelOne).joined(separator: ", then ")
    }

    private static func labelOne(_ text: String) -> String {
        let tokens = text.split(separator: " ").map(String.init)
        guard let cmd = tokens.first else { return text }
        let rest = Array(tokens.dropFirst())
        // Drop flags and the values of flags that take one.
        var plain: [String] = []
        var skipNext = false
        for t in rest {
            if skipNext { skipNext = false; continue }
            if t == "--window-id" || t == "--workspace" { skipNext = true; continue }
            if t.hasPrefix("--") { continue }
            plain.append(t)
        }
        switch cmd {
        case "join-with":
            let words = ["left": "on the left", "right": "on the right", "up": "above", "down": "below"]
            if let d = plain.last, let w = words[d] { return "Put next to the window \(w)" }
        case "layout":
            switch plain {
            case ["tiles", "horizontal", "vertical"]: return "Side by side ↔ one above the other"
            case ["accordion", "horizontal", "vertical"]: return "Stack like tabs"
            case ["floating", "tiling"]: return "Float or snap back to the grid"
            default: break
            }
        case "balance-sizes": return "Make all the same size"
        case "flatten-workspace-tree": return "Undo all splits"
        case "workspace":
            if plain == ["next"] { return "Go to next desktop" }
            if plain == ["prev"] { return "Go to previous desktop" }
            if plain.count == 1 { return "Go to desktop \(plain[0])" }
        case "workspace-back-and-forth":
            return "Switch to previous desktop"
        case "move-node-to-workspace":
            if let n = plain.last { return "Send window to desktop \(n)" }
        case "focus":
            let words = ["left": "on the left", "right": "on the right", "up": "above", "down": "below"]
            if let d = plain.last, let w = words[d] { return "Focus window \(w)" }
        case "move":
            let words = ["left": "left", "right": "right", "up": "up", "down": "down"]
            if let d = plain.last, let w = words[d] { return "Move window \(w)" }
        case "swap":
            let words = [
                "left": "with window on the left",
                "right": "with window on the right",
                "up": "with window above",
                "down": "with window below",
                "dfs-next": "with next window",
                "dfs-prev": "with previous window",
            ]
            if let d = plain.last, let w = words[d] { return "Swap \(w)" }
        case "fullscreen":
            return "Toggle full screen"
        case "resize":
            if let delta = plain.last, delta.hasPrefix("-") { return "Shrink window" }
            if let delta = plain.last, delta.hasPrefix("+") { return "Grow window" }
            return "Resize window"
        case "reload-config":
            return "Reload AeroSpace config"
        case "close-all-windows-but-current":
            return "Close all other windows"
        case "focus-monitor":
            if plain.last == "next" { return "Go to the next screen" }
            if plain.last == "prev" { return "Go to the previous screen" }
        case "move-node-to-monitor":
            if plain.last == "next" { return "Send window to the next screen" }
            if plain.last == "prev" { return "Send window to the previous screen" }
        case "move-workspace-to-monitor":
            if plain.last == "next" { return "Send this desktop to the next screen" }
            if plain.last == "prev" { return "Send this desktop to the previous screen" }
            if let target = plain.last { return "Send this desktop to screen \(target)" }
        case "mode":
            if plain == ["main"] { return "Close" }
            if plain.count == 1 { return "Enter \(plain[0]) mode" }
        default: break
        }
        return text
    }
}
