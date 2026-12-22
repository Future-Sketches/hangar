import CoreGraphics

/// One macOS screen: `NSScreen.localizedName` and its frame (AppKit coordinates, y up).
public struct ScreenFrame: Sendable, Equatable {
    public let name: String
    public let frame: CGRect
    public init(name: String, frame: CGRect) {
        self.name = name
        self.frame = frame
    }
}

/// Draws the screens the way they sit on the desk, scaled to fit.
public enum ScreenGeometry {
    public enum VerticalAlignment: Sendable, Equatable {
        case top
        case center
    }

    /// Map canvas width tuned to the number of connected displays so cards remain legible without clipping.
    public static func recommendedMapWidth(for screenCount: Int) -> CGFloat {
        switch screenCount {
        case ...1: 440
        case 2: 520
        default: 560
        }
    }

    /// Pairs AeroSpace's monitors with macOS screens: by name, and screens that share a name in
    /// left-to-right order (AeroSpace lists monitors by position). If any monitor stays unmatched
    /// (names differ between the two) and the counts agree, everything is paired by position
    /// instead. Otherwise nil: real and invented frames are never mixed.
    static func pair(_ screens: [Screen], with frames: [ScreenFrame]) -> [Int: CGRect]? {
        func leftToRight(_ f: [ScreenFrame]) -> [ScreenFrame] {
            f.sorted { ($0.frame.minX, -$0.frame.maxY) < ($1.frame.minX, -$1.frame.maxY) }
        }
        let usable = frames.filter { $0.frame.width > 0 && $0.frame.height > 0 }
        var out: [Int: CGRect] = [:]
        for (name, group) in Dictionary(grouping: screens, by: \.name) {
            let mine = leftToRight(usable.filter { $0.name == name })
            for (s, f) in zip(group.sorted { $0.id < $1.id }, mine) { out[s.id] = f.frame }
        }
        if out.count == screens.count { return out }
        guard usable.count == screens.count, !screens.isEmpty else { return nil }
        return Dictionary(uniqueKeysWithValues: zip(screens.sorted { $0.id < $1.id }, leftToRight(usable)).map { ($0.id, $1.frame) })
    }

    public static func layout(
        _ screens: [Screen],
        frames: [ScreenFrame],
        in size: CGSize,
        verticalAlign: VerticalAlignment = .top,
        minCardHeight: CGFloat = 0
    ) -> [Int: CGRect] {
        // No trustworthy pairing: a plain 16:9 row in AeroSpace's order.
        let real = pair(screens, with: frames) ?? Dictionary(uniqueKeysWithValues:
            screens.sorted { $0.id < $1.id }.enumerated().map { i, s in
                (s.id, CGRect(x: CGFloat(i) * 1960, y: 0, width: 1920, height: 1080))
            })
        guard let first = real.values.first, size.width > 0, size.height > 0 else { return [:] }
        let u = real.values.reduce(first) { $0.union($1) }
        guard u.width > 0, u.height > 0 else { return [:] }
        let scale = min(size.width / u.width, size.height / u.height)
        let baseHeight = u.height * scale
        let shortest = real.values.map { $0.height * scale }.min() ?? baseHeight
        let yBoost: CGFloat
        if minCardHeight > 0, shortest > 0, shortest < minCardHeight, size.height > baseHeight {
            yBoost = min(minCardHeight / shortest, size.height / baseHeight)
        } else {
            yBoost = 1
        }
        let offX = (size.width - u.width * scale) / 2
        let offY: CGFloat = switch verticalAlign {
        case .top: 0
        case .center: (size.height - baseHeight * yBoost) / 2
        }
        return real.mapValues { f in
            CGRect(
                x: (f.minX - u.minX) * scale + offX,
                y: (u.maxY - f.maxY) * scale * yBoost + offY,
                width: f.width * scale,
                height: f.height * scale * yBoost
            )
        }
    }
}

/// Turns «this chip was dropped there» into an action.
public enum DropPlanner {
    /// A window dropped on a desktop card. Nil when it's already there or the payload isn't a window id.
    /// An id we've never seen still gets an action: AeroSpace answers «gone» and the app says so.
    public static func action(payload: String, onDesktop desktop: String, in snapshot: Snapshot) -> AeroAction? {
        guard let id = Int(payload) else { return nil }
        if currentDesktop(of: id, in: snapshot) == desktop { return nil }
        return .moveWindow(id, toWorkspace: desktop)
    }

