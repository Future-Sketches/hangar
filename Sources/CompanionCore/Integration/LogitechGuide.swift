import Foundation

/// Read-only detection status for Logi Options+. Hangar never reads or modifies Options+ settings files.
public enum LogiOptionsStatus: Equatable, Sendable {
    case installed(appPath: String)
    case notInstalled

    public var isInstalled: Bool {
        if case .installed = self { return true }
        return false
    }

    public var appPath: String? {
        if case .installed(let path) = self { return path }
        return nil
    }
}

public enum LogiOptionsDetector {
    public static let bundleIdentifier = "com.logi.optionsplus"
    public static let standardPaths = [
        "/Applications/logioptionsplus.app",
        "/Applications/Logi Options+.app",
    ]
    public static let downloadURLString = "https://www.logitech.com/software/logi-options-plus.html"

    public static func detect(
        bundleURL: (String) -> String?,
        fileExists: (String) -> Bool
    ) -> LogiOptionsStatus {
        if let path = bundleURL(bundleIdentifier), !path.isEmpty {
            return .installed(appPath: path)
        }
        for path in standardPaths where fileExists(path) {
            return .installed(appPath: path)
        }
        return .notInstalled
    }
}

public enum LogitechDevice: String, CaseIterable, Identifiable, Hashable, Sendable {
    case mxVertical
    case mxKeysMini

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .mxVertical: "MX Vertical"
        case .mxKeysMini: "MX Keys Mini"
        }
    }

    public var subtitle: String {
        switch self {
        case .mxVertical: "Mouse · 4 customizable buttons + 4-way gestures"
        case .mxKeysMini: "Keyboard · programmable top row & function keys"
        }
    }

    public var symbol: String {
        switch self {
        case .mxVertical: "computermouse"
        case .mxKeysMini: "keyboard"
        }
    }
}

/// Where Settings should jump when the user clicks "Set key…" on a mapping that doesn't have a shortcut yet.
public enum LogitechShortcutTarget: Equatable, Hashable, Sendable {
    case hangarAction(AppHotkeyAction)
    case aeroSpaceCommand(String)
    case urlOnly
}

public struct LogitechMapping: Equatable, Identifiable, Sendable {
    public let id: String
    public let device: LogitechDevice
    public let control: String
    public let actionTitle: String
    public let shortcutDisplay: String?
    public let urlString: String
    public let target: LogitechShortcutTarget
    public let note: String?

    public init(
        id: String,
        device: LogitechDevice,
        control: String,
        actionTitle: String,
        shortcutDisplay: String?,
        urlString: String,
        target: LogitechShortcutTarget,
        note: String? = nil
    ) {
        self.id = id
        self.device = device
        self.control = control
        self.actionTitle = actionTitle
        self.shortcutDisplay = shortcutDisplay
        self.urlString = urlString
        self.target = target
        self.note = note
    }
}

public struct LogitechURLReferenceItem: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let urlString: String
    public let shortcutDisplay: String?

    public init(id: String, title: String, urlString: String, shortcutDisplay: String? = nil) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.shortcutDisplay = shortcutDisplay
    }
}

