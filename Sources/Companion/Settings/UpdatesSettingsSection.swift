import CompanionCore
import SwiftUI

/// Isolated Updates section embedded in Settings → General.
struct UpdatesSettingsSection: View {
    let updater: AppUpdater

    var body: some View {
        Section {
            Picker(
                "Update checks",
                selection: Binding(
                    get: { updater.mode },
                    set: { updater.setMode($0) }
                )
            ) {
                ForEach(UpdateMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            Text(updater.mode.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Button("Check for Updates…") {
                    updater.checkForUpdates()
                }
                .disabled(!updater.canCheckForUpdates)

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("Version \(updater.versionSummary)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let checked = updater.lastCheckDate {
                        Text("Last checked \(checked.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            if let note = updater.statusNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Updates")
        }
    }
}
