import Testing
@testable import CompanionCore

@Suite struct VersionBumpTests {
    static let samplePlist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>CFBundleName</key><string>Hangar</string>
        <key>CFBundleIdentifier</key><string>xyz.camarneiro.aerospace-companion</string>
        <key>CFBundleShortVersionString</key><string>0.1.0</string>
        <key>CFBundleVersion</key><string>1</string>
        <key>LSMinimumSystemVersion</key><string>14.0</string>
    </dict>
    </plist>
    """

    @Test func parsesAndComparesSemanticVersions() throws {
        let v1 = try ReleaseVersion.parse("0.1.0")
        let v2 = try ReleaseVersion.parse("0.2.0")
        let v2Beta = try ReleaseVersion.parse("0.2.0-beta.1")
        let v2Beta2 = try ReleaseVersion.parse("0.2.0-beta.2")
        let v10 = try ReleaseVersion.parse("0.10.0")

        #expect(v1.description == "0.1.0")
        #expect(v2Beta.description == "0.2.0-beta.1")
        #expect(v1 < v2Beta)
        #expect(v2Beta < v2Beta2)
        #expect(v2Beta2 < v2)
        #expect(v2 < v10)
    }

    @Test func rejectsMalformedVersions() {
        for bad in ["", "v0.2.0", "0.2", "0.2.0.1", "01.2.0", "1.-2.0", "1.2.three", "1.2.0-"] {
            #expect(throws: VersionBumpError.self) {
                _ = try ReleaseVersion.parse(bad)
            }
        }
    }

    @Test func bumpsShortVersionAndIncrementsBuildNumberPreservingOtherLines() throws {
        let bumped = try VersionBump.bumpInfoPlist(Self.samplePlist, toVersion: "0.2.0")
        #expect(bumped.previousShortVersion == "0.1.0")
        #expect(bumped.newShortVersion == "0.2.0")
        #expect(bumped.previousBuildVersion == 1)
        #expect(bumped.newBuildVersion == 2)
        #expect(bumped.plistXML.contains("<key>CFBundleShortVersionString</key><string>0.2.0</string>"))
        #expect(bumped.plistXML.contains("<key>CFBundleVersion</key><string>2</string>"))
        #expect(bumped.plistXML.contains("<key>CFBundleIdentifier</key><string>xyz.camarneiro.aerospace-companion</string>"))
        #expect(bumped.plistXML.contains("<key>LSMinimumSystemVersion</key><string>14.0</string>"))
    }

    @Test func supportsMultiLinePlistKeyStringFormattingAndExplicitBuildNumber() throws {
        let multiLine = """
        <plist version="1.0">
        <dict>
            <key>CFBundleShortVersionString</key>
            <string>0.2.0</string>
            <key>CFBundleVersion</key>
            <string>7</string>
        </dict>
        </plist>
        """
        let bumped = try VersionBump.bumpInfoPlist(multiLine, toVersion: "0.3.0-rc.1", buildNumber: 12)
        #expect(bumped.previousShortVersion == "0.2.0")
        #expect(bumped.previousBuildVersion == 7)
        #expect(bumped.newShortVersion == "0.3.0-rc.1")
        #expect(bumped.newBuildVersion == 12)
        #expect(bumped.plistXML.contains("<key>CFBundleShortVersionString</key>\n    <string>0.3.0-rc.1</string>"))
        #expect(bumped.plistXML.contains("<key>CFBundleVersion</key>\n    <string>12</string>"))
    }

    @Test func failsWhenRequiredKeysOrBuildNumberAreInvalid() {
        #expect(throws: VersionBumpError.self) {
            _ = try VersionBump.bumpInfoPlist("<plist><dict></dict></plist>", toVersion: "0.2.0")
        }
        #expect(throws: VersionBumpError.self) {
            _ = try VersionBump.bumpInfoPlist(Self.samplePlist, toVersion: "0.2.0", buildNumber: 0)
        }
        let badBuild = Self.samplePlist.replacingOccurrences(of: "<string>1</string>", with: "<string>abc</string>")
        #expect(throws: VersionBumpError.self) {
            _ = try VersionBump.bumpInfoPlist(badBuild, toVersion: "0.2.0")
        }
    }
}
