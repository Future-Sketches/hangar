import AppKit
import CompanionCore
import SwiftUI

/// Native grouped General preferences: Open at login, Hangar global hotkeys, Welcome tour, and Diagnostics.
struct GeneralSettingsView: View {
    let model: AppModel

    @State private var recording: AppHotkeyAction?
    @State private var keyMonitor: Any?
    @State private var warnings: [AppHotkeyAction: String] = [:]

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Open at login", isOn: Binding(
                    get: { model.loginItem.isOn },
                    set: { model.setOpenAtLogin($0) }
                ))
                .disabled(!model.loginItem.canToggle)

                if let note = model.loginItem.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if model.loginItem.needsApproval {
                    Button("Open System Settings") { model.openLoginItemsSettings() }
                }
            }

            Section("Window Layout") {
                Toggle(isOn: Binding(
                    get: { model.showDesktopSwitchHUD },
                    set: { model.setShowDesktopSwitchHUD($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show desktop switch indicator")
                        Text("Briefly shows the current desktop and its apps at the bottom of the screen when you switch desktops.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Toggle(isOn: Binding(
                    get: { model.autoBalanceOverflow },
                    set: { model.setAutoBalanceOverflow($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Auto-balance windows that spill off-screen")
                        Text("Runs balance-sizes once on visible desktops when a tiled window extends past a screen edge after a display or window change.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Toggle(isOn: Binding(
                    get: { model.autoRestoreWindows },
                    set: { model.setAutoRestoreWindows($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Automatically put windows back when a setup returns")
                        Text("Off by default (offers “Put windows back” instead). Never moves windows on desktops you recently touched, and leaves floating or fullscreen windows in place.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Toggle(isOn: Binding(
                    get: { model.appRuleFollowSettings.globalEnabled },
                    set: { model.setGlobalAppRuleFollow($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Follow ruled apps to their desktop")
                        Text("When you launch or activate an app with a desktop rule, switches to that desktop within 2 s. Off by default; configure per-app in Settings → App Rules.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Section {
                ForEach(model.availableDesktops, id: \.self) { ws in
                    HStack(spacing: 10) {
                        Text(ws)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .frame(minWidth: 26)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.primary.opacity(0.10)))

                        TextField(
                            "Add label (e.g. Mail, Notes)",
                            text: Binding(
                                get: { model.desktopLabels.label(for: ws) ?? "" },
                                set: { model.setDesktopLabel($0, for: ws) }
                            )
                        )
                        .textFieldStyle(.roundedBorder)

                        if model.desktopLabels.label(for: ws) != nil {
                            Button {
                                model.setDesktopLabel("", for: ws)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .help("Clear label for Desktop \(ws)")
                        }
                    }
                }
            } header: {
                Text("Desktop Names")
            } footer: {
                Text("Labels are stored in Hangar only — your AeroSpace workspace names and config stay unchanged. Double-click any desktop badge in the menu map or Overview to edit there too.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(AppHotkeyAction.primaryActions) { action in
                    actionHotkeyRow(action, clearLabel: "Reset to default")
                }
            } header: {
                Text("Hangar Shortcuts")
            } footer: {
                Text("Click any shortcut to record a new key combination. Global shortcuts work without Accessibility permission.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(AppHotkeyAction.optionalActions) { action in
                    actionHotkeyRow(action, clearLabel: "Clear")
                }
            } header: {
                Text("Additional Action Shortcuts")
            } footer: {
                Text("Optional global shortcuts for mouse buttons, gestures, or Logi Options+ keystroke assignments. Leave unset unless you want Hangar to claim a key.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            UpdatesSettingsSection(updater: model.updater)

            Section("Help & Diagnostics") {
                HStack(spacing: 10) {
                    Button("Open Welcome Tour") { model.showTips() }
                    Button("Copy Diagnostics Log") { model.copyDiagnostics() }
                    Button("Reveal Backups Folder") { model.openBackupsFolder() }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { model.refreshLoginItem() }
        .onDisappear { stopRecording() }
    }

    private func actionHotkeyRow(_ action: AppHotkeyAction, clearLabel: String) -> some View {
        hotkeyRow(
            title: action.title,
            description: action.description,
            display: model.hotkeyText(for: action) ?? "Not set",
            isUnset: model.hotkeyText(for: action) == nil,
            isRecording: recording == action,
            hasCustom: model.hasCustomHotkey(for: action),
            clearLabel: clearLabel,
            warning: warnings[action],
            onRecord: { toggleRecording(action) },
            onReset: {
                stopRecording()
                warnings.removeValue(forKey: action)
                model.setHotkey(nil, for: action)
            }
        )
    }

    private func hotkeyRow(
        title: String,
        description: String,
        display: String,
        isUnset: Bool,
        isRecording: Bool,
        hasCustom: Bool,
        clearLabel: String,
        warning: String?,
        onRecord: @escaping () -> Void,
        onReset: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body)
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if hasCustom {
                    Button(clearLabel, action: onReset)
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
                        Text(display)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(isUnset ? .secondary : .primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .frame(minWidth: 76)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.08)))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                            )
                    }
                }
                .buttonStyle(.plain)
                .help(isRecording ? "Press a new key combo with modifiers, or Esc to cancel" : "Click to record a new shortcut")
            }

            if let warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
    }

    private func toggleRecording(_ target: AppHotkeyAction) {
        if recording == target {
            stopRecording()
            return
        }
        stopRecording()
        recording = target
        warnings.removeValue(forKey: target)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = Self.modifiers(from: event.modifierFlags)
            if event.keyCode == 53 && mods.isEmpty {
                stopRecording()
                return nil
            }
            guard let recorded = BindingKey.from(keyCode: event.keyCode, modifiers: mods) else {
                return nil
            }
            applyRecorded(recorded, to: target)
            stopRecording()
            return nil
        }
    }

    private func applyRecorded(_ key: BindingKey, to target: AppHotkeyAction) {
        let otherHotkeys: [(name: String, spec: HotkeySpec)] = AppHotkeyAction.allCases.compactMap { action in
            guard action != target, let spec = model.hotkeySpec(for: action) else { return nil }
            return (action.title, spec)
        }
        let validation = AppHotkeyValidator.validate(
            key,
            bindings: model.shortcutBindings,
            otherHotkeys: otherHotkeys
        )
        if !validation.isValid {
            warnings[target] = validation.message
            return
        }
        warnings.removeValue(forKey: target)
        let spec = HotkeySpec(modifiers: key.modifiers, key: key.key)
        model.setHotkey(spec, for: target)
    }

    private func stopRecording() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        recording = nil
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
