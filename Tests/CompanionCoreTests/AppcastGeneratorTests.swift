import Testing
@testable import CompanionCore

@Suite struct AppcastGeneratorTests {
    static let item1 = AppcastItem(
        title: "Hangar 0.1.0",
        shortVersion: "0.1.0",
        buildVersion: "1",
        minimumSystemVersion: "14.0",
        pubDate: "Sun, 20 Dec 2026 12:00:00 +0000",
        downloadURL: AppcastGenerator.defaultDownloadURL(forVersion: "0.1.0"),
        edSignature: "sig010==",
        byteLength: 1_234_567,
        releaseNotesHTML: "<ul><li>Initial release</li></ul>"
    )

    static let item2 = AppcastItem(
        title: "Hangar 0.2.0",
        shortVersion: "0.2.0",
        buildVersion: "2",
        minimumSystemVersion: "14.0",
        pubDate: "Mon, 21 Dec 2026 17:00:00 +0000",
        downloadURL: AppcastGenerator.defaultDownloadURL(forVersion: "0.2.0"),
        edSignature: "sig020==",
        byteLength: 2_345_678,
        releaseNotesHTML: "<ul><li>Added in-app updates &amp; release pipeline</li></ul>"
    )

    @Test func buildsDefaultGitHubReleaseDownloadURL() {
        #expect(
            AppcastGenerator.defaultDownloadURL(forVersion: "0.2.0")
                == "https://github.com/Future-Sketches/hangar/releases/download/v0.2.0/Hangar-0.2.0.zip"
        )
    }

    @Test func formatsRFC2822DateDeterministicallyInUTC() {
        // 2026-12-21T17:10:52Z
        #expect(AppcastGenerator.formatRFC2822Date(unixSeconds: 1_797_873_052) == "Mon, 21 Dec 2026 17:10:52 +0000")
        // Unix epoch
        #expect(AppcastGenerator.formatRFC2822Date(unixSeconds: 0) == "Thu, 01 Jan 1970 00:00:00 +0000")
    }

    @Test func generatesFreshAppcastXMLAndRoundTripsItems() throws {
        let xml = try AppcastGenerator.upsert(Self.item1, into: nil)
        #expect(xml.contains("xmlns:sparkle=\"http://www.andymatuschak.org/xml-namespaces/sparkle\""))
        #expect(xml.contains("<sparkle:version>1</sparkle:version>"))
        #expect(xml.contains("<sparkle:shortVersionString>0.1.0</sparkle:shortVersionString>"))
        #expect(xml.contains("<sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>"))
        #expect(xml.contains("sparkle:edSignature=\"sig010==\""))
        #expect(xml.contains("length=\"1234567\""))
        #expect(xml.contains("<ul><li>Initial release</li></ul>"))

        let parsed = try AppcastGenerator.parseItems(from: xml)
        #expect(parsed == [Self.item1])
    }

    @Test func upsertsNewerVersionFirstAndPreservesOlderReleases() throws {
        let first = try AppcastGenerator.upsert(Self.item1, into: nil)
        let second = try AppcastGenerator.upsert(Self.item2, into: first)
        let parsed = try AppcastGenerator.parseItems(from: second)

        #expect(parsed.count == 2)
        #expect(parsed[0] == Self.item2)
        #expect(parsed[1] == Self.item1)
    }

    @Test func updatingSameVersionReplacesExistingEntryInsteadOfDuplicating() throws {
        let first = try AppcastGenerator.upsert(Self.item1, into: nil)
        let second = try AppcastGenerator.upsert(Self.item2, into: first)

        let rebuiltItem2 = AppcastItem(
            title: "Hangar 0.2.0",
            shortVersion: "0.2.0",
            buildVersion: "2",
            minimumSystemVersion: "14.0",
            pubDate: "Mon, 21 Dec 2026 18:00:00 +0000",
            downloadURL: Self.item2.downloadURL,
            edSignature: "newSig020==",
            byteLength: 2_999_999,
            releaseNotesHTML: "<ul><li>Rebuilt 0.2.0</li></ul>"
        )
        let updated = try AppcastGenerator.upsert(rebuiltItem2, into: second)
        let parsed = try AppcastGenerator.parseItems(from: updated)

        #expect(parsed.count == 2)
        #expect(parsed[0] == rebuiltItem2)
        #expect(parsed[1] == Self.item1)
    }

    @Test func escapesXMLAttributesAndCDATAEndMarkersSafely() throws {
        let tricky = AppcastItem(
            title: "Hangar <0.3.0> & \"More\"",
            shortVersion: "0.3.0",
            buildVersion: "3",
            minimumSystemVersion: "14.0",
            pubDate: "Tue, 22 Dec 2026 09:00:00 +0000",
            downloadURL: "https://example.com/Hangar.zip?a=1&b=2",
            edSignature: "sig&<>\"'",
            byteLength: 42,
            releaseNotesHTML: "<p>Fix array]]&gt; and literal ]]> sequence</p>"
        )
        let xml = try AppcastGenerator.upsert(tricky, into: nil)
        let parsed = try AppcastGenerator.parseItems(from: xml)
        #expect(parsed == [tricky])
    }

    @Test func rejectsInvalidAppcastXML() {
        #expect(throws: AppcastError.self) {
            _ = try AppcastGenerator.parseItems(from: "<rss><broken")
        }
    }
}
