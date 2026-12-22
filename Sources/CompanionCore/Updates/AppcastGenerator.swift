import Foundation

public struct AppcastItem: Equatable, Sendable {
    public let title: String
    public let shortVersion: String
    public let buildVersion: String
    public let minimumSystemVersion: String
    public let pubDate: String
    public let downloadURL: String
    public let edSignature: String
    public let byteLength: Int
    public let releaseNotesHTML: String?
    public let releaseNotesLink: String?

    public init(
        title: String,
        shortVersion: String,
        buildVersion: String,
        minimumSystemVersion: String = "14.0",
        pubDate: String,
        downloadURL: String,
        edSignature: String,
        byteLength: Int,
        releaseNotesHTML: String? = nil,
        releaseNotesLink: String? = nil
    ) {
        self.title = title
        self.shortVersion = shortVersion
        self.buildVersion = buildVersion
        self.minimumSystemVersion = minimumSystemVersion
        self.pubDate = pubDate
        self.downloadURL = downloadURL
        self.edSignature = edSignature
        self.byteLength = byteLength
        self.releaseNotesHTML = releaseNotesHTML
        self.releaseNotesLink = releaseNotesLink
    }
}

public enum AppcastError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidXML(String)
    case invalidItem(String)

    public var description: String {
        switch self {
        case .invalidXML(let msg): "Invalid appcast XML: \(msg)"
        case .invalidItem(let msg): "Invalid appcast item: \(msg)"
        }
    }
}

/// Pure Sparkle 2 `appcast.xml` generator and updater.
public enum AppcastGenerator {
    public static let defaultTitle = "\(AppInfo.name) Updates"
    public static let defaultLink = AppInfo.repositoryURL
    public static let sparkleNamespace = "http://www.andymatuschak.org/xml-namespaces/sparkle"
    public static let dcNamespace = "http://purl.org/dc/elements/1.1/"

    public static func defaultDownloadURL(forVersion version: String) -> String {
        "\(AppInfo.repositoryURL)/releases/download/v\(version)/\(AppInfo.name)-\(version).zip"
    }

