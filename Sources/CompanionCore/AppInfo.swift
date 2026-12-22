public struct SupportLink: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let urlString: String

    public init(id: String, title: String, urlString: String) {
        self.id = id
        self.title = title
        self.urlString = urlString
    }
}

public enum AppInfo {
    public static let name = "Hangar"
    public static let supportDirName = "AeroSpaceCompanion"

    // Opt-in support links for Hangar; empty rows are hidden in Settings → About.
    public static let githubSponsorsURL = ""
    public static let kofiURL = ""

    public static let aeroSpaceSponsorsURL = "https://github.com/sponsors/nikitabobko"
    public static let aeroSpaceSponsorLine = "Hangar exists because of AeroSpace — consider sponsoring its author"

    /// Returns only the Hangar support links whose URL is non-empty.
    public static func visibleHangarSupportLinks(
        githubSponsorsURL: String = AppInfo.githubSponsorsURL,
        kofiURL: String = AppInfo.kofiURL
    ) -> [SupportLink] {
        var links: [SupportLink] = []
        let gh = githubSponsorsURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !gh.isEmpty {
            links.append(SupportLink(id: "github-sponsors", title: "GitHub Sponsors", urlString: gh))
        }
        let kofi = kofiURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !kofi.isEmpty {
            links.append(SupportLink(id: "ko-fi", title: "Ko-fi", urlString: kofi))
        }
        return links
    }
    public static let bundleIdentifier = "xyz.camarneiro.aerospace-companion"
    public static let repositoryURL = "https://github.com/Future-Sketches/hangar"
    public static let updateFeedURL = "https://github.com/Future-Sketches/hangar/releases/latest/download/appcast.xml"
    public static let updatePublicEDKeyPlaceholder = "REPLACE_WITH_SPARKLE_PUBLIC_ED_KEY"
}
