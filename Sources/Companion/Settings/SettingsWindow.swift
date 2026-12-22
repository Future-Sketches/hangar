import AppKit
import CompanionCore
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "General"
    case shortcuts = "Shortcuts"
    case appRules = "App Rules"
    case logitech = "Logitech"
    case macOS = "macOS"
    case about = "About"
    var id: String { rawValue }
}

@MainActor
enum SettingsWindow {
    private static var window: NSWindow?
    private static var selectedTab: SettingsTab = .shortcuts

    static var isOpen: Bool { window?.isVisible == true }

    static func show(model: AppModel, tab: SettingsTab = .shortcuts) {
        selectedTab = tab
        PalettePanel.hide(animated: false)
        model.closeOverview()

        if let existing = window {
            existing.contentView = NSHostingView(rootView: SettingsRootView(model: model, initialTab: tab))
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            DispatchQueue.main.async { existing.makeFirstResponder(nil) }
        } else {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 740, height: 600),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            win.title = "\(AppInfo.name) Settings"
            win.minSize = NSSize(width: 640, height: 480)
            win.isReleasedWhenClosed = false
            win.contentView = NSHostingView(rootView: SettingsRootView(model: model, initialTab: tab))
            if let f = FloatingPanel.screenInUse()?.visibleFrame {
                win.setFrameOrigin(NSPoint(x: f.midX - 370, y: f.midY - 300))
            } else {
                win.center()
            }
            window = win
            NSApp.activate(ignoringOtherApps: true)
            win.makeKeyAndOrderFront(nil)
            DispatchQueue.main.async { win.makeFirstResponder(nil) }
        }

        Task { await model.refreshSettingsData() }
    }
}

private struct SettingsRootView: View {
    let model: AppModel
    @State private var tab: SettingsTab

    init(model: AppModel, initialTab: SettingsTab) {
        self.model = model
        self._tab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            statusBanner
            Group {
                switch tab {
                case .general:
                    GeneralSettingsView(model: model)
                case .shortcuts:
                    ShortcutsSettingsView(model: model, onOpenMacOSShortcuts: { tab = .macOS })
                case .appRules:
                    AppRulesSettingsView(model: model)
                case .logitech:
                    LogitechSettingsView(model: model, onSwitchTab: { tab = $0 })
                case .macOS:
                    MacOSShortcutsSettingsView(model: model)
                case .about:
                    AboutSettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 640, minHeight: 480)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Picker("Section", selection: $tab) {
                ForEach(SettingsTab.allCases) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 472)

            Spacer()

            Button {
                Task { await model.refreshSettingsData() }
            } label: {
                Label("Reload", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Re-read shortcuts, app rules, and running apps from AeroSpace")

            Button {
                Task { await model.undoLastChange() }
            } label: {
                Label("Undo last change", systemImage: "arrow.uturn.backward")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(model.isReadOnly || !model.isReachable)
            .help("Restore the previous AeroSpace config backup and reload")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }

    @ViewBuilder
    private var statusBanner: some View {
        if let message = bannerMessage {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.14))
            Divider()
        }
    }

    private var bannerMessage: String? {
        switch model.status {
        case .notInstalled:
            return "AeroSpace isn’t installed. Install AeroSpace before saving changes."
        case .notRunning:
            return "AeroSpace isn’t running. Start AeroSpace before saving changes."
        case .notResponding:
            return "AeroSpace isn’t responding right now. Saving is paused until it answers."
        case .readOnly(let why):
            return why
        case .ok:
            return model.settingsLoadError
        }
    }
}

/// Shared bottom bar showing plain-language previews before saving, an optional config diff disclosure,
/// and Revert / Save actions.
struct SettingsPreviewBar: View {
    let previews: [SettingChangePreview]
    let blockingWarning: String?
    let advisoryWarnings: [String]
    let canSave: Bool
    let saving: Bool
    let onRevert: () -> Void
    let onSave: () -> Void

    @State private var showDiff = false

    var body: some View {
        if !previews.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text(previews.count == 1 ? "Preview before saving" : "Preview before saving (\(previews.count) changes)")
                        .font(.subheadline.weight(.semibold))

                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(previews) { item in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("•").foregroundStyle(.secondary)
                                Text(item.summary)
                                    .font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    if let blockingWarning {
                        Label(blockingWarning, systemImage: "xmark.octagon.fill")
                            .font(.callout)
                            .foregroundStyle(.red)
                    }

                    ForEach(advisoryWarnings, id: \.self) { note in
                        Label(note, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    DisclosureGroup("Show config change", isExpanded: $showDiff) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(previews) { item in
                                    VStack(alignment: .leading, spacing: 2) {
                                        ForEach(Array(item.beforeLines.enumerated()), id: \.offset) { _, line in
                                            Text("- \(line)")
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(.red)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        ForEach(Array(item.afterLines.enumerated()), id: \.offset) { _, line in
                                            Text("+ \(line)")
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(.green)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                    .padding(6)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                                }
                            }
                            .padding(.top, 4)
                        }
                        .frame(maxHeight: 130)
                    }
                    .font(.caption)

                    HStack {
                        Text("Validated with AeroSpace dry-run and backed up before applying.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Revert", action: onRevert)
                            .disabled(saving)
                        Button(action: onSave) {
                            if saving {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("Save & Reload")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!canSave || saving || blockingWarning != nil)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }
            .background(.regularMaterial)
        }
    }
}