    /// Formats a Unix timestamp as an English UTC RFC 2822 date string for `<pubDate>`.
    public static func formatRFC2822Date(unixSeconds: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(unixSeconds)))
    }

    /// Inserts or updates `item` in `existingXML` (creating a fresh appcast if nil/empty),
    /// replacing any previous entry with the same `shortVersion` or `buildVersion` and sorting newest-first.
    public static func upsert(
        _ item: AppcastItem,
        into existingXML: String?,
        title: String = defaultTitle,
        link: String = defaultLink
    ) throws -> String {
        try validate(item)
        var items: [AppcastItem] = []
        if let existingXML, !existingXML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items = try parseItems(from: existingXML)
        }
        items.removeAll { $0.shortVersion == item.shortVersion || $0.buildVersion == item.buildVersion }
        items.append(item)
        return render(items: items, title: title, link: link)
    }

    public static func render(
        items: [AppcastItem],
        title: String = defaultTitle,
        link: String = defaultLink
    ) -> String {
        let sorted = items.sorted(by: isNewer)
        var lines: [String] = [
            "<?xml version=\"1.0\" encoding=\"utf-8\"?>",
            "<rss version=\"2.0\" xmlns:sparkle=\"\(sparkleNamespace)\" xmlns:dc=\"\(dcNamespace)\">",
            "    <channel>",
            "        <title>\(escapeText(title))</title>",
            "        <link>\(escapeText(link))</link>",
            "        <language>en</language>",
        ]

        for item in sorted {
            lines.append("        <item>")
            lines.append("            <title>\(escapeText(item.title))</title>")
            lines.append("            <pubDate>\(escapeText(item.pubDate))</pubDate>")
            lines.append("            <sparkle:version>\(escapeText(item.buildVersion))</sparkle:version>")
            lines.append("            <sparkle:shortVersionString>\(escapeText(item.shortVersion))</sparkle:shortVersionString>")
            lines.append("            <sparkle:minimumSystemVersion>\(escapeText(item.minimumSystemVersion))</sparkle:minimumSystemVersion>")
            if let notes = item.releaseNotesHTML, !notes.isEmpty {
                let safeCDATA = notes.replacingOccurrences(of: "]]>", with: "]]]]><![CDATA[>")
                lines.append("            <description><![CDATA[\(safeCDATA)]]></description>")
            }
            if let notesLink = item.releaseNotesLink, !notesLink.isEmpty {
                lines.append("            <sparkle:releaseNotesLink>\(escapeText(notesLink))</sparkle:releaseNotesLink>")
            }
            lines.append(
                "            <enclosure url=\"\(escapeAttribute(item.downloadURL))\" "
                    + "length=\"\(item.byteLength)\" "
                    + "type=\"application/octet-stream\" "
                    + "sparkle:edSignature=\"\(escapeAttribute(item.edSignature))\" />"
            )
            lines.append("        </item>")
        }

        lines.append("    </channel>")
        lines.append("</rss>")
        return lines.joined(separator: "\n") + "\n"
    }

    public static func parseItems(from xml: String) throws -> [AppcastItem] {
        let delegate = ParserDelegate()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        guard parser.parse() else {
            let msg = parser.parserError?.localizedDescription ?? "unknown XML parse error"
            throw AppcastError.invalidXML(msg)
        }
        if let itemError = delegate.itemError {
            throw itemError
        }
        return delegate.items
    }

    private static func validate(_ item: AppcastItem) throws {
        guard !item.shortVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AppcastError.invalidItem("shortVersion must not be empty")
        }
        guard !item.buildVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AppcastError.invalidItem("buildVersion must not be empty")
        }
        guard !item.downloadURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AppcastError.invalidItem("downloadURL must not be empty")
        }
        guard !item.edSignature.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AppcastError.invalidItem("edSignature must not be empty")
        }
        guard item.byteLength > 0 else {
            throw AppcastError.invalidItem("byteLength must be positive")
        }
    }

    private static func isNewer(_ lhs: AppcastItem, _ rhs: AppcastItem) -> Bool {
        if let lb = Int(lhs.buildVersion), let rb = Int(rhs.buildVersion), lb != rb {
            return lb > rb
        }
        if let lv = try? ReleaseVersion.parse(lhs.shortVersion),
           let rv = try? ReleaseVersion.parse(rhs.shortVersion),
           lv != rv
        {
            return lv > rv
        }
        return lhs.shortVersion > rhs.shortVersion
    }

    private static func escapeText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func escapeAttribute(_ text: String) -> String {
        escapeText(text)
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private final class ParserDelegate: NSObject, XMLParserDelegate {
        var items: [AppcastItem] = []
        var itemError: AppcastError?

        private var insideItem = false
        private var currentElement = ""
        private var buffer = ""

        private var title = ""
        private var pubDate = ""
        private var buildVersion = ""
        private var shortVersion = ""
        private var minSystemVersion = "14.0"
        private var downloadURL = ""
        private var edSignature = ""
        private var byteLength = 0
        private var descriptionText: String?
        private var releaseNotesLink: String?

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            if elementName == "item" {
                insideItem = true
                title = ""
                pubDate = ""
                buildVersion = ""
                shortVersion = ""
                minSystemVersion = "14.0"
                downloadURL = ""
                edSignature = ""
                byteLength = 0
                descriptionText = nil
                releaseNotesLink = nil
                currentElement = ""
                buffer = ""
                return
            }
            guard insideItem else { return }
            currentElement = elementName
            buffer = ""
            if elementName == "enclosure" {
                downloadURL = attributeDict["url"] ?? ""
                edSignature = attributeDict["sparkle:edSignature"] ?? ""
                byteLength = Int(attributeDict["length"] ?? "") ?? 0
                if let attrVer = attributeDict["sparkle:version"], buildVersion.isEmpty {
                    buildVersion = attrVer
                }
                if let attrShort = attributeDict["sparkle:shortVersionString"], shortVersion.isEmpty {
                    shortVersion = attrShort
                }
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard insideItem else { return }
            buffer += string
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            guard insideItem, let text = String(data: CDATABlock, encoding: .utf8) else { return }
            buffer += text
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            if elementName == "item" {
                insideItem = false
                if shortVersion.isEmpty || buildVersion.isEmpty || downloadURL.isEmpty || edSignature.isEmpty || byteLength <= 0 {
                    itemError = .invalidItem("missing required fields in <item> \"\(title)\"")
                    parser.abortParsing()
                    return
                }
                items.append(AppcastItem(
                    title: title,
                    shortVersion: shortVersion,
                    buildVersion: buildVersion,
                    minimumSystemVersion: minSystemVersion,
                    pubDate: pubDate,
                    downloadURL: downloadURL,
                    edSignature: edSignature,
                    byteLength: byteLength,
                    releaseNotesHTML: descriptionText,
                    releaseNotesLink: releaseNotesLink
                ))
                return
            }
            guard insideItem else { return }
            let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            switch elementName {
            case "title": title = trimmed
            case "pubDate": pubDate = trimmed
            case "sparkle:version": buildVersion = trimmed
            case "sparkle:shortVersionString": shortVersion = trimmed
            case "sparkle:minimumSystemVersion":
                if !trimmed.isEmpty { minSystemVersion = trimmed }
            case "description":
                descriptionText = buffer
            case "sparkle:releaseNotesLink":
                if !trimmed.isEmpty { releaseNotesLink = trimmed }
            default:
                break
            }
            currentElement = ""
            buffer = ""
        }
    }
}
