import AppKit
import CompanionCore
import SwiftUI

/// Settings → macOS: read-only detection of native Spaces / Mission Control shortcuts that clash
/// with AeroSpace or Hangar, dual-half dry-run handover (disable in macOS + bind in AeroSpace),
/// upgrade action for Milestone H v1 backups, and exact one-step restore for both halves.
struct MacOSShortcutsSettingsView: View {
    let model: AppModel

    @State private var includeConfusingSpaces = true
    @State private var includeMissionControl = false
    @State private var showMissionControl = false
    @State private var showTakeoverDiff = false
    @State private var showMissingBindingsDiff = false
    @State private var busy = false
    @State private var copiedRestoreURL = false

    private var report: MacOSShortcutsReport {
        model.macOSShortcutsReport ?? MacOSShortcutsReport(items: [])
    }

    private var takeoverPlan: MacOSShortcutsTakeoverPlan {
        model.planMacOSShortcutsTakeover(
            includeConfusingSpaces: includeConfusingSpaces,
            includeMissionControl: includeMissionControl
        )
    }

    private var nonClashingMissionControl: [MacOSShortcutItem] {
        report.enabledItems.filter { !$0.hasClash && $0.definition.category == .missionControl }
    }

    private var restoreURLString: String {
        HangarURL.format(.restoreMacOSShortcuts)
    }

    private var needsAeroSpaceForTakeover: Bool {
        !takeoverPlan.bindingsToAdd.isEmpty && !model.canSaveSettings
    }

