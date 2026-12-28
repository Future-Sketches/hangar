import AppKit
import CompanionCore
import Observation
import SwiftUI

/// Live state shared across all full-screen Overview panels (one panel per connected `NSScreen`).
@MainActor @Observable
final class OverviewModel {
    var snapshot: Snapshot
    var displays: [OverviewDisplay]
    var layouts: [String: DesktopMiniLayout]
    var persistentDesktopNames: [String]
    var desktopLabels: DesktopLabels
    var activeSetupName: String?
    var focusedWindowId: Int?
    var isReadOnly: Bool
    var hotkeyText: String?
    var shortcuts: ShortcutIndex
    var showAccessibilityBanner: Bool

    /// Inline editing state shared across panels so Esc cancels cleanly from anywhere.
    var addingOnScreenId: Int?
    var newDesktopDraft: String = ""
    var newDesktopError: String?
    var renamingDesktopId: String?
    var renameDraft: String = ""
    var renameError: String?
    var labelingDesktopId: String?
    var labelDraft: String = ""
    var isBusy: Bool = false

    /// Keyboard navigation state across all screens.
    var navigator: OverviewNavigator
    @ObservationIgnored private var measuredDesktopFrames: [String: CGRect] = [:]

    let drag: OverviewDrag

    @ObservationIgnored let onFocusWindow: (Int) -> Void
    @ObservationIgnored let onFocusDesktop: (String) -> Void
    @ObservationIgnored let onDrop: (Int, OverviewDropHit) -> Void
    @ObservationIgnored let onTidyUp: (String) -> Void
    @ObservationIgnored let onBackdropClick: () -> Void
    @ObservationIgnored let onAllowAccessibility: () -> Void
    @ObservationIgnored let onDismissAccessibility: () -> Void
    @ObservationIgnored let onAddDesktop: (String, Screen?) async -> String?
    @ObservationIgnored let onRemoveDesktop: (String) -> Void
    @ObservationIgnored let onRenameDesktop: (String, String) async -> String?
    @ObservationIgnored let onSetDesktopLabel: (String, String) -> Void
    @ObservationIgnored let onMoveDesktopToScreen: (String, Screen) -> Void
    @ObservationIgnored let onReorderDesktop: (String, Int, Screen) -> Void
    @ObservationIgnored let onLayoutAction: (AeroAction) -> Void
    @ObservationIgnored let onEditingChanged: (Bool) -> Void
    @ObservationIgnored let onUndo: () -> Void

    init(
        snapshot: Snapshot,
        displays: [OverviewDisplay],
        layouts: [String: DesktopMiniLayout],
        persistentDesktopNames: [String],
        desktopLabels: DesktopLabels,
        activeSetupName: String?,
        focusedWindowId: Int?,
        focusedDesktopId: String?,
        isReadOnly: Bool,
        hotkeyText: String?,
        shortcuts: ShortcutIndex,
        showAccessibilityBanner: Bool,
        drag: OverviewDrag,
        onFocusWindow: @escaping (Int) -> Void,
        onFocusDesktop: @escaping (String) -> Void,
        onDrop: @escaping (Int, OverviewDropHit) -> Void,
        onTidyUp: @escaping (String) -> Void,
        onBackdropClick: @escaping () -> Void,
        onAllowAccessibility: @escaping () -> Void,
        onDismissAccessibility: @escaping () -> Void,
        onAddDesktop: @escaping (String, Screen?) async -> String?,
        onRemoveDesktop: @escaping (String) -> Void,
        onRenameDesktop: @escaping (String, String) async -> String?,
        onSetDesktopLabel: @escaping (String, String) -> Void,
        onMoveDesktopToScreen: @escaping (String, Screen) -> Void,
        onReorderDesktop: @escaping (String, Int, Screen) -> Void,
        onLayoutAction: @escaping (AeroAction) -> Void,
        onEditingChanged: @escaping (Bool) -> Void,
        onUndo: @escaping () -> Void
    ) {
        self.snapshot = snapshot
        self.displays = displays
        self.layouts = layouts
        self.persistentDesktopNames = persistentDesktopNames
        self.desktopLabels = desktopLabels
        self.activeSetupName = activeSetupName
        self.focusedWindowId = focusedWindowId
        self.isReadOnly = isReadOnly
        self.hotkeyText = hotkeyText
        self.shortcuts = shortcuts
        self.showAccessibilityBanner = showAccessibilityBanner
        let initialTargets = OverviewNavigator.buildTargets(displays: displays, labels: desktopLabels)
        self.navigator = OverviewNavigator(targets: initialTargets, initialFocusedDesktopId: focusedDesktopId)
        self.drag = drag
        self.onFocusWindow = onFocusWindow
        self.onFocusDesktop = onFocusDesktop
        self.onDrop = onDrop
        self.onTidyUp = onTidyUp
        self.onBackdropClick = onBackdropClick
        self.onAllowAccessibility = onAllowAccessibility
        self.onDismissAccessibility = onDismissAccessibility
        self.onAddDesktop = onAddDesktop
        self.onRemoveDesktop = onRemoveDesktop
        self.onRenameDesktop = onRenameDesktop
        self.onSetDesktopLabel = onSetDesktopLabel
        self.onMoveDesktopToScreen = onMoveDesktopToScreen
        self.onReorderDesktop = onReorderDesktop
        self.onLayoutAction = onLayoutAction
        self.onEditingChanged = onEditingChanged
        self.onUndo = onUndo
    }

