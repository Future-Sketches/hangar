import AppKit
import CompanionCore
import SwiftUI

struct AppRulesSettingsView: View {
    let model: AppModel

    @State private var selectedBundleId = ""
    @State private var selectedAction: AppRuleAction = .desktop("1")
    @State private var pendingUpdates: [String: AppRuleAction] = [:]
    @State private var pendingRemovals = Set<String>()
    @State private var pendingAdditions: [(bundleId: String, action: AppRuleAction)] = []
    @State private var saving = false

    private var managedRules: [ManagedAppRule] {
        model.appRuleEntries.compactMap(\.managed)
    }

    private var customRules: [CustomAppRule] {
        model.appRuleEntries.compactMap(\.custom)
    }

    private var desktops: [String] {
        model.availableDesktops
    }

    private var orderedEdits: [AppRuleEdit] {
        var out: [AppRuleEdit] = []
        for rule in managedRules {
            if pendingRemovals.contains(rule.id) {
                out.append(.remove(id: rule.id))
            } else if let next = pendingUpdates[rule.id], next != rule.action {
                out.append(.update(id: rule.id, action: next))
            }
        }
        for add in pendingAdditions {
            out.append(.add(bundleId: add.bundleId, action: add.action))
        }
        return out
    }

    private var previews: [SettingChangePreview] {
        AppRulesConfig.preview(
            edits: orderedEdits,
            entries: model.appRuleEntries,
            baseText: model.settingsBaseText,
            appNames: model.appNameMap,
            snapshot: model.snapshot,
            desktopLabels: model.desktopLabels
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            addRuleBar
            Divider()
            followSettingBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if managedRules.isEmpty && pendingAdditions.isEmpty {
                        Text("No automatic app rules yet. Pick a running app above to add one.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 24)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(managedRules) { rule in
                                ManagedRuleRow(
                                    bundleId: rule.bundleId,
                                    appName: model.displayName(forBundleId: rule.bundleId),
                                    action: pendingUpdates[rule.id] ?? rule.action,
                                    isRemoved: pendingRemovals.contains(rule.id),
                                    isModified: pendingUpdates[rule.id] != nil && pendingUpdates[rule.id] != rule.action,
                                    desktops: desktops,
                                    desktopLabels: model.desktopLabels,
                                    screenTitle: screenTitle(for:),
                                    canEdit: model.canSaveSettings,
                                    globalFollowEnabled: model.appRuleFollowSettings.globalEnabled,
                                    ruleFollowEnabled: model.isRuleFollowEnabled(for: rule.bundleId),
                                    onToggleRuleFollow: { model.setRuleFollowEnabled($0, for: rule.bundleId) },
                                    onChangeAction: { next in
                                        pendingRemovals.remove(rule.id)
                                        if next == rule.action {
                                            pendingUpdates.removeValue(forKey: rule.id)
                                        } else {
                                            pendingUpdates[rule.id] = next
                                        }
                                    },
                                    onToggleRemove: {
                                        if pendingRemovals.contains(rule.id) {
                                            pendingRemovals.remove(rule.id)
                                        } else {
                                            pendingUpdates.removeValue(forKey: rule.id)
                                            pendingRemovals.insert(rule.id)
                                        }
                                    }
                                )
                                Divider().padding(.leading, 16)
                            }
                            ForEach(pendingAdditions, id: \.bundleId) { add in
                                ManagedRuleRow(
                                    bundleId: add.bundleId,
                                    appName: model.displayName(forBundleId: add.bundleId),
                                    action: add.action,
                                    isRemoved: false,
                                    isModified: true,
                                    desktops: desktops,
                                    desktopLabels: model.desktopLabels,
                                    screenTitle: screenTitle(for:),
                                    canEdit: model.canSaveSettings,
                                    globalFollowEnabled: model.appRuleFollowSettings.globalEnabled,
                                    ruleFollowEnabled: model.isRuleFollowEnabled(for: add.bundleId),
                                    onToggleRuleFollow: { model.setRuleFollowEnabled($0, for: add.bundleId) },
                                    onChangeAction: { next in
                                        if let idx = pendingAdditions.firstIndex(where: { $0.bundleId == add.bundleId }) {
                                            pendingAdditions[idx].action = next
                                        }
                                    },
                                    onToggleRemove: {
                                        pendingAdditions.removeAll { $0.bundleId == add.bundleId }
                                    }
                                )
                                Divider().padding(.leading, 16)
                            }
                        }
                    }

                    if !customRules.isEmpty {
                        customRulesSection
                    }
                }
                .padding(.vertical, 8)
            }

            SettingsPreviewBar(
                previews: previews,
                blockingWarning: nil,
                advisoryWarnings: [],
                canSave: model.canSaveSettings,
                saving: saving,
                onRevert: clearPending,
                onSave: save
            )
        }
        .onAppear { syncDefaults() }
        .onChange(of: model.runningApps) { _, _ in syncDefaults() }
        .onChange(of: model.settingsBaseText) { _, _ in clearPending() }
    }

    private var addRuleBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add rule for a running app")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 10) {
                Picker("App", selection: $selectedBundleId) {
                    if model.runningApps.isEmpty {
                        Text("No running apps found").tag("")
                    } else {
                        ForEach(model.runningApps) { app in
                            HStack(spacing: 6) {
                                Text(app.name)
                            }
                            .tag(app.bundleId)
                        }
                    }
                }
                .labelsHidden()
                .frame(minWidth: 200)

                Text("opens on")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                ActionPicker(
                    selection: $selectedAction,
                    desktops: desktops,
                    desktopLabels: model.desktopLabels,
                    screenTitle: screenTitle(for:)
                )
                .frame(width: 190)

                Button("Add") { stageAddRule() }
                    .buttonStyle(.bordered)
                    .disabled(selectedBundleId.isEmpty || !model.canSaveSettings)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var followSettingBar: some View {
        Toggle(isOn: Binding(
            get: { model.appRuleFollowSettings.globalEnabled },
            set: { model.setGlobalAppRuleFollow($0) }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Follow ruled apps to their desktop when launched or switched to")
                    .font(.callout.weight(.medium))
                Text("Off by default. Switches desktops only when you launch or activate the app (within 2 s) — never for background windows or notifications.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.025))
    }

    private var customRulesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Custom rules (kept as written)")
                    .font(.subheadline.weight(.semibold))
                Text("These rules use extra conditions or commands that Hangar does not manage, so they are always preserved untouched.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)

            ForEach(customRules) { rule in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Image(nsImage: AppIcons.icon(bundleId: rule.bundleId))
                            .resizable()
                            .frame(width: 18, height: 18)
                        Text(rule.bundleId.map { model.displayName(forBundleId: $0) } ?? "Custom rule")
                            .font(.system(size: 13, weight: .medium))
                        Text(rule.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    Text(rule.rawText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func stageAddRule() {
        guard !selectedBundleId.isEmpty else { return }
        if let existing = managedRules.first(where: { $0.bundleId == selectedBundleId }) {
            pendingRemovals.remove(existing.id)
            if selectedAction == existing.action {
                pendingUpdates.removeValue(forKey: existing.id)
            } else {
                pendingUpdates[existing.id] = selectedAction
            }
        } else if let idx = pendingAdditions.firstIndex(where: { $0.bundleId == selectedBundleId }) {
            pendingAdditions[idx].action = selectedAction
        } else {
            pendingAdditions.append((bundleId: selectedBundleId, action: selectedAction))
        }
    }

    private func syncDefaults() {
        if selectedBundleId.isEmpty || !model.runningApps.contains(where: { $0.bundleId == selectedBundleId }) {
            let existingIds = Set(managedRules.map(\.bundleId))
            selectedBundleId = model.runningApps.first(where: { !existingIds.contains($0.bundleId) })?.bundleId
                ?? model.runningApps.first?.bundleId
                ?? ""
        }
        if case .desktop(let ws) = selectedAction, !desktops.contains(ws), let first = desktops.first {
            selectedAction = .desktop(first)
        }
    }

    private func screenTitle(for desktop: String) -> String? {
        guard let snap = model.snapshot, snap.screens.count > 1 else { return nil }
        let titles = MoveTargets.screenTitles(snap.screens)
        guard let screen = snap.screens.first(where: { $0.desktops.contains { $0.id == desktop } }) else { return nil }
        return titles[screen.id]
    }

    private func clearPending() {
        pendingUpdates.removeAll()
        pendingRemovals.removeAll()
        pendingAdditions.removeAll()
    }

    private func save() {
        let edits = orderedEdits
        guard !edits.isEmpty else { return }
        saving = true
        Task {
            let result = await model.saveAppRuleEdits(edits)
            saving = false
            if result == .applied || result == .notConfirmed || result == .unchanged {
                clearPending()
            }
        }
    }
}

private struct ManagedRuleRow: View {
    let bundleId: String
    let appName: String
    let action: AppRuleAction
    let isRemoved: Bool
    let isModified: Bool
    let desktops: [String]
    let desktopLabels: DesktopLabels
    let screenTitle: (String) -> String?
    let canEdit: Bool
    let globalFollowEnabled: Bool
    let ruleFollowEnabled: Bool
    let onToggleRuleFollow: (Bool) -> Void
    let onChangeAction: (AppRuleAction) -> Void
    let onToggleRemove: () -> Void

    private var isDesktopRule: Bool {
        if case .desktop = action { return true }
        return false
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: AppIcons.icon(bundleId: bundleId))
                .resizable()
                .frame(width: 24, height: 24)
                .opacity(isRemoved ? 0.4 : 1)

            VStack(alignment: .leading, spacing: 1) {
                Text(appName)
                    .font(.system(size: 13, weight: .medium))
                    .strikethrough(isRemoved)
                    .foregroundStyle(isRemoved ? .secondary : .primary)
                    .lineLimit(1)
                if appName != bundleId {
                    Text(bundleId)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if isDesktopRule && !isRemoved {
                Toggle("Follow", isOn: Binding(
                    get: { globalFollowEnabled && ruleFollowEnabled },
                    set: { onToggleRuleFollow($0) }
                ))
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .font(.caption)
                .disabled(!globalFollowEnabled)
                .help(globalFollowEnabled
                      ? "Switch to this desktop when you launch or activate \(appName)"
                      : "Turn on “Follow ruled apps to their desktop” above to enable")
            }

            ActionPicker(
                selection: Binding(get: { action }, set: { onChangeAction($0) }),
                desktops: desktops,
                desktopLabels: desktopLabels,
                screenTitle: screenTitle
            )
            .frame(width: 185)
            .disabled(isRemoved || !canEdit)

            Button(action: onToggleRemove) {
                Image(systemName: isRemoved ? "arrow.uturn.backward" : "trash")
                    .foregroundStyle(isRemoved ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.borderless)
            .disabled(!canEdit)
            .help(isRemoved ? "Keep this rule" : "Remove this rule")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(isModified && !isRemoved ? Color.accentColor.opacity(0.06) : Color.clear)
    }
}

private struct ActionPicker: View {
    @Binding var selection: AppRuleAction
    let desktops: [String]
    let desktopLabels: DesktopLabels
    let screenTitle: (String) -> String?

    private var allDesktops: [String] {
        if case .desktop(let ws) = selection, !desktops.contains(ws) {
            return (desktops + [ws]).sorted { $0.compare($1, options: .numeric) == .orderedAscending }
        }
        return desktops
    }

    var body: some View {
        Picker("Destination", selection: $selection) {
            ForEach(allDesktops, id: \.self) { ws in
                let base = desktopLabels.desktopTitle(for: ws)
                let label = screenTitle(ws).map { "\(base) (\($0))" } ?? base
                Text(label).tag(AppRuleAction.desktop(ws))
            }
            Divider()
            Text("Always floating").tag(AppRuleAction.alwaysFloating)
        }
        .labelsHidden()
    }
}