    /// A window dropped on a screen's empty area.
    public static func action(payload: String, onScreen screenId: Int, in snapshot: Snapshot) -> AeroAction? {
        guard let id = Int(payload) else { return nil }
        if let screen = snapshot.screens.first(where: { $0.desktops.contains { $0.windows.contains { $0.id == id } } }),
           screen.id == screenId { return nil }
        return .moveWindowToMonitor(id, monitorId: screenId)
    }

    private static func currentDesktop(of id: Int, in snapshot: Snapshot) -> String? {
        for s in snapshot.screens { for d in s.desktops where d.windows.contains(where: { $0.id == id }) { return d.id } }
        return nil
    }
}

/// «Tidy up» for a stray desktop (spec, decision 6).
public enum TidyUp {
    /// Moves every window of the stray desktop to the visible desktop of the same screen; when the
    /// stray one is itself the visible one, to the screen's first non-stray desktop. Empty if none.
    public static func actions(for desktopId: String, in snapshot: Snapshot) -> [AeroAction] {
        guard let screen = snapshot.screens.first(where: { $0.desktops.contains { $0.id == desktopId } }),
              let desktop = screen.desktops.first(where: { $0.id == desktopId })
        else { return [] }
        let target = screen.desktops.first { $0.isVisible && $0.id != desktopId }
            ?? screen.desktops.first { !$0.isStray && $0.id != desktopId }
        guard let target else { return [] }
        return desktop.windows.map { .moveWindow($0.id, toWorkspace: target.id) }
    }
}

/// Where a dragged window would land, from frames in the map's own coordinate space.
/// Desktop cards sit inside screens, so a card wins over its screen.
public enum DropHit: Equatable, Sendable {
    case desktop(String)
    case screen(Int)

    public static func at(_ point: CGPoint, desktops: [String: CGRect], screens: [Int: CGRect]) -> DropHit? {
        if let d = desktops.first(where: { $0.value.contains(point) }) { return .desktop(d.key) }
        if let s = screens.first(where: { $0.value.contains(point) }) { return .screen(s.key) }
        return nil
    }
}

/// What the right-click «Move to…» menu offers for one window: every desktop and screen it isn't on
/// already. Each entry carries the same `DropHit` a drag would produce, so the move goes through
/// `DropPlanner` like a drop does.
public struct MoveTargets: Equatable, Sendable {
    public struct Entry: Equatable, Sendable, Identifiable {
        public let title: String
        public let hit: DropHit
        public var id: String {
            switch hit {
            case .desktop(let d): "d:\(d)"
            case .screen(let s): "s:\(s)"
            }
        }
    }

    /// One screen's desktops (the screen's name when there is more than one screen).
    public struct DesktopGroup: Equatable, Sendable, Identifiable {
        public let screenName: String?
        public let entries: [Entry]
        public var id: String { screenName ?? "" }
    }

    public let desktopGroups: [DesktopGroup]
    public let screens: [Entry]
    public var isEmpty: Bool { desktopGroups.isEmpty && screens.isEmpty }

    /// Screens with the same name get « (2)», « (3)» in map order, so the list never has two alike.
    public static func screenTitles(_ screens: [Screen]) -> [Int: String] {
        var seen: [String: Int] = [:]
        var total: [String: Int] = [:]
        for s in screens { total[s.name, default: 0] += 1 }
        var out: [Int: String] = [:]
        for s in screens {
            seen[s.name, default: 0] += 1
            out[s.id] = (total[s.name] ?? 1) > 1 ? "\(s.name) (\(seen[s.name]!))" : s.name
        }
        return out
    }

    public static func `for`(window id: Int, in snapshot: Snapshot, labels: DesktopLabels = .empty) -> MoveTargets {
        let titles = screenTitles(snapshot.screens)
        let many = snapshot.screens.count > 1
        var groups: [DesktopGroup] = []
        for screen in snapshot.screens {
            let entries = screen.desktops.compactMap { d -> Entry? in
                DropPlanner.action(payload: String(id), onDesktop: d.id, in: snapshot) == nil
                    ? nil : Entry(title: labels.desktopTitle(for: d.id), hit: .desktop(d.id))
            }
            if !entries.isEmpty { groups.append(DesktopGroup(screenName: many ? titles[screen.id] : nil, entries: entries)) }
        }
        let others = snapshot.screens.compactMap { s -> Entry? in
            DropPlanner.action(payload: String(id), onScreen: s.id, in: snapshot) == nil
                ? nil : Entry(title: titles[s.id] ?? s.name, hit: .screen(s.id))
        }
        return MoveTargets(desktopGroups: groups, screens: others)
    }
}