    var isEditingInlineText: Bool {
        addingOnScreenId != nil || renamingDesktopId != nil || labelingDesktopId != nil
    }

    var selectedDesktopId: String? { navigator.selectedDesktopId }
    var filterQuery: String { navigator.filterQuery }
    var matchingDesktopCount: Int { navigator.matchingDesktopIds.count }

    func isFilteredOut(_ desktopId: String) -> Bool {
        navigator.isFiltering && !navigator.matchingDesktopIds.contains(desktopId)
    }

    func recordDesktopFrame(_ localFrame: CGRect, desktop: String, panelFrame: CGRect) {
        let global = OverviewCoords.toGlobal(localRect: localFrame, panelFrame: panelFrame, canvasMaxY: drag.canvasMaxY)
        if measuredDesktopFrames[desktop] != global {
            measuredDesktopFrames[desktop] = global
            rebuildNavigationTargets()
        }
    }

    func rebuildNavigationTargets(fallbackFocusedDesktopId: String? = nil) {
        let targets = OverviewNavigator.buildTargets(
            displays: displays,
            labels: desktopLabels,
            measuredFrames: measuredDesktopFrames
        )
        navigator.update(targets: targets, fallbackFocusedDesktopId: fallbackFocusedDesktopId)
    }

    func clearFilter() {
        navigator.clearFilter()
    }

    func handleNavKey(_ key: OverviewNavKey) -> Bool {
        guard !isEditingInlineText, !drag.isDragging else { return false }
        switch navigator.handle(key) {
        case .ignored:
            return false
        case .activate(let desktopId):
            onFocusDesktop(desktopId)
            return true
        case .selectionChanged:
            announceSelectionIfNeeded()
            return true
        }
    }

    func announceSelectionIfNeeded() {
        guard let target = navigator.selectedTarget else { return }
        let message = OverviewNavigator.voiceOverDescription(for: target, labels: desktopLabels)
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }

    var existingDesktopNames: [String] {
        var names = Set(persistentDesktopNames)
        for d in snapshot.screens.flatMap(\.desktops) { names.insert(d.id) }
        return Array(names)
    }

    func canRemoveDesktop(_ desktop: Desktop) -> Bool {
        guard !isReadOnly, desktop.windows.isEmpty, !desktop.isStray else { return false }
        return persistentDesktopNames.contains(desktop.id) && persistentDesktopNames.count > 1
    }

    func beginAddingDesktop(on screen: Screen, displayIndex: Int) {
        renamingDesktopId = nil
        renameError = nil
        labelingDesktopId = nil
        addingOnScreenId = screen.id
        newDesktopDraft = DesktopConfig.suggestNextName(existing: existingDesktopNames)
        newDesktopError = nil
        onEditingChanged(true)
        OverviewPanel.focusPanel(displayIndex: displayIndex)
    }

    func beginRenaming(desktopId: String, displayIndex: Int) {
        addingOnScreenId = nil
        newDesktopError = nil
        labelingDesktopId = nil
        renamingDesktopId = desktopId
        renameDraft = desktopId
        renameError = nil
        onEditingChanged(true)
        OverviewPanel.focusPanel(displayIndex: displayIndex)
    }

    func beginLabeling(desktopId: String, displayIndex: Int) {
        addingOnScreenId = nil
        newDesktopError = nil
        renamingDesktopId = nil
        renameError = nil
        labelingDesktopId = desktopId
        labelDraft = desktopLabels.label(for: desktopId) ?? ""
        onEditingChanged(true)
        OverviewPanel.focusPanel(displayIndex: displayIndex)
    }

    func commitLabel(for desktopId: String) {
        desktopLabels = desktopLabels.setting(labelDraft, for: desktopId)
        onSetDesktopLabel(desktopId, labelDraft)
        cancelEditing()
    }

    func cancelEditing() {
        let wasEditing = addingOnScreenId != nil || renamingDesktopId != nil || labelingDesktopId != nil
        addingOnScreenId = nil
        newDesktopError = nil
        renamingDesktopId = nil
        renameError = nil
        labelingDesktopId = nil
        if wasEditing { onEditingChanged(false) }
    }

