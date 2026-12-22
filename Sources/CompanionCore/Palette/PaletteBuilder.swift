import Foundation

/// Everything the palette needs to know right now.
public struct PaletteContext: Sendable {
    public let snapshot: Snapshot
    public let setups: [Setup]
    public let activeSetupName: String?
    public let shortcuts: ShortcutIndex
    public let focusedWindowId: Int?
    public let focusedDesktop: String?
    public let overviewHotkey: String?
    public let macOSShortcutsBackupCount: Int
    public let macOSShortcutsAddedBindingsCount: Int
    public let desktopLabels: DesktopLabels
    public let pendingWindowRestore: WindowRestorePlan?

    public init(snapshot: Snapshot, setups: [Setup], activeSetupName: String?, shortcuts: ShortcutIndex,
                focusedWindowId: Int?, focusedDesktop: String?, overviewHotkey: String? = nil,
                macOSShortcutsBackupCount: Int = 0, macOSShortcutsAddedBindingsCount: Int = 0,
                desktopLabels: DesktopLabels = .empty, pendingWindowRestore: WindowRestorePlan? = nil) {
        self.snapshot = snapshot
        self.setups = setups
        self.activeSetupName = activeSetupName
        self.shortcuts = shortcuts
        self.focusedWindowId = focusedWindowId
        self.focusedDesktop = focusedDesktop
        self.overviewHotkey = overviewHotkey
        self.macOSShortcutsBackupCount = macOSShortcutsBackupCount
        self.macOSShortcutsAddedBindingsCount = macOSShortcutsAddedBindingsCount
        self.desktopLabels = desktopLabels
        self.pendingWindowRestore = pendingWindowRestore
    }
}

