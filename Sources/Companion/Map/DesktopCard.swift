import CompanionCore
import SwiftUI

/// One desktop on one screen. A drop target for windows; click goes to the desktop.
struct DesktopCard: View {
    let desktop: Desktop
    let compact: Bool
    let screenId: Int
    let model: AppModel

    @Environment(MapDrag.self) private var drag
    private var targeted: Bool { drag.target == .desktop(desktop.id) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editingLabel = false
    @State private var labelDraft = ""
    @FocusState private var labelFieldFocused: Bool

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 8, style: .continuous) }
    private var spring: Animation? { reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.3) }

    private var cardFill: Color {
        if targeted { return Color.accentColor.opacity(0.22) }
        return desktop.isVisible ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.045)
    }

    private var cardStroke: Color {
        if targeted { return Color.accentColor }
        return desktop.isVisible ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.08)
    }

    private var desktopShortcut: String? {
        model.shortcuts.shortcut(forCommand: "workspace \(desktop.id)")
    }

    private var canTidy: Bool {
        guard desktop.isStray, !desktop.windows.isEmpty, let snapshot = model.snapshot else { return false }
        return !TidyUp.actions(for: desktop.id, in: snapshot).isEmpty
    }

    private var badge: some View {
        let text = compact ? desktop.id : model.desktopLabels.badgeText(for: desktop.id)
        return Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Capsule().fill(desktop.isVisible ? Color.accentColor : Color.primary.opacity(0.14)))
            .foregroundStyle(desktop.isVisible ? Color.white : Color.primary)
            .hoverHighlight(cornerRadius: 8)
            .help("\(model.desktopLabels.desktopTitle(for: desktop.id)) — double-click to edit name")
            .onTapGesture(count: 2) {
                labelDraft = model.desktopLabels.label(for: desktop.id) ?? ""
                editingLabel = true
                labelFieldFocused = true
            }
    }

    @ViewBuilder private var header: some View {
        if editingLabel {
            HStack(spacing: 4) {
                Text(desktop.id)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                TextField("Name", text: $labelDraft)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.mini)
                    .font(.system(size: 11))
                    .focused($labelFieldFocused)
                    .onSubmit { commitLabel() }
                    .onExitCommand { editingLabel = false }
                Button {
                    commitLabel()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .help("Save desktop name")
            }
        } else {
            HStack(spacing: 5) {
                badge
                Spacer(minLength: 0)
                if canTidy {
                    Button("Tidy up") { Task { await model.tidyUp(desktop.id) } }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11, weight: .medium))
                        .help("Move these windows to a regular desktop on this screen")
                } else if !compact, let keys = desktopShortcut {
                    Text(keys)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                        )
                        .lineLimit(1)
                }
            }
        }
    }

    private func commitLabel() {
        model.setDesktopLabel(labelDraft, for: desktop.id)
        editingLabel = false
    }

    @ViewBuilder private var body_: some View {
        if desktop.windows.isEmpty {
            Text("Empty").font(.system(size: 10)).foregroundStyle(.tertiary)
        } else if compact {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 26), spacing: 3)], alignment: .leading, spacing: 3) {
                chips
            }
        } else {
            VStack(spacing: 3) { chips }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            header
            body_
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(cardFill))
        .overlay(shape.strokeBorder(cardStroke, lineWidth: targeted ? 2 : 1))
        .opacity(desktop.isStray ? 0.6 : 1)
        .scaleEffect(targeted ? 1.02 : 1)
        .animation(spring, value: targeted)
        .hoverHighlight(cornerRadius: 8)
        .contentShape(shape)
        .onTapGesture { if !drag.chipJustTapped && !editingLabel { Task { await model.perform(.focusWorkspace(desktop.id)) } } }
        .reportsMapFrame { drag.setFrame($0, desktop: desktop.id, screen: screenId) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(model.desktopLabels.desktopTitle(for: desktop.id)), \(desktop.windows.count) windows")
    }

    @ViewBuilder private var chips: some View {
        ForEach(desktop.windows) { w in
            WindowChip(window: w, compact: compact, isFocused: w.id == model.focusedWindowId,
                       onFocus: { Task { await model.perform(.focusWindow(w.id)) } },
                       onDrop: { model.dropWindow(w.id, on: $0) },
                       targets: model.snapshot.map { MoveTargets.for(window: w.id, in: $0, labels: model.desktopLabels) })
        }
    }
}