    func commitAddDesktop(on screen: Screen) {
        guard !isBusy else { return }
        let name = newDesktopDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        switch DesktopConfig.validateName(name, existing: Set(existingDesktopNames)) {
        case .failure(let err):
            newDesktopError = err.message
            return
        case .success:
            break
        }
        isBusy = true
        newDesktopError = nil
        Task { @MainActor in
            let err = await onAddDesktop(name, screen)
            isBusy = false
            if let err {
                newDesktopError = err
            } else {
                cancelEditing()
            }
        }
    }

    func commitRename(from oldName: String) {
        guard !isBusy else { return }
        let newName = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if newName == oldName {
            cancelEditing()
            return
        }
        var others = Set(existingDesktopNames)
        others.remove(oldName)
        switch DesktopConfig.validateName(newName, existing: others) {
        case .failure(let err):
            renameError = err.message
            return
        case .success:
            break
        }
        isBusy = true
        renameError = nil
        Task { @MainActor in
            let err = await onRenameDesktop(oldName, newName)
            isBusy = false
            if let err {
                renameError = err
            } else {
                cancelEditing()
            }
        }
    }
}

/// Manages one borderless full-screen dimmed `FloatingPanel` per connected `NSScreen`.
/// Never activates the app; panels accept key input for Esc, number-key jumps, and inline desktop editing.
@MainActor
enum OverviewPanel {
    private static var panels: [FloatingPanel] = []
    private static var panelByDisplay: [Int: FloatingPanel] = [:]
    private static var screenFrames: [ScreenFrame] = []
    private static var activeIndex: Int = 0
    private static var model: OverviewModel?
    private static var keyMonitor: Any?

    static var isOpen: Bool { !panels.isEmpty }

    static func show(
        snapshot: Snapshot,
        layouts: [String: DesktopMiniLayout],
        persistentDesktopNames: [String],
        desktopLabels: DesktopLabels,
        activeSetupName: String?,
        focusedWindowId: Int?,
        focusedDesktopId: String?,
        isReadOnly: Bool,
        hotkeyText: String?,
        shortcuts: ShortcutIndex,
        showAccessibilityBanner: Bool,
        onDragBegan: @escaping () -> Void,
        onDragEnded: @escaping () -> Void,
        onFocusWindow: @escaping (Int) -> Void,
        onFocusDesktop: @escaping (String) -> Void,
        onDrop: @escaping (Int, OverviewDropHit) -> Void,
        onTidyUp: @escaping (String) -> Void,
        onBackdropClick: @escaping () -> Void,
        onAllowAccessibility: @escaping () -> Void,
        onDismissAccessibility: @escaping () -> Void,
        onAddDesktop: @escaping (String, Screen?) async -> String?,
        onRemoveDesktop: @escaping (String) -> Void,
        onRenameDesktop: @escaping (String, String) async -> String?,
        onSetDesktopLabel: @escaping (String, String) -> Void,
        onMoveDesktopToScreen: @escaping (String, Screen) -> Void,
        onReorderDesktop: @escaping (String, Int, Screen) -> Void,
        onLayoutAction: @escaping (AeroAction) -> Void,
        onEditingChanged: @escaping (Bool) -> Void,
        onUndo: @escaping () -> Void,
        onEscape: @escaping () -> Void
    ) {
        hide(animated: false)
        DesktopSwitchHUDPanel.hide(animated: false)
        let nsScreens = NSScreen.screens
        guard !nsScreens.isEmpty else { return }

        let activeScreen = FloatingPanel.screenInUse()
        let activeIdx = nsScreens.firstIndex(where: { $0 == activeScreen }) ?? 0
        let frames = nsScreens.map { ScreenFrame(name: $0.localizedName, frame: $0.frame) }
        let bounds = OverviewCoords.canvasBounds(of: frames.map(\.frame))
        let displays = OverviewLayout.assign(snapshot.screens, to: frames, primaryIndex: activeIdx)

        let drag = OverviewDrag()
        drag.canvasMaxY = bounds.maxY
        drag.snapshot = snapshot
        drag.layouts = layouts
        drag.onDragBegan = onDragBegan
        drag.onDragEnded = onDragEnded

        let m = OverviewModel(
            snapshot: snapshot,
            displays: displays,
            layouts: layouts,
            persistentDesktopNames: persistentDesktopNames,
            desktopLabels: desktopLabels,
            activeSetupName: activeSetupName,
            focusedWindowId: focusedWindowId,
            focusedDesktopId: focusedDesktopId,
            isReadOnly: isReadOnly,
            hotkeyText: hotkeyText,
            shortcuts: shortcuts,
            showAccessibilityBanner: showAccessibilityBanner,
            drag: drag,
            onFocusWindow: onFocusWindow,
            onFocusDesktop: onFocusDesktop,
            onDrop: onDrop,
            onTidyUp: onTidyUp,
            onBackdropClick: onBackdropClick,
            onAllowAccessibility: onAllowAccessibility,
            onDismissAccessibility: onDismissAccessibility,
            onAddDesktop: onAddDesktop,
            onRemoveDesktop: onRemoveDesktop,
            onRenameDesktop: onRenameDesktop,
            onSetDesktopLabel: onSetDesktopLabel,
            onMoveDesktopToScreen: onMoveDesktopToScreen,
            onReorderDesktop: onReorderDesktop,
            onLayoutAction: onLayoutAction,
            onEditingChanged: onEditingChanged,
            onUndo: onUndo
        )

        screenFrames = frames
        activeIndex = activeIdx
        model = m

        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        var created: [FloatingPanel] = []
        var byDisplay: [Int: FloatingPanel] = [:]
        for display in displays {
            let p = FloatingPanel(size: display.frame.size)
            p.setFrame(display.frame, display: false)
            p.hasShadow = false
            p.allowsKey = true
            p.contentView = NSHostingView(rootView: OverviewScreenView(
                displayIndex: display.index,
                panelFrame: display.frame,
                isPrimary: display.index == activeIdx,
                model: m
            ))
            p.alphaValue = 0
            if display.index == activeIdx {
                p.makeKeyAndOrderFront(nil)
            } else {
                p.orderFrontRegardless()
            }
            created.append(p)
            byDisplay[display.index] = p
        }
        panels = created
        panelByDisplay = byDisplay

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = calm ? 0.01 : 0.14
            for p in created { p.animator().alphaValue = 1 }
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                MainActor.assumeIsolated { onEscape() }
                return nil
            }
            let editing = MainActor.assumeIsolated { model?.isEditingInlineText ?? false }
            if editing { return event }
            let navMods = event.modifierFlags.intersection([.command, .control, .option])
            guard navMods.isEmpty else { return event }