/// Header status summary for the menu-bar popover, flagging when the active setup doesn't match the live screens.
public struct HeaderStatus: Equatable, Sendable {
    public let title: String
    public let subtitle: String?
    public let isUnsavedMismatch: Bool

    public init(title: String, subtitle: String?, isUnsavedMismatch: Bool) {
        self.title = title
        self.subtitle = subtitle
        self.isUnsavedMismatch = isUnsavedMismatch
    }

    public static func describe(setupName: String?, connectedCount: Int, matchesActiveSetup: Bool) -> HeaderStatus {
        let title = setupName ?? AppInfo.name
        guard connectedCount > 0 else {
            return HeaderStatus(title: title, subtitle: nil, isUnsavedMismatch: false)
        }
        let screensText = connectedCount == 1 ? "1 screen" : "\(connectedCount) screens"
        if setupName != nil && matchesActiveSetup {
            return HeaderStatus(title: title, subtitle: screensText, isUnsavedMismatch: false)
        }
        return HeaderStatus(title: title, subtitle: "\(screensText) (unsaved)", isUnsavedMismatch: true)
    }
}

/// Separates a footer button's title from its optional shortcut keycap so nil/blank keys never break layout.
public struct FooterShortcutLabel: Equatable, Sendable {
    public let title: String
    public let keycap: String?

    public init(title: String, keycap: String?) {
        self.title = title
        self.keycap = keycap
    }

    public static func format(title: String, hotkey: String?) -> FooterShortcutLabel {
        guard let hotkey else { return FooterShortcutLabel(title: title, keycap: nil) }
        let trimmed = hotkey.drop(while: \.isWhitespace).reversed().drop(while: \.isWhitespace).reversed()
        let cleaned = String(trimmed)
        return FooterShortcutLabel(title: title, keycap: cleaned.isEmpty ? nil : cleaned)
    }
}

/// Identifies the active window/desktop targeted by `LayoutBar` controls.
public struct FocusedTargetLabel: Equatable, Sendable {
    public let text: String
    public let appName: String?
    public let bundleId: String?
    public let desktopId: String?
    public let hasWindow: Bool

    public init(text: String, appName: String?, bundleId: String?, desktopId: String?, hasWindow: Bool) {
        self.text = text
        self.appName = appName
        self.bundleId = bundleId
        self.desktopId = desktopId
        self.hasWindow = hasWindow
    }

    public static func describe(
        windowId: Int?,
        desktopId: String?,
        in snapshot: Snapshot?,
        labels: DesktopLabels = .empty
    ) -> FocusedTargetLabel {
        if let windowId, let snapshot {
            for screen in snapshot.screens {
                for desktop in screen.desktops {
                    if let window = desktop.windows.first(where: { $0.id == windowId }) {
                        return FocusedTargetLabel(
                            text: "Focused: \(window.appName) · \(labels.desktopTitle(for: desktop.id))",
                            appName: window.appName,
                            bundleId: window.bundleId,
                            desktopId: desktop.id,
                            hasWindow: true
                        )
                    }
                }
            }
        }
        if let desktopId {
            return FocusedTargetLabel(
                text: "\(labels.desktopTitle(for: desktopId)) · Click a window above to arrange it",
                appName: nil,
                bundleId: nil,
                desktopId: desktopId,
                hasWindow: false
            )
        }
        return FocusedTargetLabel(
            text: "Click a window above to arrange it",
            appName: nil,
            bundleId: nil,
            desktopId: nil,
            hasWindow: false
        )
    }

    public static func text(
        windowId: Int?,
        desktopId: String?,
        in snapshot: Snapshot?,
        labels: DesktopLabels = .empty
    ) -> String {
        describe(windowId: windowId, desktopId: desktopId, in: snapshot, labels: labels).text
    }
}
