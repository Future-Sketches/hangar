import AppKit
import CompanionCore
import SwiftUI

struct MapView: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var naming = false
    @State private var drag = MapDrag()

    private var mapWidth: CGFloat {
        ScreenGeometry.recommendedMapWidth(for: model.snapshot?.screens.count ?? 1)
    }

    private var popoverWidth: CGFloat {
        min(max(mapWidth + 32, 472), 592)
    }

    private var activeSetupMatchesCurrentScreens: Bool {
        guard let name = model.activeSetupName,
              let setup = model.setups.first(where: { $0.name == name }) else { return false }
        return setup.fingerprint.isSame(as: DisplayWatcher.currentFingerprint())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            switch model.status {
            case .notInstalled, .notRunning, .notResponding:
                AeroSpaceHealthView(model: model, showHealthyCard: false)
                    .padding(.vertical, 4)
            case .readOnly:
                AeroSpaceHealthView(model: model, showHealthyCard: false)
                map
            case .ok:
                if let problem = model.configProblem { ConfigProblemNote(problem: problem, model: model) }
                if let restorePlan = model.pendingWindowRestore, !naming {
                    WindowRestoreOfferBanner(plan: restorePlan, model: model)
                }
                if naming { SaveSetupForm(model: model, naming: $naming) } else { map }
            }
            if model.isReachable && !naming {
                LayoutBar(model: model)
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: popoverWidth)
        .background {
            ZStack {
                Rectangle().fill(.ultraThickMaterial)
                Color(nsColor: .windowBackgroundColor).opacity(0.92)
            }
            .ignoresSafeArea()
        }
        .background(PopoverVisibility { open in
            model.setPopoverOpen(open)
            if !open { drag.cancel() } // a drag cut off by closing must not leave its timer and key monitor running
        })
        .onAppear { model.setPopoverOpen(true) }
        .onDisappear { model.setPopoverOpen(false); drag.cancel() }
    }

    private var header: some View {
        let status = HeaderStatus.describe(
            setupName: model.activeSetupName,
            connectedCount: model.snapshot?.screens.count ?? 0,
            matchesActiveSetup: activeSetupMatchesCurrentScreens
        )
        return HStack(spacing: 8) {
            Text(status.title).font(.headline).lineLimit(1)
            if model.isReachable { SetupsMenu(model: model, naming: $naming) }
            Spacer(minLength: 8)
            if let subtitle = status.subtitle {
                HStack(spacing: 6) {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(status.isUnsavedMismatch ? Color.orange : Color.secondary)
                        .lineLimit(1)
                    if status.isUnsavedMismatch && !naming && !model.isReadOnly && model.isReachable {
                        Button("Save") { naming = true }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("Save the currently connected screens as a setup")
                    }
                }
            }
        }
    }

    @ViewBuilder private var map: some View {
        if let snapshot = model.snapshot {
            let rects = ScreenGeometry.layout(
                snapshot.screens,
                frames: Self.screenFrames(),
                in: CGSize(width: mapWidth, height: 360),
                verticalAlign: .top,
                minCardHeight: 160
            )
            let height = max(140, rects.values.map(\.maxY).max() ?? 140)
            ZStack(alignment: .topLeading) {
                ForEach(snapshot.screens) { screen in
                    if let r = rects[screen.id]?.insetBy(dx: 2, dy: 2) {
                        ScreenView(screen: screen, size: r.size, model: model)
                            .offset(x: r.minX, y: r.minY)
                            .onAppear { drag.setFrame(r, screen: screen.id) }
                            .onChange(of: r) { _, new in drag.setFrame(new, screen: screen.id) }
                    }
                }
            }
            .frame(width: mapWidth, height: height, alignment: .topLeading)
            .coordinateSpace(.named(MapDrag.space))
            .overlay(alignment: .topLeading) { DragPreview(snapshot: snapshot, drag: drag) }
            .environment(drag)
            .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.2), value: snapshot)
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 80)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowRow(spacing: 5, lineSpacing: 5) {
                surfacePill(
                    FooterShortcutLabel.format(title: "Command Palette", hotkey: model.paletteHotkeyText),
                    symbol: "magnifyingglass"
                ) {
                    model.togglePalette()
                }
                surfacePill(
                    FooterShortcutLabel.format(title: "Overview", hotkey: model.overviewHotkeyText),
                    symbol: "rectangle.3.group"
                ) {
                    model.toggleOverviewFromMenu()
                }
                .disabled(!model.isReachable && model.snapshot == nil)
                surfacePill(
                    FooterShortcutLabel.format(title: "Shortcuts", hotkey: nil),
                    symbol: "keyboard"
                ) {
                    Task { await model.showShortcuts() }
                }
                .disabled(!model.isReachable)
                surfacePill(
                    FooterShortcutLabel.format(title: "Show tips", hotkey: nil),
                    symbol: "questionmark.circle"
                ) {
                    model.showTips()
                }
                .help("Open the Hangar quick guide and tips")
            }
            HStack(spacing: 12) {
                Button("Settings…") { model.openSettings() }
                    .buttonStyle(.borderless)
                    .padding(.horizontal, 3)
                    .hoverHighlight(cornerRadius: 4)
                    .fixedSize(horizontal: true, vertical: false)
                Button("Undo last change") { Task { await model.undoLastChange() } }
                    .buttonStyle(.borderless)
                    .padding(.horizontal, 3)
                    .hoverHighlight(cornerRadius: 4)
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(model.isReadOnly || !model.isReachable)
                    .help(model.undoTooltip)
                Menu {
                    Button("Check for Updates…") { model.checkForUpdates() }
                    Divider()
                    Button("Copy diagnostics") { model.copyDiagnostics() }
                    Button("Open backups folder") { model.openBackupsFolder() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize(horizontal: true, vertical: false)
                .help("Diagnostics and backups")
                .accessibilityLabel("More actions")
                Spacer(minLength: 8)
                Button("Quit \(AppInfo.name)") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.borderless)
                    .padding(.horizontal, 3)
                    .hoverHighlight(cornerRadius: 4)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                    .keyboardShortcut("q")
            }
        }
    }

    private func surfacePill(
        _ item: FooterShortcutLabel,
        symbol: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                Text(item.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                if let keycap = item.keycap {
                    Text(keycap)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                        )
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .hoverHighlight(cornerRadius: 7)
        .fixedSize(horizontal: true, vertical: false)
    }

    /// AeroSpace names monitors like macOS names screens.
    static func screenFrames() -> [ScreenFrame] {
        NSScreen.screens.map { ScreenFrame(name: $0.localizedName, frame: $0.frame) }
    }
}