            let key: OverviewNavKey? = switch event.keyCode {
            case 123: .arrow(.left)
            case 124: .arrow(.right)
            case 125: .arrow(.down)
            case 126: .arrow(.up)
            case 48: .tab(backward: event.modifierFlags.contains(.shift))
            case 36, 76, 49: .confirm // Return, Enter, Space
            case 51: .backspace
            default:
                event.charactersIgnoringModifiers.flatMap { $0.isEmpty ? nil : .character($0) }
            }
            if let key {
                let handled = MainActor.assumeIsolated { model?.handleNavKey(key) ?? false }
                if handled { return nil }
            }
            return event
        }
        m.announceSelectionIfNeeded()
    }

    static func focusPanel(displayIndex: Int) {
        panelByDisplay[displayIndex]?.makeKeyAndOrderFront(nil)
    }

    static func cancelEditing() {
        model?.cancelEditing()
    }

    static func update(
        snapshot: Snapshot,
        layouts: [String: DesktopMiniLayout],
        persistentDesktopNames: [String],
        desktopLabels: DesktopLabels,
        activeSetupName: String?,
        focusedWindowId: Int?,
        isReadOnly: Bool,
        shortcuts: ShortcutIndex,
        showAccessibilityBanner: Bool
    ) {
        guard let m = model else { return }
        m.snapshot = snapshot
        m.layouts = layouts
        m.persistentDesktopNames = persistentDesktopNames
        m.desktopLabels = desktopLabels
        m.activeSetupName = activeSetupName
        m.focusedWindowId = focusedWindowId
        m.isReadOnly = isReadOnly
        m.shortcuts = shortcuts
        m.showAccessibilityBanner = showAccessibilityBanner
        m.displays = OverviewLayout.assign(snapshot.screens, to: screenFrames, primaryIndex: activeIndex)
        m.drag.snapshot = snapshot
        m.drag.layouts = layouts
        m.drag.pruneStaleFrames(for: snapshot)
        m.rebuildNavigationTargets()
    }

    @discardableResult
    static func cancelDrag() -> Bool {
        model?.drag.cancel() ?? false
    }

    static func hide(animated: Bool = true) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        model?.cancelEditing()
        model?.drag.resetAll()
        model = nil
        screenFrames = []
        panelByDisplay = [:]
        let closing = panels
        panels = []
        guard !closing.isEmpty else { return }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard animated else {
            for p in closing { p.orderOut(nil) }
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = calm ? 0.01 : 0.12
            for p in closing { p.animator().alphaValue = 0 }
        }, completionHandler: {
            Task { @MainActor in
                for p in closing { p.orderOut(nil) }
            }
        })
    }
}
