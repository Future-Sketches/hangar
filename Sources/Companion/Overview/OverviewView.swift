import AppKit
import CompanionCore
import SwiftUI

/// Full-screen blurred backdrop matching Mission Control so underlying apps melt away cleanly.
struct VisualEffectBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .fullScreenUI
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
    }
}

/// Full-screen dimmed layout editor shown on one physical `NSScreen` while the Overview is open.
struct OverviewScreenView: View {
    let displayIndex: Int
    let panelFrame: CGRect
    let isPrimary: Bool
    let model: OverviewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var display: OverviewDisplay? {
        model.displays.first { $0.index == displayIndex }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Heavy Mission-Control-style blur + deep dark scrim; clicking empty space closes Overview.
            VisualEffectBackdrop(material: .fullScreenUI, blendingMode: .behindWindow)
            Rectangle()
                .fill(Color.black.opacity(0.50))
                .contentShape(Rectangle())
                .onTapGesture {
                    if !model.drag.windowJustTapped { model.onBackdropClick() }
                }

            if let display {
                VStack(alignment: .leading, spacing: 14) {
                    header(for: display)

                    if isPrimary && model.showAccessibilityBanner {
                        accessibilityBanner
                    }

                    if display.screens.isEmpty {
                        if isPrimary && model.snapshot.screens.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView().controlSize(.small).tint(.white)
                                Text("Loading desktops…")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            Spacer()
                        }
                    } else {
                        GeometryReader { canvas in
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 24) {
                                    Spacer(minLength: 10)
                                    ForEach(display.screens) { screen in
                                        OverviewScreenSection(
                                            screen: screen,
                                            displayIndex: displayIndex,
                                            showScreenHeader: display.screens.count > 1,
                                            availableHeight: canvas.size.height / CGFloat(max(1, display.screens.count)),
                                            panelFrame: panelFrame,
                                            model: model
                                        )
                                    }
                                    Spacer(minLength: 10)
                                }
                                .frame(maxWidth: .infinity, minHeight: canvas.size.height, alignment: .center)
                            }
                        }
                    }
                    hintBar
                }
                .padding(.horizontal, 36)
                .padding(.top, 40)
                .padding(.bottom, 22)
            }
        }
        .frame(width: panelFrame.width, height: panelFrame.height, alignment: .topLeading)
        .coordinateSpace(.named(OverviewDrag.space))
        .overlay(alignment: .topLeading) {
            OverviewDragPreview(panelFrame: panelFrame, model: model)
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.15), value: model.snapshot)
    }

    private func header(for display: OverviewDisplay) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(display.screens.count == 1 ? display.screens[0].name : display.name)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)

            if let setup = model.activeSetupName {
                Text(setup)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(.white.opacity(0.16)))
            }

            if model.isReadOnly {
                Text("Read-only")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(.orange.opacity(0.20)))
            }

            Spacer()

            if !model.isReadOnly, display.screens.count == 1, let screen = display.screens.first {
                AddDesktopControl(screen: screen, displayIndex: displayIndex, model: model)
            }

            if !model.isReadOnly && isPrimary {
                Button {
                    model.onUndo()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.white.opacity(0.85))
                .help("Undo last config change (restores previous backup)")
            }
        }
    }

    private var accessibilityBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised.circle")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
            Text(AccessibilityPromptState.reason)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
            Spacer(minLength: 8)
            Button("Allow…") { model.onAllowAccessibility() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            Button("Not now") { model.onDismissAccessibility() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.white.opacity(0.85))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(.black.opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
        )
    }

    private var hintBar: some View {
        let compact = panelFrame.width < 900
        let text = compact
            ? "Arrows · Tab · Type to jump · Return select · Esc close"
            : "Arrows to select · Tab for screens · Type label or app to jump · Return or Space to open · Drag to move or split · Esc to close"
        return HStack(spacing: 10) {
            Spacer()
            if !model.filterQuery.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                    Text(model.filterQuery)
                        .font(.system(size: 12, weight: .semibold))
                    Text(model.matchingDesktopCount == 0
                         ? "No matches"
                         : (model.matchingDesktopCount == 1 ? "1 match" : "\(model.matchingDesktopCount) matches"))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.75))
                    Button {
                        model.clearFilter()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    .buttonStyle(.plain)
                    .help("Clear filter (Backspace)")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.accentColor.opacity(0.85)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 1))
            }
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.86))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill(.black.opacity(0.42)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
            Spacer()
        }
    }
}

