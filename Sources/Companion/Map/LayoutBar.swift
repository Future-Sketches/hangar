import CompanionCore
import SwiftUI

/// Layout buttons for the focused window and desktop.
struct LayoutBar: View {
    let model: AppModel

    private var canAct: Bool { model.focusedWindowId != nil && !model.isReadOnly }

    private var target: FocusedTargetLabel {
        FocusedTargetLabel.describe(
            windowId: model.focusedWindowId,
            desktopId: model.focusedDesktop,
            in: model.snapshot,
            labels: model.desktopLabels
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            targetHeader
            HStack(spacing: 6) {
                Text("Put next to")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                ForEach(Direction.allCases, id: \.self) { d in
                    directionButton(symbol: Self.arrow[d]!, title: Self.joinTitle[d]!, command: "join-with \(d.rawValue)") { id in
                        .joinWith(id, d)
                    }
                }
                Spacer(minLength: 0)
            }
            FlowRow(spacing: 6) {
                labeledButton(symbol: "rectangle.split.2x1", shortLabel: "Tiles", title: "Side by side ↔ stacked",
                              command: "layout tiles horizontal vertical") { .toggleOrientation($0) }
                labeledButton(symbol: "square.stack", shortLabel: "Tabs", title: "Stack like tabs",
                              command: "layout accordion horizontal vertical") { .toggleAccordion($0) }
                desktopButton(symbol: "equal.square", shortLabel: "Equal", title: "Same size",
                              command: "balance-sizes") { .balanceSizes(workspace: $0) }
                desktopButton(symbol: "arrow.uturn.backward.square", shortLabel: "Reset splits", title: "Undo all splits",
                              command: "flatten-workspace-tree") { .flatten(workspace: $0) }
                labeledButton(symbol: "macwindow.on.rectangle", shortLabel: "Float", title: "Float or snap back to the grid",
                              command: "layout floating tiling") { .toggleFloating($0) }
                moveMenu
            }
        }
    }

    private var targetHeader: some View {
        HStack(spacing: 6) {
            if target.hasWindow {
                Image(nsImage: AppIcons.icon(bundleId: target.bundleId))
                    .resizable()
                    .frame(width: 14, height: 14)
                Text("Focused:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(target.appName ?? "")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                if let desk = target.desktopId {
                    Text("· \(model.desktopLabels.desktopTitle(for: desk))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Text(target.text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    /// Moving the focused window without dragging: the same choices as the right-click menu.
    private var moveMenu: some View {
        Menu {
            if let id = model.focusedWindowId, let snapshot = model.snapshot {
                MoveMenuItems(targets: MoveTargets.for(window: id, in: snapshot, labels: model.desktopLabels)) { model.dropWindow(id, on: $0) }
            }
        } label: {
            Label("Move", systemImage: "arrow.up.right.square")
                .font(.system(size: 11, weight: .medium))
                .frame(minHeight: 20)
        }
        .menuStyle(.borderedButton)
        .controlSize(.small)
        .hoverHighlight()
        .fixedSize(horizontal: true, vertical: false)
        .disabled(!canAct)
        .help("Move the focused window to another desktop or screen")
        .accessibilityLabel("Move the focused window")
    }

    private static let arrow: [Direction: String] = [.left: "arrow.left", .right: "arrow.right", .up: "arrow.up", .down: "arrow.down"]
    private static let joinTitle: [Direction: String] = [
        .left: "Put next to the window on the left", .right: "Put next to the window on the right",
        .up: "Put next to the window above", .down: "Put next to the window below",
    ]

    private func help(_ title: String, _ command: String) -> String {
        guard let keys = model.shortcuts.shortcut(forCommand: command) else { return title }
        return "\(title) (\(keys))"
    }

    private func directionButton(symbol: String, title: String, command: String, action: @escaping (Int) -> AeroAction) -> some View {
        Button {
            if let id = model.focusedWindowId { Task { await model.perform(action(id)) } }
        } label: {
            Image(systemName: symbol)
                .frame(minWidth: 26, minHeight: 20)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .hoverHighlight()
        .disabled(!canAct)
        .help(help(title, command))
        .accessibilityLabel(title)
    }

    private func labeledButton(
        symbol: String,
        shortLabel: String,
        title: String,
        command: String,
        action: @escaping (Int) -> AeroAction
    ) -> some View {
        Button {
            if let id = model.focusedWindowId { Task { await model.perform(action(id)) } }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11))
                Text(shortLabel)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .frame(minHeight: 20)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .hoverHighlight()
        .fixedSize(horizontal: true, vertical: false)
        .disabled(!canAct)
        .help(help(title, command))
        .accessibilityLabel(title)
    }

    private func desktopButton(
        symbol: String,
        shortLabel: String,
        title: String,
        command: String,
        action: @escaping (String) -> AeroAction
    ) -> some View {
        Button {
            if let ws = model.focusedDesktop { Task { await model.perform(action(ws)) } }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11))
                Text(shortLabel)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .frame(minHeight: 20)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .hoverHighlight()
        .fixedSize(horizontal: true, vertical: false)
        .disabled(model.focusedDesktop == nil || model.isReadOnly)
        .help(help(title, command))
        .accessibilityLabel(title)
    }
}