/// The action list (spec, decision 8): actions × running apps × desktops × screens × setups.
public enum PaletteBuilder {
    public static func items(_ ctx: PaletteContext) -> [PaletteItem] {
        let snap = ctx.snapshot
        let titles = MoveTargets.screenTitles(snap.screens)
        let many = snap.screens.count > 1
        func shortcut(_ action: AeroAction) -> String? { action.configCommand.flatMap(ctx.shortcuts.shortcut(forCommand:)) }

        var out: [PaletteItem] = []

        // Desktops, sorted numerically rather than arbitrary monitor order.
        let desktops = snap.screens
            .flatMap { screen in screen.desktops.map { (screen: screen, desktop: $0) } }
            .filter { $0.desktop.id != ctx.focusedDesktop }
            .sorted { $0.desktop.id.compare($1.desktop.id, options: .numeric) == .orderedAscending }
        for (screen, d) in desktops {
            let action = AeroAction.focusWorkspace(d.id)
            var keywords = ["switch", "show", "open", "workspace", "desktop"]
            if let label = ctx.desktopLabels.label(for: d.id) { keywords.append(label) }
            out.append(PaletteItem(id: "go:desk:\(d.id)", title: "Go to \(ctx.desktopLabels.desktopTitle(for: d.id))",
                                   subtitle: many ? titles[screen.id] : nil, symbol: "arrow.right.square",
                                   keywords: keywords,
                                   shortcut: shortcut(action), category: .desktops, command: .aero(action)))
        }

        // Windows: go to them, send them anywhere.
        let windows = snap.screens.flatMap { s in s.desktops.flatMap { d in d.windows.map { (window: $0, desktop: d.id) } } }
        for (w, desktop) in windows {
            var goKeywords = ["focus", "switch", "show", "open", w.title]
            if let deskLabel = ctx.desktopLabels.label(for: desktop) { goKeywords.append(deskLabel) }
            out.append(PaletteItem(id: "go:win:\(w.id)", memoryKey: "go:app:\(w.appName)", title: "Go to \(w.appName)",
                                   subtitle: [w.title, ctx.desktopLabels.desktopTitle(for: desktop)].filter { !$0.isEmpty }.joined(separator: " · "),
                                   symbol: "macwindow", keywords: goKeywords,
                                   category: .windows, bundleId: w.bundleId,
                                   command: .aero(.focusWindow(w.id))))
            let targets = MoveTargets.for(window: w.id, in: snap, labels: ctx.desktopLabels)
            let isFocused = w.id == ctx.focusedWindowId
            for e in targets.desktopGroups.flatMap(\.entries) {
                guard case .desktop(let d) = e.hit else { continue }
                let action = AeroAction.moveWindow(w.id, toWorkspace: d)
                var sendKeywords = ["move", "put", "desktop", w.title]
                if let label = ctx.desktopLabels.label(for: d) { sendKeywords.append(label) }
                out.append(PaletteItem(id: "send:\(w.id):desk:\(d)", memoryKey: "send:app:\(w.appName):desk:\(d)",
                                       title: "Send \(w.appName) to \(e.title)", subtitle: w.title.isEmpty ? nil : w.title,
                                       symbol: "arrow.turn.up.right", keywords: sendKeywords,
                                       shortcut: isFocused ? shortcut(action) : nil, category: .windows,
                                       bundleId: w.bundleId, command: .aero(action)))
            }
            for e in targets.screens {
                guard case .screen(let s) = e.hit else { continue }
                out.append(PaletteItem(id: "send:\(w.id):screen:\(s)", memoryKey: "send:app:\(w.appName):screen:\(e.title)",
                                       title: "Send \(w.appName) to the screen \(e.title)", subtitle: w.title.isEmpty ? nil : w.title,
                                       symbol: "display", keywords: ["move", "put", "monitor", w.title],
                                       category: .windows, bundleId: w.bundleId,
                                       command: .aero(.moveWindowToMonitor(w.id, monitorId: s))))
            }
        }

        // The focused window's layout.
        if let id = ctx.focusedWindowId, let app = windows.first(where: { $0.window.id == id })?.window.appName {
            let layouts: [(String, AeroAction, String, [String])] = [
                ("join:left", .joinWith(id, .left), "rectangle.split.2x1", ["split", "join", "tile"]),
                ("join:right", .joinWith(id, .right), "rectangle.split.2x1", ["split", "join", "tile"]),
                ("join:up", .joinWith(id, .up), "rectangle.split.1x2", ["split", "join", "tile"]),
                ("join:down", .joinWith(id, .down), "rectangle.split.1x2", ["split", "join", "tile"]),
                ("orient", .toggleOrientation(id), "rectangle.2.swap", ["split", "layout", "horizontal", "vertical", "rotate"]),
                ("accordion", .toggleAccordion(id), "square.stack", ["layout", "accordion", "tabs", "stacked"]),
                ("float", .toggleFloating(id), "macwindow.on.rectangle", ["floating", "tiling", "grid", "layout"]),
            ]
            for (key, action, symbol, words) in layouts {
                out.append(PaletteItem(id: "layout:\(key)", title: label(action), subtitle: app, symbol: symbol, keywords: words,
                                       shortcut: shortcut(action), category: .layout, command: .aero(action)))
            }
        }
        if let desk = ctx.focusedDesktop {
            for (key, action, symbol, words) in [
                ("balance", AeroAction.balanceSizes(workspace: desk), "equal.square", ["equal", "even", "layout", "sizes"]),
                ("flatten", AeroAction.flatten(workspace: desk), "square.dashed", ["reset", "splits", "layout", "flatten"]),
            ] {
                out.append(PaletteItem(id: "layout:\(key)", title: label(action), subtitle: ctx.desktopLabels.desktopTitle(for: desk), symbol: symbol,
                                       keywords: words, shortcut: shortcut(action), category: .layout, command: .aero(action)))
            }
        }

        // Stray desktops.
        for screen in snap.screens {
            for d in screen.desktops where d.isStray && !d.windows.isEmpty {
                out.append(PaletteItem(id: "tidy:\(d.id)", title: "Tidy up \(ctx.desktopLabels.desktopTitle(for: d.id))",
                                       subtitle: "Moves its windows to a regular desktop", symbol: "sparkles",
                                       keywords: ["stray", "clean", "move"], category: .layout, command: .tidyUp(desktop: d.id)))
            }
        }

        // Setups and the app's own commands.
        if let restore = ctx.pendingWindowRestore, !restore.isEmpty {
            out.append(PaletteItem(
                id: "setups:put-windows-back",
                title: restore.offerTitle,
                subtitle: restore.disclosureNote ?? "Moves windows back to their remembered desktops",
                symbol: "arrow.uturn.backward.square",
                keywords: ["restore", "windows", "put", "back", "setup", restore.setupName],
                category: .setups,
                command: .putWindowsBack
            ))
        }
        for s in ctx.setups where s.name != ctx.activeSetupName {
            out.append(PaletteItem(id: "setup:\(s.id.uuidString)", memoryKey: "setup:\(s.name)", title: "Switch to \(s.name)",
                                   subtitle: "Screen setup", symbol: "rectangle.3.group",
                                   keywords: ["setup", "screens", "layout", "monitors"], category: .setups,
                                   command: .chooseSetup(s.id)))
        }
        out.append(PaletteItem(id: "app:overview", title: "Open overview", subtitle: "See all screens and desktops at once",
                               symbol: "squares.leading.rectangle", keywords: ["expose", "mission", "screens", "all", "overview"],
                               shortcut: ctx.overviewHotkey, category: .app, command: .openOverview))
        out.append(PaletteItem(id: "app:settings", title: "Open settings", subtitle: "Edit shortcuts and app rules",
                               symbol: "gearshape", keywords: ["settings", "preferences", "shortcuts", "rules", "bindings", "apps"],
                               category: .app, command: .openSettings))
        out.append(PaletteItem(id: "app:logitech", title: "Logitech Options+ setup", subtitle: "Mouse buttons, keyboard keys, and hangar:// URLs",
                               symbol: "computermouse",
                               keywords: ["logitech", "options", "options+", "mouse", "keyboard", "mx", "vertical", "keys", "url", "smart actions"],
                               category: .app, command: .openLogitechSettings))
        out.append(PaletteItem(id: "app:macos-shortcuts", title: "macOS desktop shortcuts",
                               subtitle: "Check or hand macOS Spaces shortcuts over to AeroSpace",
                               symbol: "macwindow.on.rectangle",
                               keywords: ["macos", "osx", "spaces", "mission control", "desktop", "shortcuts", "clashes", "takeover"],
                               category: .app, command: .openMacOSShortcuts))
        let restoreSubtitle: String
        if ctx.macOSShortcutsBackupCount > 0 && ctx.macOSShortcutsAddedBindingsCount > 0 {
            let k = ctx.macOSShortcutsBackupCount
            let b = ctx.macOSShortcutsAddedBindingsCount
            restoreSubtitle = "Puts back \(k) macOS \(k == 1 ? "shortcut" : "shortcuts") and removes \(b) AeroSpace \(b == 1 ? "binding" : "bindings")"
        } else if ctx.macOSShortcutsBackupCount > 0 {
            let k = ctx.macOSShortcutsBackupCount
            restoreSubtitle = "Puts back \(k) saved macOS desktop \(k == 1 ? "shortcut" : "shortcuts")"
        } else {
            restoreSubtitle = "Puts back your saved macOS desktop shortcuts"
        }
        out.append(PaletteItem(id: "app:restore-macos-shortcuts", title: "Restore macOS shortcuts",
                               subtitle: restoreSubtitle,
                               symbol: "arrow.uturn.backward.circle",
                               keywords: ["restore", "revert", "macos", "osx", "spaces", "shortcuts", "backup"],
                               category: .app, command: .restoreMacOSShortcuts))
        out.append(PaletteItem(id: "app:undo", title: "Undo last change", subtitle: "Puts your previous config back",
                               symbol: "arrow.uturn.backward", keywords: ["revert", "config", "back"],
                               category: .app, command: .undoLastChange))
        out.append(PaletteItem(id: "app:shortcuts", title: "Show shortcuts", subtitle: "Your keys, in plain words",
                               symbol: "keyboard", keywords: ["keys", "help", "keyboard", "bindings"],
                               category: .app, command: .showShortcuts))
        out.append(PaletteItem(id: "app:tips", title: "Show tips", subtitle: "Quick guide to screens, modes, and shortcuts",
                               symbol: "questionmark.circle",
                               keywords: ["tips", "help", "guide", "welcome", "tour", "modes", "onboarding"],
                               category: .app, command: .showTips))
        return out
    }

    /// The same words the key guide uses.
    private static func label(_ action: AeroAction) -> String {
        action.configCommand.map(ActionLabels.label(forCommand:)) ?? ""
    }
}