/// Inline `+ New desktop` pill button that expands into an inline validated text composer (no modal).
private struct AddDesktopControl: View {
    let screen: Screen
    let displayIndex: Int
    let model: OverviewModel

    @FocusState private var fieldFocused: Bool

    private var isAddingHere: Bool { model.addingOnScreenId == screen.id }

    var body: some View {
        if isAddingHere {
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 6) {
                    TextField("Name", text: Binding(
                        get: { model.newDesktopDraft },
                        set: { model.newDesktopDraft = $0; model.newDesktopError = nil }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 96)
                    .controlSize(.small)
                    .focused($fieldFocused)
                    .onSubmit { model.commitAddDesktop(on: screen) }
                    .onAppear { fieldFocused = true }

                    Button("Add") { model.commitAddDesktop(on: screen) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(model.isBusy)

                    Button("Cancel") { model.cancelEditing() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(.white.opacity(0.85))
                }
                if let err = model.newDesktopError {
                    Text(err)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(nsColor: .systemOrange))
                }
            }
        } else {
            Button {
                model.beginAddingDesktop(on: screen, displayIndex: displayIndex)
            } label: {
                Label("New desktop", systemImage: "plus")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(.white.opacity(0.92))
            .help("Add a persistent desktop to your AeroSpace config")
        }
    }
}

private struct OverviewScreenSection: View {
    let screen: Screen
    let displayIndex: Int
    let showScreenHeader: Bool
    let availableHeight: CGFloat
    let panelFrame: CGRect
    let model: OverviewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var targeted: Bool { model.drag.target == .screen(screen.id) }

