import AppKit
import CompanionCore
import SwiftUI

/// Settings → Logitech: read-only Logi Options+ detection, suggested MX Vertical & MX Keys Mini mappings
/// with live shortcuts and copyable `hangar://` URLs, and concise setup steps.
struct LogitechSettingsView: View {
    let model: AppModel
    let onSwitchTab: (SettingsTab) -> Void

    @State private var selectedDevice: LogitechDevice = .mxVertical
    @State private var copiedToken: String?
    @State private var showAllURLs = false

    private var guide: LogitechGuide {
        LogitechGuide.build(
            appHotkeys: model.allActiveAppHotkeys,
            shortcuts: model.shortcuts,
            desktops: model.availableDesktops,
            setups: model.setups,
            desktopLabels: model.desktopLabels
        )
    }

    var body: some View {
        Form {
            statusSection
            suggestedMappingsSection
            setupStepsSection
            allURLsSection
        }
        .formStyle(.grouped)
        .onAppear { model.refreshLogiOptionsStatus() }
    }

    // MARK: Sections

    private var statusSection: some View {
        Section {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: model.logiOptionsStatus.isInstalled ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(model.logiOptionsStatus.isInstalled ? .green : .orange)

                VStack(alignment: .leading, spacing: 2) {
                    Text(model.logiOptionsStatus.isInstalled ? "Logi Options+ is installed" : "Logi Options+ was not found")
                        .font(.body.weight(.medium))
                    if let path = model.logiOptionsStatus.appPath {
                        Text(path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Install Logi Options+ to assign buttons on MX Vertical and keys on MX Keys Mini.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                if model.logiOptionsStatus.isInstalled {
                    Button("Open Logi Options+") {
                        model.openLogiOptionsPlus()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                } else {
                    Button("Check again") {
                        model.refreshLogiOptionsStatus()
                    }
                    .controlSize(.regular)
                    if let url = URL(string: LogiOptionsDetector.downloadURLString) {
                        Button("Download…") {
                            NSWorkspace.shared.open(url)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                    }
                }
            }
            .padding(.vertical, 2)
        } header: {
            Text("Logi Options+")
        } footer: {
            Text("Hangar detects Logi Options+ read-only and never touches its configuration files.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var suggestedMappingsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Picker("Device", selection: $selectedDevice) {
                    ForEach(LogitechDevice.allCases) { device in
                        Label(device.name, systemImage: device.symbol).tag(device)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)

                Text(selectedDevice.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)

            ForEach(guide.mappings(for: selectedDevice)) { mapping in
                mappingRow(mapping)
            }
        } header: {
            Text("Suggested Mappings")
        } footer: {
            Text("Use the keystroke for direct button or gesture assignments, or copy the hangar:// URL for Smart Actions and Apple Shortcuts.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var setupStepsSection: some View {
        Section("How to Assign in Logi Options+") {
            VStack(alignment: .leading, spacing: 10) {
                stepRow(
                    number: "1",
                    title: "Direct button, key, or mouse gesture (fastest)",
                    detail: "Open Logi Options+, select \(selectedDevice.name), and keep All Applications selected at the top so Hangar works from any app. Click a button or key, choose Keyboard shortcut, and press the shortcut shown above."
                )
                Divider()
                stepRow(
                    number: "2",
                    title: "MX Vertical 4-way gestures",
                    detail: "Set any mouse button to Gestures to get five triggers from one button: click plus hold-and-move Up, Down, Left, or Right — each sending a Hangar or AeroSpace shortcut."
                )
                Divider()
                stepRow(
                    number: "3",
                    title: "Smart Actions and hangar:// URLs (no hotkey needed)",
                    detail: "Copy any hangar:// URL above for Smart Actions, Apple Shortcuts, Raycast, or scripts (open 'hangar://overview'). If an Options+ Smart Action only offers Open File, point it at an Apple Shortcut or .inetloc file that opens the URL."
                )
            }
            .padding(.vertical, 4)
        }
    }

    private var allURLsSection: some View {
        Section("All Action URLs") {
            DisclosureGroup("Browse all \(guide.totalURLCount) hangar:// URLs", isExpanded: $showAllURLs) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(guide.urlSections) { section in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(section.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)

                            ForEach(section.items) { item in
                                HStack(spacing: 8) {
                                    Text(item.title)
                                        .font(.callout)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    if let key = item.shortcutDisplay {
                                        keyCap(key)
                                    }
                                    urlPill(item.urlString, copyId: item.id)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
                .padding(.top, 6)
            }
        }
    }

    // MARK: Row Components

    private func mappingRow(_ mapping: LogitechMapping) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(mapping.actionTitle)
                        .font(.body.weight(.medium))
                    Text(mapping.control)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                if let key = mapping.shortcutDisplay {
                    HStack(spacing: 6) {
                        keyCap(key)
                        copyButton(
                            label: "Copy key",
                            token: "key:\(mapping.id)",
                            value: key,
                            help: "Copy the shortcut label \(key)"
                        )
                    }
                } else {
                    HStack(spacing: 6) {
                        Text("No shortcut")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if mapping.target != .urlOnly {
                            Button("Set key…") {
                                jumpToShortcutEditor(for: mapping.target)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                urlPill(mapping.urlString, copyId: "url:\(mapping.id)")
                Spacer(minLength: 0)
            }

            if let note = mapping.note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }

    private func stepRow(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.primary.opacity(0.08)))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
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

    private func urlPill(_ urlString: String, copyId: String) -> some View {
        HStack(spacing: 6) {
            Text(urlString)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.05)))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )

            copyButton(
                label: "Copy URL",
                token: copyId,
                value: urlString,
                help: "Copy \(urlString) to clipboard"
            )
        }
    }

    private func copyButton(label: String, token: String, value: String, help: String) -> some View {
        let isCopied = copiedToken == token
        return Button {
            copyToClipboard(value, token: token)
        } label: {
            Label(isCopied ? "Copied" : label, systemImage: isCopied ? "checkmark" : "doc.on.doc")
                .font(.caption)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .help(help)
    }

    private func copyToClipboard(_ value: String, token: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        copiedToken = token
        Task {
            try? await Task.sleep(for: .milliseconds(1500))
            if copiedToken == token {
                copiedToken = nil
            }
        }
    }

    private func jumpToShortcutEditor(for target: LogitechShortcutTarget) {
        switch target {
        case .hangarAction:
            onSwitchTab(.general)
        case .aeroSpaceCommand:
            onSwitchTab(.shortcuts)
        case .urlOnly:
            break
        }
    }
}
