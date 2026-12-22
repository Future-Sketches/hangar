import AppKit
import CompanionCore
import SwiftUI

struct ShortcutsSettingsView: View {
    let model: AppModel
    var onOpenMacOSShortcuts: () -> Void = {}

    @State private var selectedMode = "main"
    @State private var searchText = ""
    @State private var pendingRebinds: [String: BindingKey] = [:]
    @State private var recordingId: String?
    @State private var keyMonitor: Any?
    @State private var saving = false

    private var modes: [String] {
        ShortcutConfig.modes(in: model.shortcutBindings)
    }

    private var activeMode: String {
        if modes.contains(selectedMode) { return selectedMode }
        return modes.first ?? "main"
    }

    private var effectiveBindings: [ShortcutBinding] {
        model.shortcutBindings.map { b in
            guard let newKey = pendingRebinds[b.id] else { return b }
            return b.withKey(newKey)
        }
    }

    private var visibleBindings: [ShortcutBinding] {
        let inMode = model.shortcutBindings.filter { $0.mode == activeMode }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return inMode }
        return inMode.filter { b in
            let currentDisplay = (pendingRebinds[b.id]?.display ?? b.displayKey).lowercased()
            let currentText = (pendingRebinds[b.id]?.text ?? b.rawKey).lowercased()
            return b.label.lowercased().contains(q)
                || b.command.lowercased().contains(q)
                || currentDisplay.contains(q)
                || currentText.contains(q)
        }
    }

    private var orderedEdits: [ShortcutEdit] {
        model.shortcutBindings.compactMap { b in
            guard let key = pendingRebinds[b.id] else { return nil }
            return .rebind(id: b.id, newKey: key)
        }
    }

    private var previews: [SettingChangePreview] {
        ShortcutConfig.preview(edits: orderedEdits, bindings: model.shortcutBindings, baseText: model.settingsBaseText)
    }

    private var blockingWarning: String? {
        for b in model.shortcutBindings {
            guard let key = pendingRebinds[b.id] else { continue }
            let clashes = ShortcutConfig.clashes(
                for: key, inMode: b.mode, excludingId: b.id,
                bindings: effectiveBindings, appHotkeys: model.activeAppHotkeys
            )
            if let blocker = clashes.first(where: \.isBlocking) {
                return "\(key.display): \(blocker.message)"
            }
        }
        return nil
    }

    private var advisoryWarnings: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for b in model.shortcutBindings {
            guard let key = pendingRebinds[b.id] else { continue }
            let clashes = ShortcutConfig.clashes(
                for: key, inMode: b.mode, excludingId: b.id,
                bindings: effectiveBindings, appHotkeys: model.activeAppHotkeys
            )
            for c in clashes where !c.isBlocking {
                if seen.insert(c.message).inserted { out.append(c.message) }
            }
        }
        return out
    }

    var body: some View {
        VStack(spacing: 0) {
            filterBar
            if !model.shortcutBindings.isEmpty {
                modeInfoBanner
            }
            if let clashes = model.macOSShortcutsReport?.clashingItems, !clashes.isEmpty {
                macOSClashBanner(count: clashes.count)
            }
            Divider()
            if model.shortcutBindings.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if activeMode == "main" {
                            ForEach(ShortcutCategory.grouped(visibleBindings), id: \.category) { section in
                                Text(section.category.rawValue)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .textCase(.uppercase)
                                    .padding(.horizontal, 16)
                                    .padding(.top, 12)
                                    .padding(.bottom, 4)
                                ForEach(section.bindings) { binding in
                                    shortcutRow(binding)
                                    Divider().padding(.leading, 16)
                                }
                            }
                        } else {
                            ForEach(visibleBindings) { binding in
                                shortcutRow(binding)
                                Divider().padding(.leading, 16)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            SettingsPreviewBar(
                previews: previews,
                blockingWarning: blockingWarning,
                advisoryWarnings: advisoryWarnings,
                canSave: model.canSaveSettings,
                saving: saving,
                onRevert: {
                    stopRecording()
                    pendingRebinds.removeAll()
                },
                onSave: save
            )
        }
        .onChange(of: activeMode) { _, _ in stopRecording() }
        .onChange(of: model.settingsBaseText) { _, _ in
            stopRecording()
            pendingRebinds.removeAll()
        }
        .onDisappear { stopRecording() }
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            if modes.count > 1 {
                Picker("Mode", selection: $selectedMode) {
                    ForEach(modes, id: \.self) { m in
                        Text("\(m.prefix(1).uppercased() + m.dropFirst()) mode").tag(m)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter shortcuts or actions…", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))

            Text("\(visibleBindings.count) shortcuts")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var modeInfoBanner: some View {
        let info = ModeDescriptions.describe(mode: activeMode, bindings: effectiveBindings)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(info.summary)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("What are modes?") { model.showModesHelp() }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                    .fixedSize(horizontal: true, vertical: false)
            }
            HStack(spacing: 8) {
                if let entry = info.entryShortcut {
                    HStack(spacing: 4) {
                        Text("Enter with")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(entry)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.primary.opacity(0.08)))
                    }
                }
                if let exit = info.exitHint {
                    Text(info.entryShortcut == nil ? exit : "· \(exit)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if info.entryShortcut != nil || info.exitHint != nil {
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Text("Click any shortcut on the right to record a new key.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.035))
    }

    private func macOSClashBanner(count: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("\(count) macOS desktop \(count == 1 ? "shortcut clashes" : "shortcuts clash") with your bindings.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Review in macOS…", action: onOpenMacOSShortcuts)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.10))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "keyboard")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text("No shortcuts found in your AeroSpace config.")
                .font(.headline)
            Text("Hangar reads [mode.<name>.binding] tables directly from ~/.aerospace.toml.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func shortcutRow(_ binding: ShortcutBinding) -> some View {
        ShortcutRowView(
            binding: binding,
            pendingKey: pendingRebinds[binding.id],
            isRecording: recordingId == binding.id,
            clashes: clashesFor(binding),
            canEdit: model.canSaveSettings,
            onRecord: { toggleRecording(for: binding) },
            onReset: { pendingRebinds.removeValue(forKey: binding.id) }
        )
    }

    private func clashesFor(_ binding: ShortcutBinding) -> [ShortcutClash] {
        guard let key = pendingRebinds[binding.id] else { return [] }
        return ShortcutConfig.clashes(
            for: key, inMode: binding.mode, excludingId: binding.id,
            bindings: effectiveBindings, appHotkeys: model.activeAppHotkeys
        )
    }

    private func toggleRecording(for binding: ShortcutBinding) {
        if recordingId == binding.id {
            stopRecording()
            return
        }
        stopRecording()
        recordingId = binding.id
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = Self.modifiers(from: event.modifierFlags)
            // Plain Esc cancels recording cleanly.
            if event.keyCode == 53 && mods.isEmpty {
                stopRecording()
                return nil
            }
            guard let recorded = BindingKey.from(keyCode: event.keyCode, modifiers: mods) else {
                return nil
            }
            if recorded == binding.key {
                pendingRebinds.removeValue(forKey: binding.id)
            } else {
                pendingRebinds[binding.id] = recorded
            }
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        recordingId = nil
    }

    private func save() {
        stopRecording()
        let edits = orderedEdits
        guard !edits.isEmpty else { return }
        saving = true
        Task {
            let result = await model.saveShortcutEdits(edits)
            saving = false
            if result == .applied || result == .notConfirmed || result == .unchanged {
                pendingRebinds.removeAll()
            }
        }
    }

    private static func modifiers(from flags: NSEvent.ModifierFlags) -> Set<HotkeyModifier> {
        var mods = Set<HotkeyModifier>()
        if flags.contains(.control) { mods.insert(.ctrl) }
        if flags.contains(.option) { mods.insert(.alt) }
        if flags.contains(.command) { mods.insert(.cmd) }
        if flags.contains(.shift) { mods.insert(.shift) }
        return mods
    }
}

private struct ShortcutRowView: View {
    let binding: ShortcutBinding
    let pendingKey: BindingKey?
    let isRecording: Bool
    let clashes: [ShortcutClash]
    let canEdit: Bool
    let onRecord: () -> Void
    let onReset: () -> Void

    private var shownKey: String { pendingKey?.display ?? binding.displayKey }
    private var isModified: Bool { pendingKey != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(binding.label)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if binding.label != binding.command {
                        Text(binding.command)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)

                if isModified {
                    Button("Reset", action: onReset)
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button(action: onRecord) {
                    if isRecording {
                        Text("Press a key…")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.accentColor))
                    } else {
                        Text(shownKey)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .frame(minWidth: 68)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isModified ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.08))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(
                                        clashes.contains(where: \.isBlocking) ? Color.red
                                            : (isModified ? Color.accentColor : Color.primary.opacity(0.14)),
                                        lineWidth: isModified ? 1.5 : 1
                                    )
                            )
                    }
                }
                .buttonStyle(.plain)
                .disabled(!canEdit)
                .help(isRecording ? "Press a new key combo, or Esc to cancel" : "Click to record a new shortcut")
            }

            ForEach(Array(clashes.enumerated()), id: \.offset) { _, clash in
                Label(clash.message, systemImage: clash.isBlocking ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(clash.isBlocking ? .red : .orange)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(isRecording ? Color.accentColor.opacity(0.06) : Color.clear)
    }
}