    private var columnCount: Int {
        OverviewLayout.gridColumns(desktopCount: screen.desktops.count, size: panelFrame.size)
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 220), spacing: 16, alignment: .top), count: columnCount)
    }

    private var cardMinHeight: CGFloat {
        OverviewLayout.cardMinHeight(
            desktopCount: screen.desktops.count,
            columns: columnCount,
            availableHeight: availableHeight
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showScreenHeader {
                HStack(spacing: 10) {
                    Text(screen.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                    Spacer()
                    if !model.isReadOnly {
                        AddDesktopControl(screen: screen, displayIndex: displayIndex, model: model)
                    }
                }
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                ForEach(screen.desktops) { desktop in
                    OverviewDesktopCard(
                        desktop: desktop,
                        screen: screen,
                        displayIndex: displayIndex,
                        minHeight: cardMinHeight,
                        panelFrame: panelFrame,
                        model: model
                    )
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(targeted ? Color.accentColor.opacity(0.16) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(targeted ? Color.accentColor : Color.clear, lineWidth: 2.5)
        )
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.25), value: targeted)
        .reportsOverviewFrame { model.drag.setScreenFrame($0, screenId: screen.id, panelFrame: panelFrame) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Screen \(screen.name)")
    }
}

private struct OverviewDesktopCard: View {
    let desktop: Desktop
    let screen: Screen
    let displayIndex: Int
    let minHeight: CGFloat
    let panelFrame: CGRect
    let model: OverviewModel

    @FocusState private var renameFocused: Bool
    @FocusState private var labelFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var targeted: Bool { model.drag.target == .desktop(desktop.id) }
    private var isLifted: Bool { model.drag.reorderingDesktop == desktop.id }
    private var isInsertionAnchor: Bool { model.drag.reorderAnchorDesktop == desktop.id }
    /// The screen's regular desktops in order: the slots a card can be reordered among.
    private var reorderSlots: [String] { screen.desktops.filter { !$0.isStray }.map(\.id) }
    private var reorderIndex: Int? { reorderSlots.firstIndex(of: desktop.id) }
    private var canReorder: Bool { !model.isReadOnly && reorderIndex != nil && reorderSlots.count > 1 }
    private var isSelected: Bool { model.selectedDesktopId == desktop.id }
    private var isDimmedByFilter: Bool { model.isFilteredOut(desktop.id) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }
    private var isRenaming: Bool { model.renamingDesktopId == desktop.id }
    private var isLabeling: Bool { model.labelingDesktopId == desktop.id }

    private var miniLayout: DesktopMiniLayout {
        if let existing = model.layouts[desktop.id] { return existing }
        var fallback = DesktopLayoutCache()
        return fallback.update(
            snapshot: Snapshot(screens: [Screen(id: screen.id, name: screen.name, desktops: [desktop])]),
            windowBounds: [:],
            displayBounds: []
        )[desktop.id] ?? DesktopMiniLayout(desktopId: desktop.id, source: .schematic, aspectRatio: 1.6, tiles: [])
    }

    private var canTidy: Bool {
        guard desktop.isStray, !desktop.windows.isEmpty, !model.isReadOnly else { return false }
        return !TidyUp.actions(for: desktop.id, in: model.snapshot).isEmpty
    }

    private var otherScreens: [Screen] {
        model.snapshot.screens.filter { $0.id != screen.id }
    }

    private var desktopShortcut: String? {
        model.shortcuts.shortcut(forCommand: "workspace \(desktop.id)")
    }

    private var strokeColor: Color {
        if targeted || isLifted { return Color.accentColor }
        if isSelected { return Color.accentColor }
        if desktop.isVisible { return Color.accentColor.opacity(0.75) }
        return Color.primary.opacity(0.18)
    }

    private var strokeWidth: CGFloat {
        if targeted || isSelected || isLifted { return 3 }
        return desktop.isVisible ? 1.5 : 1
    }

    private var cardAccessibilityLabel: String {
        let target = OverviewNavTarget(
            id: desktop.id,
            screenId: screen.id,
            screenName: screen.name,
            displayIndex: displayIndex,
            frame: .zero,
            isVisible: desktop.isVisible,
            label: model.desktopLabels.label(for: desktop.id),
            appNames: desktop.windows.map(\.appName),
            windowCount: desktop.windows.count
        )
        return OverviewNavigator.voiceOverDescription(for: target, labels: model.desktopLabels)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            cardHeader

            if desktop.windows.isEmpty {
                emptyCanvas
            } else {
                OverviewMiniCanvas(
                    desktop: desktop,
                    layout: miniLayout,
                    panelFrame: panelFrame,
                    model: model
                )
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .background(shape.fill(.thickMaterial))
        .overlay(shape.fill(targeted ? Color.accentColor.opacity(0.16) : Color.clear))
        .overlay(shape.strokeBorder(strokeColor, lineWidth: strokeWidth))
        .overlay {
            if isSelected && !targeted {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.85), lineWidth: 1.5)
                    .padding(-3)
                    .allowsHitTesting(false)
            }
        }
        .opacity(isDimmedByFilter ? 0.32 : (desktop.isStray ? 0.76 : 1))
        .scaleEffect(targeted ? 1.015 : (isLifted && !reduceMotion ? 1.03 : 1))
        .shadow(color: .black.opacity(isLifted ? 0.45 : 0), radius: 18, y: 8)
        .overlay(alignment: model.drag.reorderAnchorTrailing ? .trailing : .leading) {
            if isInsertionAnchor {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: 4)
                    .padding(.vertical, 6)
                    .offset(x: model.drag.reorderAnchorTrailing ? 10 : -10)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        // With Reduce Motion the card stays put: the outline and the insertion bar carry the drag.
        .offset(isLifted && !reduceMotion ? model.drag.reorderTranslation : .zero)
        .zIndex(isLifted ? 1 : 0)
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.25), value: targeted)
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.25), value: isLifted)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isSelected)
        .contentShape(shape)
        .onTapGesture {
            if !model.drag.windowJustTapped && !isRenaming && !isLabeling {
                model.onFocusDesktop(desktop.id)
            }
        }
        .reportsOverviewFrame {
            model.drag.setDesktopFrame($0, desktop: desktop.id, panelFrame: panelFrame)
            model.recordDesktopFrame($0, desktop: desktop.id, panelFrame: panelFrame)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(cardAccessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    @ViewBuilder
    private var cardHeader: some View {
        if isLabeling {
            HStack(spacing: 6) {
                Text("Desktop \(desktop.id)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                TextField("Label (e.g. Mail, Notes)", text: Binding(
                    get: { model.labelDraft },
                    set: { model.labelDraft = $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .focused($labelFocused)
                .onSubmit { model.commitLabel(for: desktop.id) }
                .onAppear { labelFocused = true }

                Button("Save") { model.commitLabel(for: desktop.id) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                Button("Cancel") { model.cancelEditing() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        } else if isRenaming {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    TextField("Desktop name", text: Binding(
                        get: { model.renameDraft },
                        set: { model.renameDraft = $0; model.renameError = nil }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .focused($renameFocused)
                    .onSubmit { model.commitRename(from: desktop.id) }
                    .onAppear { renameFocused = true }

                    Button("Save") { model.commitRename(from: desktop.id) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(model.isBusy)

                    Button("Cancel") { model.cancelEditing() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                if let err = model.renameError {
                    Text(err)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.orange)
                }
            }
        } else {
            HStack(spacing: 7) {
                if canReorder { reorderHandle }

                Text(model.desktopLabels.desktopTitle(for: desktop.id))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(desktop.isVisible ? Color.accentColor : Color.primary.opacity(0.12)))
                    .foregroundStyle(desktop.isVisible ? Color.white : Color.primary)
                    .help("Double-click to set a Hangar label for this desktop")
                    .onTapGesture(count: 2) {
                        model.beginLabeling(desktopId: desktop.id, displayIndex: displayIndex)
                    }

                if desktop.isVisible {
                    Text("Current")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                } else if miniLayout.source == .schematic && !desktop.windows.isEmpty {
                    Text("Approx.")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                        .help("Exact window positions aren't exposed by AeroSpace while a desktop is hidden. Visit this desktop once to capture its real layout.")
                }

                if let keys = desktopShortcut {
                    Text(keys)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                        )
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if canTidy {
                    Button("Tidy up") { model.onTidyUp(desktop.id) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Move these windows to a regular desktop on this screen")
                } else if !desktop.windows.isEmpty {
                    Text(desktop.windows.count == 1 ? "1 window" : "\(desktop.windows.count) windows")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if !model.isReadOnly {
                    desktopMenu
                }
            }
        }
    }

    private var desktopMenu: some View {
        Menu {
            if !desktop.windows.isEmpty {
                Section("Layout") {
                    Button("Make all the same size") {
                        model.onLayoutAction(.balanceSizes(workspace: desktop.id))
                    }
                    Button("Reset splits") {
                        model.onLayoutAction(.flatten(workspace: desktop.id))
                    }
                    if let first = desktop.windows.first {
                        Button("Side by side ↔ stacked") {
                            model.onLayoutAction(.toggleOrientation(first.id))
                        }
                        Button("Stack like tabs") {
                            model.onLayoutAction(.toggleAccordion(first.id))
                        }
                    }
                }
            }

            if !otherScreens.isEmpty {
                Menu("Move desktop to screen") {
                    ForEach(otherScreens) { targetScreen in
                        Button(targetScreen.name) {
                            model.onMoveDesktopToScreen(desktop.id, targetScreen)
                        }
                    }
                }
            }

            if let index = reorderIndex, reorderSlots.count > 1 {
                Button("Move desktop earlier") {
                    model.onReorderDesktop(desktop.id, index - 1, screen)
                }
                .disabled(index == 0)
                Button("Move desktop later") {
                    model.onReorderDesktop(desktop.id, index + 1, screen)
                }
                .disabled(index == reorderSlots.count - 1)
            }

            if !desktop.isStray {
                Divider()
                Button("Set desktop label…") {
                    model.beginLabeling(desktopId: desktop.id, displayIndex: displayIndex)
                }
                Button("Rename AeroSpace workspace…") {
                    model.beginRenaming(desktopId: desktop.id, displayIndex: displayIndex)
                }
            }

            if model.canRemoveDesktop(desktop) {
                Button("Remove empty desktop", role: .destructive) {
                    model.onRemoveDesktop(desktop.id)
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Desktop layout and actions")
    }

    /// Grip next to the title: the only place a desktop drag starts, so it never competes with the
    /// window-tile drag in the canvas or with the tap that focuses the desktop.
    private var reorderHandle: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 18, height: 22)
            .contentShape(Rectangle())
            .help("Drag to reorder this desktop on its screen")
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(OverviewDrag.space))
                    .onChanged { value in
                        model.drag.reorderChanged(
                            desktop: desktop.id,
                            slots: reorderSlots,
                            startLocal: value.startLocation,
                            toLocal: value.location,
                            panelFrame: panelFrame
                        )
                    }
                    .onEnded { value in
                        if let index = model.drag.reorderEnded(atLocal: value.location, panelFrame: panelFrame) {
                            model.onReorderDesktop(desktop.id, index, screen)
                        }
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("Reorder \(model.desktopLabels.desktopTitle(for: desktop.id))")
            .accessibilityHint("Drag to another position on this screen, or use the Move earlier and Move later actions")
            .accessibilityAction(named: "Move earlier") {
                if let index = reorderIndex, index > 0 { model.onReorderDesktop(desktop.id, index - 1, screen) }
            }
            .accessibilityAction(named: "Move later") {
                if let index = reorderIndex, index < reorderSlots.count - 1 {
                    model.onReorderDesktop(desktop.id, index + 1, screen)
                }
            }
    }

    private var emptyCanvas: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.16))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                )

            VStack(spacing: 8) {
                Text("Empty desktop")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                if model.canRemoveDesktop(desktop) {
                    Button("Remove") {
                        model.onRemoveDesktop(desktop.id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Remove this empty desktop from persistent-workspaces")
                }
            }
        }
        .aspectRatio(miniLayout.aspectRatio, contentMode: .fit)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .center)
    }
}

/// Lifted window card under the pointer while dragging. Rendered on every panel whose bounds are
/// near the global cursor so drags glide across monitor edges without clipping.
private struct OverviewDragPreview: View {
    let panelFrame: CGRect
    let model: OverviewModel

    var body: some View {
        if let id = model.drag.windowId,
           let window = model.snapshot.screens.lazy.flatMap(\.desktops).flatMap(\.windows).first(where: { $0.id == id }) {
            let local = OverviewCoords.toLocal(
                globalPoint: model.drag.globalLocation,
                panelFrame: panelFrame,
                canvasMaxY: model.drag.canvasMaxY
            )
            let margin: CGFloat = 240
            if local.x >= -margin && local.x <= panelFrame.width + margin
                && local.y >= -margin && local.y <= panelFrame.height + margin {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Image(nsImage: AppIcons.icon(bundleId: window.bundleId))
                            .resizable()
                            .frame(width: 24, height: 24)
                        Text(window.appName)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.primary.opacity(0.16)))
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 6)

                    if let label = model.drag.targetLabel {
                        Text(label)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.accentColor))
                            .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                    }
                }
                .fixedSize()
                .position(local)
                .allowsHitTesting(false)
            }
        }
    }
}
