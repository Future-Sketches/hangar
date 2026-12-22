import AppKit
import CompanionCore
import SwiftUI

/// Shared AeroSpace health card used in the menu-bar popover and the Welcome tour's first screen.
/// Shows distinct guidance and actions for not installed, installed-but-not-running, not responding,
/// and read-only (version mismatch) states.
struct AeroSpaceHealthView: View {
    let model: AppModel
    var showHealthyCard: Bool = false

    @State private var copiedInstallCommand = false
    @State private var confirmingRestart = false
    @State private var checking = false

    var body: some View {
        switch model.status {
        case .notInstalled:
            notInstalledView
        case .notRunning:
            notRunningView
        case .notResponding:
            notRespondingView
        case .readOnly(let why):
            readOnlyView(why)
        case .ok:
            if showHealthyCard {
                healthyView
            }
        }
    }

    private var notInstalledView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("AeroSpace isn’t installed", systemImage: "arrow.down.app")
                .font(.headline)

            Text("Hangar needs AeroSpace to tile windows and manage desktops.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Text(AeroSpaceInstallation.brewInstallCommand)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button(copiedInstallCommand ? "Copied" : "Copy") {
                    model.copyBrewInstallCommand()
                    copiedInstallCommand = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.8))
                        copiedInstallCommand = false
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .hoverHighlight()
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))

            FlowRow(spacing: 8, lineSpacing: 6) {
                Button {
                    triggerRecheck()
                } label: {
                    if checking {
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.mini)
                            Text("Checking…")
                        }
                    } else {
                        Text("Check again")
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(checking)
                .fixedSize(horizontal: true, vertical: false)

                Button {
                    model.openAeroSpaceGitHub()
                } label: {
                    Label("AeroSpace on GitHub", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .hoverHighlight()
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }

    private var notRunningView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("AeroSpace isn’t running", systemImage: "exclamationmark.triangle")
                .font(.headline)

            Text("Open AeroSpace and Hangar connects automatically.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            FlowRow(spacing: 8, lineSpacing: 6) {
                Button("Open AeroSpace") {
                    model.openAeroSpace()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                Button(checking ? "Checking…" : "Check again") {
                    triggerRecheck()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .hoverHighlight()
                .disabled(checking)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }

    private var notRespondingView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("AeroSpace isn’t responding", systemImage: "exclamationmark.triangle")
                .font(.headline)

            Text("It is running but not answering, which can happen after a screen is unplugged. Changes and automatic setup switching wait until it answers; this fills in on its own.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if confirmingRestart {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Restart AeroSpace? This quits and reopens AeroSpace; your open windows stay open.")
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    FlowRow(spacing: 8, lineSpacing: 6) {
                        Button("Restart now") {
                            confirmingRestart = false
                            Task { await model.restartAeroSpace() }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)

                        Button("Cancel") {
                            confirmingRestart = false
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .hoverHighlight()
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.orange.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.orange.opacity(0.30), lineWidth: 1))
            } else {
                FlowRow(spacing: 8, lineSpacing: 6) {
                    Button("Restart AeroSpace…") {
                        confirmingRestart = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .hoverHighlight()
                    .fixedSize(horizontal: true, vertical: false)

                    Button(checking ? "Checking…" : "Check again") {
                        triggerRecheck()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .hoverHighlight()
                    .disabled(checking)
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.orange.opacity(0.28), lineWidth: 1))
    }

    private func readOnlyView(_ why: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(why)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if why.contains(AppStatus.minimumSupportedVersion.description) {
                Button {
                    model.openAeroSpaceGitHub()
                } label: {
                    Label("AeroSpace releases on GitHub", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .hoverHighlight()
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.orange.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.orange.opacity(0.28), lineWidth: 1))
    }

    private var healthyView: some View {
        let detail: String = {
            if let screens = model.snapshot?.screens.count, screens > 0 {
                return screens == 1 ? "Connected to 1 screen." : "Connected to \(screens) screens."
            }
            return "Ready to show your screens and shortcuts."
        }()
        return HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("AeroSpace is running").font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func triggerRecheck() {
        checking = true
        Task {
            await model.recheckAeroSpaceHealth()
            checking = false
        }
    }
}