    var body: some View {
        Form {
            if let err = model.macOSShortcutsError {
                Section {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let note = model.macOSShortcutsStatusNote {
                Section {
                    Label(
                        note,
                        systemImage: model.macOSShortcutsNeedsLogout ? "exclamationmark.circle.fill" : "checkmark.circle.fill"
                    )
                    .font(.callout)
                    .foregroundStyle(model.macOSShortcutsNeedsLogout ? .orange : .green)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let missing = model.macOSShortcutsMissingBindingsPlan, !missing.isEmpty {
                missingBindingsSection(missing)
            }

            detectedShortcutsSection
            takeoverSection
            if model.macOSShortcutsBackup != nil {
                restoreSection
            }
            missionControlSettingsSection
        }
        .formStyle(.grouped)
        .onAppear { model.refreshMacOSShortcuts() }
    }

    // MARK: Sections

    private func missingBindingsSection(_ plan: MacOSMissingBindingsPlan) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your macOS desktop shortcuts are already turned off, but AeroSpace doesn’t have bindings for them yet. Add them now without restoring and redoing the handover.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    Text("What each key will do in AeroSpace")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(plan.bindingsToAdd) { binding in
                        plannedBindingRow(binding)
                    }
                }

                if !plan.skippedBindings.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Skipped (kept as-is)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                        ForEach(plan.skippedBindings) { skip in
                            skippedBindingRow(skip)
                        }
                    }
                }

                DisclosureGroup("Show AeroSpace config lines", isExpanded: $showMissingBindingsDiff) {
                    tomlDiffLines(plan.bindingsToAdd.map { "+ \($0.tomlLine)" }, tint: .green)
                }
                .font(.caption)

                if !model.canSaveSettings {
                    Label("Start AeroSpace before adding bindings to ~/.aerospace.toml.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Button {
                    addMissingBindings()
                } label: {
                    if busy {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Add the AeroSpace bindings now")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || !model.canSaveSettings)
            }
            .padding(.vertical, 2)
        } header: {
            Text("Finish Handover: Add AeroSpace Bindings")
        } footer: {
            Text("Adds these bindings to [mode.main.binding] via backup, dry-run validation, and live reload, and records them in your existing backup so Restore reverts both halves together.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var detectedShortcutsSection: some View {
        Section {
            if report.clashingItems.isEmpty && report.confusingItems.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No macOS desktop shortcuts clash with AeroSpace.")
                            .font(.body.weight(.medium))
                        Text("All native Space-switching shortcuts are either off or free of clashes.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            } else {
                ForEach(report.clashingItems) { item in
                    detectedRow(item, symbol: "exclamationmark.triangle.fill", tint: .orange)
                }
                ForEach(report.confusingItems) { item in
                    detectedRow(item, symbol: "arrow.left.arrow.right.square", tint: .secondary)
                }
            }

            if !nonClashingMissionControl.isEmpty {
                DisclosureGroup(
                    "Other enabled Mission Control shortcuts (\(nonClashingMissionControl.count))",
                    isExpanded: $showMissionControl
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(nonClashingMissionControl) { item in
                            detectedRow(item, symbol: "rectangle.3.group", tint: .secondary)
                        }
                    }
                    .padding(.top, 4)
                }
                .font(.callout)
            }
        } header: {
            Text("Detected macOS Desktop Shortcuts")
        } footer: {
            Text("Checked read-only against every active AeroSpace mode and Hangar’s own global shortcuts.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var takeoverSection: some View {
        Section {
            Toggle(isOn: $includeConfusingSpaces) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Also hand over macOS Space-switching shortcuts that don’t clash directly")
                    Text("Turns off macOS’s Move left/right a space (⌃←, ⌃→) and Switch to Desktop 1–16, and binds those same keys in AeroSpace so they switch AeroSpace desktops instead.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Toggle(isOn: $includeMissionControl) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Also disable Mission Control and Application windows (⌃↑, ⌃↓)")
                    Text("Turns them off in macOS only — no AeroSpace binding is added (use Hangar Overview to see all screens and desktops).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if takeoverPlan.isEmpty {
                Text("Nothing to change with the current selection.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text(takeoverSummaryTitle)
                        .font(.subheadline.weight(.semibold))

                    if !takeoverPlan.changes.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("1. Turn off in macOS (\(takeoverPlan.changes.count))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(takeoverPlan.changes) { change in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text(change.name)
                                            .font(.callout.weight(.medium))
                                        Spacer(minLength: 8)
                                        keyCap(change.keyDisplay)
                                    }
                                    Text("\(change.beforeSummary) → \(change.afterSummary)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.vertical, 1)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("2. Bind in AeroSpace [mode.main.binding] — what each key will do")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        if takeoverPlan.bindingsToAdd.isEmpty && takeoverPlan.alreadyBound.isEmpty && takeoverPlan.skippedBindings.isEmpty {
                            Text("No AeroSpace bindings need to be added.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        ForEach(takeoverPlan.bindingsToAdd) { binding in
                            plannedBindingRow(binding)
                        }

                        ForEach(takeoverPlan.alreadyBound) { existing in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "checkmark.circle")
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(existing.afterEffect)
                                        .font(.callout)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text("Already bound in AeroSpace (\(existing.key.text) = '\(existing.command)') — kept as-is.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                keyCap(existing.keyDisplay)
                            }
                            .padding(.vertical, 1)
                        }

                        if !takeoverPlan.skippedBindings.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Skipped in AeroSpace (never overwritten)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.orange)
                                ForEach(takeoverPlan.skippedBindings) { skip in
                                    skippedBindingRow(skip)
                                }
                            }
                            .padding(.top, 2)
                        }

                        if !takeoverPlan.bindingsToAdd.isEmpty {
                            DisclosureGroup("Show AeroSpace config lines", isExpanded: $showTakeoverDiff) {
                                tomlDiffLines(takeoverPlan.bindingsToAdd.map { "+ \($0.tomlLine)" }, tint: .green)
                            }
                            .font(.caption)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            if needsAeroSpaceForTakeover {
                Label("Start AeroSpace before handing over shortcuts so Hangar can validate and reload ~/.aerospace.toml.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            FlowRow(spacing: 8, lineSpacing: 8) {
                Button {
                    applyTakeover()
                } label: {
                    if busy {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Hand desktop shortcuts to AeroSpace")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || takeoverPlan.isEmpty || needsAeroSpaceForTakeover)

                Button("Check again") {
                    model.refreshMacOSShortcuts()
                }
                .disabled(busy)
            }
            .padding(.vertical, 2)
        } header: {
            Text("Hand Over to AeroSpace")
        } footer: {
            Text("Adds new bindings through Hangar’s safe config path (backup, dry-run, live reload, one Undo step) and saves the exact previous value of every touched macOS key into Application Support/\(AppInfo.supportDirName)/macos-shortcuts. Existing AeroSpace bindings with different commands are never overwritten.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var restoreSection: some View {
        if let backup = model.macOSShortcutsBackup {
            let preview = model.macOSShortcutsRestorePreview
            let needsAeroSpaceForRestore = !(preview?.bindingsToRemove.isEmpty ?? true) && !model.canSaveSettings
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Saved backup from \(backup.createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.callout.weight(.medium))
                        Spacer(minLength: 8)
                        Text(backupCountSummary(backup))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let preview {
                        if !preview.willRestore.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Will re-enable in macOS (\(preview.willRestore.count))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                ForEach(preview.willRestore) { item in
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text("•").foregroundStyle(.secondary)
                                        Text("\(item.name) — \(item.afterSummary)")
                                            .font(.caption)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }

                        if !preview.bindingsToRemove.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Will remove from AeroSpace [mode.main.binding] (\(preview.bindingsToRemove.count))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                ForEach(preview.bindingsToRemove) { item in
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text("•").foregroundStyle(.secondary)
                                        Text("\(item.keyDisplay) — \(item.label)")
                                            .font(.caption)
                                        Text("(\(item.key) = '\(item.command)')")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }

                        if !preview.handEdited.isEmpty || !preview.handEditedBindings.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Changed since Hangar’s handover (will not be overwritten)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.orange)
                                ForEach(preview.handEdited) { item in
                                    Label("\(item.name): \(item.detail)", systemImage: "hand.raised.fill")
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                ForEach(preview.handEditedBindings) { item in
                                    Label("AeroSpace \(item.keyDisplay): \(item.detail)", systemImage: "hand.raised.fill")
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.orange.opacity(0.10)))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.orange.opacity(0.25), lineWidth: 1)
                            )
                        }
                    }

                    if needsAeroSpaceForRestore {
                        Label("Start AeroSpace before restoring so Hangar can remove the bindings it added.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    FlowRow(spacing: 8, lineSpacing: 8) {
                        Button("Restore macOS shortcuts") {
                            runRestore()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || needsAeroSpaceForRestore)

                        Button {
                            copyRestoreURL()
                        } label: {
                            Label(copiedRestoreURL ? "Copied URL" : "Copy restore URL", systemImage: copiedRestoreURL ? "checkmark" : "doc.on.doc")
                        }
                        .disabled(busy)
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text("Restore macOS Shortcuts")
            } footer: {
                Text("One revert puts back your saved macOS shortcuts (keys absent before stay absent) and removes the exact AeroSpace bindings Hangar added (one Undo step). Also available in the Command Palette (“Restore macOS shortcuts”) and via \(restoreURLString).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var missionControlSettingsSection: some View {
        let spaces = report.spacesSettings
        return Section {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Displays have separate Spaces")
                        .font(.body)
                    Text("AeroSpace recommends turning this off for multi-monitor stability. Changing it in macOS always requires logging out.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                statusBadge(spaces.displaysHaveSeparateSpaces ? "On" : "Off")
            }

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Automatically rearrange Spaces based on most recent use")
                        .font(.body)
                    Text("Read-only from com.apple.dock (mru-spaces).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                statusBadge(spaces.automaticallyRearrangeSpaces ? "On" : "Off")
            }

            Button("Open Desktop & Dock Settings…") {
                model.openDesktopAndDockSettings()
            }
        } header: {
            Text("Mission Control Settings (Read-Only)")
        } footer: {
            Text("Hangar never modifies Displays have separate Spaces or Dock Space settings automatically.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Components & Actions

    private var takeoverSummaryTitle: String {
        let m = takeoverPlan.changes.count
        let b = takeoverPlan.bindingsToAdd.count
        var parts: [String] = []
        if m > 0 { parts.append("\(m) macOS \(m == 1 ? "key" : "keys") off") }
        if b > 0 { parts.append("\(b) AeroSpace \(b == 1 ? "binding" : "bindings") added") }
        return "Dry-run preview (\(parts.joined(separator: " + ")))"
    }

    private func backupCountSummary(_ backup: MacOSShortcutsBackup) -> String {
        let k = backup.entries.count
        let b = backup.addedAeroSpaceBindings.count
        if b > 0 {
            return "\(k) macOS \(k == 1 ? "key" : "keys") · \(b) AeroSpace \(b == 1 ? "binding" : "bindings")"
        }
        return "\(k) macOS \(k == 1 ? "key" : "keys")"
    }

    private func plannedBindingRow(_ binding: MacOSHandoverPlannedBinding) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "plus.circle.fill")
                .foregroundStyle(.green)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(binding.afterEffect)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Text(binding.tomlLine)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            keyCap(binding.keyDisplay)
        }
        .padding(.vertical, 1)
    }

    private func skippedBindingRow(_ skip: MacOSHandoverSkippedBinding) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "forward.circle")
                .foregroundStyle(.orange)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(skip.afterEffect)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Text(skip.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            keyCap(skip.keyDisplay)
        }
        .padding(.vertical, 1)
    }

    private func tomlDiffLines(_ lines: [String], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(tint)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.05)))
        .padding(.top, 4)
    }

    private func detectedRow(_ item: MacOSShortcutItem, symbol: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.plainDescription)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                if !item.isPresentInPlist {
                    Text("Active via macOS factory default (not yet written in plist).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)
            keyCap(item.keyDisplay)
        }
        .padding(.vertical, 2)
    }

    private func keyCap(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.08)))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
            )
    }

    private func statusBadge(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.08)))
    }

    private func applyTakeover() {
        busy = true
        Task {
            await model.applyMacOSShortcutsTakeover(
                includeConfusingSpaces: includeConfusingSpaces,
                includeMissionControl: includeMissionControl
            )
            busy = false
        }
    }

    private func addMissingBindings() {
        busy = true
        Task {
            await model.addMissingMacOSAeroSpaceBindings()
            busy = false
        }
    }

    private func runRestore() {
        busy = true
        Task {
            await model.restoreMacOSShortcuts()
            busy = false
        }
    }

    private func copyRestoreURL() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(restoreURLString, forType: .string)
        copiedRestoreURL = true
        Task {
            try? await Task.sleep(for: .milliseconds(1500))
            copiedRestoreURL = false
        }
    }
}