public struct LogitechURLSection: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let items: [LogitechURLReferenceItem]

    public init(id: String, title: String, items: [LogitechURLReferenceItem]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

public struct LogitechGuide: Equatable, Sendable {
    public let deviceMappings: [LogitechDevice: [LogitechMapping]]
    public let urlSections: [LogitechURLSection]

    public func mappings(for device: LogitechDevice) -> [LogitechMapping] {
        deviceMappings[device] ?? []
    }

    public var totalURLCount: Int {
        urlSections.reduce(0) { $0 + $1.items.count }
    }

    public static func build(
        appHotkeys: [AppHotkeyAction: HotkeySpec],
        shortcuts: ShortcutIndex,
        desktops rawDesktops: [String],
        setups: [Setup],
        desktopLabels: DesktopLabels = .empty
    ) -> LogitechGuide {
        let desktops = rawDesktops.isEmpty ? ["1", "2", "3", "4", "5", "6"] : rawDesktops

        func hangarKey(_ action: AppHotkeyAction, fallbackCommand: String? = nil) -> String? {
            if let spec = appHotkeys[action] { return spec.display }
            if let fallbackCommand { return shortcuts.bindingInMain(forCommand: fallbackCommand) }
            return nil
        }

        let mouseMappings: [LogitechMapping] = [
            LogitechMapping(
                id: "mouse:overview",
                device: .mxVertical,
                control: "Top button (Cursor speed)",
                actionTitle: "Toggle Overview",
                shortcutDisplay: hangarKey(.overview),
                urlString: HangarURL.format(.overview),
                target: .hangarAction(.overview),
                note: "A quick click toggles Overview open and closed across every screen."
            ),
            LogitechMapping(
                id: "mouse:prev-desktop",
                device: .mxVertical,
                control: "Back button (lower thumb)",
                actionTitle: "Previous Desktop",
                shortcutDisplay: hangarKey(.previousDesktop, fallbackCommand: "workspace prev"),
                urlString: HangarURL.format(.previousDesktop),
                target: .hangarAction(.previousDesktop)
            ),
            LogitechMapping(
                id: "mouse:next-desktop",
                device: .mxVertical,
                control: "Forward button (upper thumb)",
                actionTitle: "Next Desktop",
                shortcutDisplay: hangarKey(.nextDesktop, fallbackCommand: "workspace next"),
                urlString: HangarURL.format(.nextDesktop),
                target: .hangarAction(.nextDesktop)
            ),
            LogitechMapping(
                id: "mouse:palette",
                device: .mxVertical,
                control: "Middle click (scroll wheel)",
                actionTitle: "Command Palette",
                shortcutDisplay: hangarKey(.palette),
                urlString: HangarURL.format(.palette),
                target: .hangarAction(.palette),
                note: "Tip: set any mouse button to Gestures for 4 extra directions (Up = Overview, Left/Right = Prev/Next desktop, Down = Palette)."
            ),
        ]

        var keyboardMappings: [LogitechMapping] = [
            LogitechMapping(
                id: "kbd:overview",
                device: .mxKeysMini,
                control: "Dictation key (F6)",
                actionTitle: "Toggle Overview",
                shortcutDisplay: hangarKey(.overview),
                urlString: HangarURL.format(.overview),
                target: .hangarAction(.overview)
            ),
            LogitechMapping(
                id: "kbd:palette",
                device: .mxKeysMini,
                control: "Emoji key (F7)",
                actionTitle: "Command Palette",
                shortcutDisplay: hangarKey(.palette),
                urlString: HangarURL.format(.palette),
                target: .hangarAction(.palette)
            ),
            LogitechMapping(
                id: "kbd:tiles",
                device: .mxKeysMini,
                control: "Screenshot key (F8)",
                actionTitle: HangarLayoutCommand.tiles.label,
                shortcutDisplay: shortcuts.bindingInMain(forCommand: HangarLayoutCommand.tiles.configCommand),
                urlString: HangarURL.format(.layout(.tiles)),
                target: .aeroSpaceCommand(HangarLayoutCommand.tiles.configCommand)
            ),
            LogitechMapping(
                id: "kbd:float",
                device: .mxKeysMini,
                control: "Mute Mic key (F9)",
                actionTitle: HangarLayoutCommand.float.label,
                shortcutDisplay: shortcuts.bindingInMain(forCommand: HangarLayoutCommand.float.configCommand),
                urlString: HangarURL.format(.layout(.float)),
                target: .aeroSpaceCommand(HangarLayoutCommand.float.configCommand)
            ),
        ]

        for (index, desk) in desktops.prefix(6).enumerated() {
            let title = desktopLabels.desktopTitle(for: desk)
            keyboardMappings.append(LogitechMapping(
                id: "kbd:desktop:\(desk)",
                device: .mxKeysMini,
                control: "Custom key #\(index + 1) (F-row / Smart Action)",
                actionTitle: "Go to \(title)",
                shortcutDisplay: shortcuts.bindingInMain(forCommand: "workspace \(desk)"),
                urlString: HangarURL.format(.desktop(desktopLabels.label(for: desk) ?? desk)),
                target: .aeroSpaceCommand("workspace \(desk)")
            ))
        }

        // Complete URL reference grouped by category.
        var sections: [LogitechURLSection] = []

        sections.append(LogitechURLSection(
            id: "hangar",
            title: "Hangar",
            items: [
                LogitechURLReferenceItem(id: "ref:overview", title: "Toggle Overview", urlString: HangarURL.format(.overview), shortcutDisplay: hangarKey(.overview)),
                LogitechURLReferenceItem(id: "ref:palette", title: "Command Palette", urlString: HangarURL.format(.palette), shortcutDisplay: hangarKey(.palette)),
                LogitechURLReferenceItem(id: "ref:settings", title: "Open Settings", urlString: HangarURL.format(.settings(nil)), shortcutDisplay: hangarKey(.settings)),
                LogitechURLReferenceItem(id: "ref:settings:logitech", title: "Open Logitech Settings", urlString: HangarURL.format(.settings(.logitech))),
                LogitechURLReferenceItem(id: "ref:shortcuts", title: "Show Shortcuts", urlString: HangarURL.format(.shortcuts), shortcutDisplay: hangarKey(.showShortcuts)),
                LogitechURLReferenceItem(id: "ref:tips", title: "Show Tips & Welcome", urlString: HangarURL.format(.tips), shortcutDisplay: hangarKey(.tips)),
                LogitechURLReferenceItem(id: "ref:undo", title: "Undo Last Change", urlString: HangarURL.format(.undo), shortcutDisplay: hangarKey(.undoLastChange)),
            ]
        ))

        var desktopRefs: [LogitechURLReferenceItem] = [
            LogitechURLReferenceItem(id: "ref:desk:next", title: "Next Desktop", urlString: HangarURL.format(.nextDesktop), shortcutDisplay: hangarKey(.nextDesktop, fallbackCommand: "workspace next")),
            LogitechURLReferenceItem(id: "ref:desk:prev", title: "Previous Desktop", urlString: HangarURL.format(.previousDesktop), shortcutDisplay: hangarKey(.previousDesktop, fallbackCommand: "workspace prev")),
            LogitechURLReferenceItem(id: "ref:desk:back", title: "Last Used Desktop", urlString: HangarURL.format(.backAndForthDesktop), shortcutDisplay: hangarKey(.backAndForthDesktop, fallbackCommand: "workspace-back-and-forth")),
        ]
        for desk in desktops {
            let title = desktopLabels.desktopTitle(for: desk)
            desktopRefs.append(LogitechURLReferenceItem(
                id: "ref:desk:\(desk)",
                title: "Go to \(title)",
                urlString: HangarURL.format(.desktop(desktopLabels.label(for: desk) ?? desk)),
                shortcutDisplay: shortcuts.bindingInMain(forCommand: "workspace \(desk)")
            ))
        }
        sections.append(LogitechURLSection(id: "desktops", title: "Desktops", items: desktopRefs))

        let sendRefs = desktops.map { desk in
            LogitechURLReferenceItem(
                id: "ref:send:\(desk)",
                title: "Send focused window to \(desktopLabels.desktopTitle(for: desk))",
                urlString: HangarURL.format(.sendWindow(desktop: desktopLabels.label(for: desk) ?? desk)),
                shortcutDisplay: shortcuts.bindingInMain(forCommand: "move-node-to-workspace \(desk)")
            )
        }
        sections.append(LogitechURLSection(id: "send-window", title: "Send Window", items: sendRefs))

        let layoutRefs = HangarLayoutCommand.allCases.map { cmd in
            LogitechURLReferenceItem(
                id: "ref:layout:\(cmd.rawValue)",
                title: cmd.label,
                urlString: HangarURL.format(.layout(cmd)),
                shortcutDisplay: shortcuts.bindingInMain(forCommand: cmd.configCommand)
            )
        }
        sections.append(LogitechURLSection(id: "layout", title: "Layout", items: layoutRefs))

        if !setups.isEmpty {
            let setupRefs = setups.map { setup in
                LogitechURLReferenceItem(
                    id: "ref:setup:\(setup.id.uuidString)",
                    title: "Switch to \(setup.name)",
                    urlString: HangarURL.format(.setup(setup.name))
                )
            }
            sections.append(LogitechURLSection(id: "setups", title: "Screen Setups", items: setupRefs))
        }

        return LogitechGuide(
            deviceMappings: [
                .mxVertical: mouseMappings,
                .mxKeysMini: keyboardMappings,
            ],
            urlSections: sections
        )
    }
}