/// The chip under the pointer while dragging; never in the way of the hit test. It is its own view so
/// that the pointer's every move re-renders only this, not the map under it.
private struct DragPreview: View {
    let snapshot: Snapshot
    let drag: MapDrag

    var body: some View {
        if let id = drag.windowId,
           let w = snapshot.screens.lazy.flatMap(\.desktops).flatMap(\.windows).first(where: { $0.id == id }) {
            WindowChip(window: w, compact: false, isFocused: false, onFocus: {}, onDrop: { _ in })
                .preview
                .fixedSize()
                .position(drag.location)
                .allowsHitTesting(false)
                .environment(drag)
        }
    }
}

/// Quiet offer banner shown when a saved setup returns and remembered windows sit on other desktops.
private struct WindowRestoreOfferBanner: View {
    let plan: WindowRestorePlan
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(plan.offerTitle, systemImage: "arrow.uturn.backward.square")
                .font(.callout.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            if let disclosure = plan.disclosureNote {
                Text(disclosure)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            FlowRow(spacing: 8, lineSpacing: 6) {
                Button("Put windows back") {
                    Task { await model.applyPendingWindowRestore() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(model.isReadOnly || !model.isReachable)
                .fixedSize(horizontal: true, vertical: false)

                Button("Dismiss") {
                    model.dismissPendingWindowRestore()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .hoverHighlight()
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.accentColor.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 1))
    }
}

/// Says exactly what is wrong with the config file, and offers the one explicit fix.
struct ConfigProblemNote: View {
    let problem: ConfigProblem
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(problem.message, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            if case .baseTables = problem {
                Button("Move them into this setup") { Task { await model.moveBaseTablesIntoSetup() } }
                    .controlSize(.small)
                    .disabled(model.isReadOnly)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.orange.opacity(0.15)))
    }
}

/// Tells the model when the popover's window really shows or hides (onAppear alone isn't reliable for a
/// menu-bar window that is kept alive between openings).
private struct PopoverVisibility: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> Tracker { Tracker(onChange: onChange) }
    func updateNSView(_ view: Tracker, context: Context) { view.onChange = onChange }

    @MainActor final class Tracker: NSView {
        var onChange: @MainActor (Bool) -> Void
        private var observer: NSObjectProtocol?

        init(onChange: @escaping @MainActor (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { onChange(false); return }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self, weak window] _ in
                MainActor.assumeIsolated {
                    self?.onChange(window?.occlusionState.contains(.visible) ?? false)
                }
            }
        }
    }
}
