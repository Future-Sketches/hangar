import AppKit
import CompanionCore
import SwiftUI

/// Settings → About: quiet app info, AeroSpace credit, and opt-in support links (empty URLs are hidden).
struct AboutSettingsView: View {
    private var versionString: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        switch (short, build) {
        case (let s?, let b?) where !s.isEmpty && !b.isEmpty && s != b:
            return "Version \(s) (\(b))"
        case (let s?, _) where !s.isEmpty:
            return "Version \(s)"
        default:
            return "Development build"
        }
    }

    private var hangarLinks: [SupportLink] {
        AppInfo.visibleHangarSupportLinks()
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(AppInfo.name)
                        .font(.title3.weight(.semibold))
                    Text(versionString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("A macOS menu-bar companion for AeroSpace: live screen map, command palette, visual layout overview, per-monitor setups, and safe config editors.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)

                if let aeroURL = URL(string: AeroSpaceInstallation.gitHubURLString) {
                    Link(destination: aeroURL) {
                        HStack {
                            Text("AeroSpace on GitHub")
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("About \(AppInfo.name)")
            }

            Section {
                ForEach(hangarLinks) { link in
                    if let url = URL(string: link.urlString) {
                        Link(destination: url) {
                            HStack {
                                Text(link.title)
                                Spacer()
                                Image(systemName: "arrow.up.right.square")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if let sponsorURL = URL(string: AppInfo.aeroSpaceSponsorsURL) {
                    Link(destination: sponsorURL) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(AppInfo.aeroSpaceSponsorLine)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Image(systemName: "arrow.up.right.square")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Support \(AppInfo.name)")
            }
        }
        .formStyle(.grouped)
    }
}
