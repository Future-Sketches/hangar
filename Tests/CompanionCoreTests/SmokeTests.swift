import Testing
@testable import CompanionCore

@Test func appNameIsHangar() {
    #expect(AppInfo.name == "Hangar")
}

@Test func storageAndConfigCompatibilityInvariantsStayPinned() {
    // Existing Application Support data and ~/.aerospace.toml managed blocks must survive the rename.
    #expect(AppInfo.supportDirName == "AeroSpaceCompanion")
    #expect(ConfigDocument.startMarker == "# >>> aerospace-companion: managed, do not edit")
    #expect(ConfigDocument.endMarker == "# <<< aerospace-companion")
}

@Test func supportLinksHideEmptyHangarURLsAndIncludeAeroSpaceAuthor() {
    #expect(AppInfo.githubSponsorsURL.isEmpty)
    #expect(AppInfo.kofiURL.isEmpty)
    #expect(AppInfo.aeroSpaceSponsorsURL == "https://github.com/sponsors/nikitabobko")
    #expect(AppInfo.visibleHangarSupportLinks().isEmpty)

    let onlyGitHub = AppInfo.visibleHangarSupportLinks(
        githubSponsorsURL: "https://github.com/sponsors/example",
        kofiURL: ""
    )
    #expect(onlyGitHub.map(\.id) == ["github-sponsors"])

    let both = AppInfo.visibleHangarSupportLinks(
        githubSponsorsURL: "https://github.com/sponsors/example",
        kofiURL: "https://ko-fi.com/example"
    )
    #expect(both.map(\.id) == ["github-sponsors", "ko-fi"])
}
