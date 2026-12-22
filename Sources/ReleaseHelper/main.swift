import CompanionCore
import Foundation

/// Internal release helper invoked by `scripts/release.sh` so version bumping and Sparkle
/// appcast XML generation reuse the unit-tested `CompanionCore` implementations.
enum ReleaseHelperCLI {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let command = args.first else {
            usageAndExit()
        }

        do {
            switch command {
            case "bump-plist":
                try runBumpPlist(Array(args.dropFirst()))
            case "read-versions":
                try runReadVersions(Array(args.dropFirst()))
            case "upsert-appcast":
                try runUpsertAppcast(Array(args.dropFirst()))
            default:
                fail("Unknown subcommand: \(command)")
            }
        } catch {
            fail("\(error)")
        }
    }

    private static func runBumpPlist(_ args: [String]) throws {
        var plistPath: String?
        var version: String?
        var buildNumber: Int?
        var outPath: String?
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--plist":
                plistPath = try nextArg(args, &i, flag: "--plist")
            case "--version":
                version = try nextArg(args, &i, flag: "--version")
            case "--build":
                let raw = try nextArg(args, &i, flag: "--build")
                guard let n = Int(raw) else { throw VersionBumpError.invalidBuildNumber(raw) }
                buildNumber = n
            case "--out":
                outPath = try nextArg(args, &i, flag: "--out")
            default:
                fail("Unexpected argument: \(args[i])")
            }
            i += 1
        }
        guard let plistPath, let version else {
            fail("bump-plist requires --plist <path> --version <semver> [--build <int>] [--out <path>]")
        }
        let xml = try String(contentsOfFile: plistPath, encoding: .utf8)
        let result = try VersionBump.bumpInfoPlist(xml, toVersion: version, buildNumber: buildNumber)
        let destination = outPath ?? plistPath
        try result.plistXML.write(toFile: destination, atomically: true, encoding: .utf8)
        print("SHORT_VERSION=\(result.newShortVersion)")
        print("BUILD_VERSION=\(result.newBuildVersion)")
        print("PREVIOUS_SHORT_VERSION=\(result.previousShortVersion)")
        print("PREVIOUS_BUILD_VERSION=\(result.previousBuildVersion)")
    }

    private static func runReadVersions(_ args: [String]) throws {
        var plistPath: String?
        var i = 0
        while i < args.count {
            if args[i] == "--plist" {
                plistPath = try nextArg(args, &i, flag: "--plist")
            } else {
                fail("Unexpected argument: \(args[i])")
            }
            i += 1
        }
        guard let plistPath else {
            fail("read-versions requires --plist <path>")
        }
        let xml = try String(contentsOfFile: plistPath, encoding: .utf8)
        let versions = try VersionBump.readVersions(fromInfoPlist: xml)
        print("SHORT_VERSION=\(versions.shortVersion)")
        print("BUILD_VERSION=\(versions.buildVersion)")
    }

    private static func runUpsertAppcast(_ args: [String]) throws {
        var appcastPath: String?
        var shortVersion: String?
        var buildVersion: String?
        var minSystemVersion = "14.0"
        var downloadURL: String?
        var edSignature: String?
        var byteLength: Int?
        var pubDate: String?
        var notesFile: String?
        var notesLink: String?
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--appcast":
                appcastPath = try nextArg(args, &i, flag: "--appcast")
            case "--short-version":
                shortVersion = try nextArg(args, &i, flag: "--short-version")
            case "--build-version":
                buildVersion = try nextArg(args, &i, flag: "--build-version")
            case "--min-system-version":
                minSystemVersion = try nextArg(args, &i, flag: "--min-system-version")
            case "--download-url":
                downloadURL = try nextArg(args, &i, flag: "--download-url")
            case "--ed-signature":
                edSignature = try nextArg(args, &i, flag: "--ed-signature")
            case "--length":
                let raw = try nextArg(args, &i, flag: "--length")
                guard let n = Int(raw), n > 0 else {
                    throw AppcastError.invalidItem("invalid --length \(raw)")
                }
                byteLength = n
            case "--pub-date":
                pubDate = try nextArg(args, &i, flag: "--pub-date")
            case "--notes-file":
                notesFile = try nextArg(args, &i, flag: "--notes-file")
            case "--notes-link":
                notesLink = try nextArg(args, &i, flag: "--notes-link")
            default:
                fail("Unexpected argument: \(args[i])")
            }
            i += 1
        }

        guard let appcastPath, let shortVersion, let buildVersion, let edSignature, let byteLength else {
            fail("upsert-appcast requires --appcast --short-version --build-version --ed-signature --length")
        }

        let resolvedURL = downloadURL ?? AppcastGenerator.defaultDownloadURL(forVersion: shortVersion)
        let resolvedPubDate = pubDate ?? AppcastGenerator.formatRFC2822Date(unixSeconds: Int(Date().timeIntervalSince1970))
        let notesHTML: String? = try notesFile.map { try String(contentsOfFile: $0, encoding: .utf8) }

        let item = AppcastItem(
            title: "\(AppInfo.name) \(shortVersion)",
            shortVersion: shortVersion,
            buildVersion: buildVersion,
            minimumSystemVersion: minSystemVersion,
            pubDate: resolvedPubDate,
            downloadURL: resolvedURL,
            edSignature: edSignature,
            byteLength: byteLength,
            releaseNotesHTML: notesHTML,
            releaseNotesLink: notesLink
        )

        let existing: String? = FileManager.default.fileExists(atPath: appcastPath)
            ? try String(contentsOfFile: appcastPath, encoding: .utf8)
            : nil
        let updated = try AppcastGenerator.upsert(item, into: existing)
        try updated.write(toFile: appcastPath, atomically: true, encoding: .utf8)
        print("UPDATED_APPCAST=\(appcastPath)")
    }

    private static func nextArg(_ args: [String], _ index: inout Int, flag: String) throws -> String {
        index += 1
        guard index < args.count else {
            fail("Missing value for \(flag)")
        }
        return args[index]
    }

    private static func usageAndExit() -> Never {
        fail("Usage: ReleaseHelper <bump-plist|read-versions|upsert-appcast> [options]")
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("ReleaseHelper error: \(message)\n".utf8))
        exit(1)
    }
}

ReleaseHelperCLI.main()
