import Foundation

/// Strict semantic version (`MAJOR.MINOR.PATCH` with optional `-prerelease`) for release builds.
public struct ReleaseVersion: Equatable, Comparable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public init(major: Int, minor: Int, patch: Int, prerelease: String? = nil) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    public var description: String {
        if let prerelease {
            return "\(major).\(minor).\(patch)-\(prerelease)"
        }
        return "\(major).\(minor).\(patch)"
    }

    public static func parse(_ raw: String) throws -> ReleaseVersion {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw VersionBumpError.invalidVersion(raw)
        }

        let mainPart: String
        let prereleasePart: String?
        if let dash = trimmed.firstIndex(of: "-") {
            mainPart = String(trimmed[..<dash])
            let pre = String(trimmed[trimmed.index(after: dash)...])
            guard !pre.isEmpty else {
                throw VersionBumpError.invalidVersion(raw)
            }
            let preIdentifiers = pre.split(separator: ".", omittingEmptySubsequences: false)
            for ident in preIdentifiers {
                guard !ident.isEmpty,
                      ident.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
                else {
                    throw VersionBumpError.invalidVersion(raw)
                }
            }
            prereleasePart = pre
        } else {
            mainPart = trimmed
            prereleasePart = nil
        }

        let parts = mainPart.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else {
            throw VersionBumpError.invalidVersion(raw)
        }

        func parseNumeric(_ s: Substring) throws -> Int {
            guard !s.isEmpty, s.allSatisfy({ $0.isASCII && $0.isNumber }) else {
                throw VersionBumpError.invalidVersion(raw)
            }
            if s.count > 1 && s.first == "0" {
                throw VersionBumpError.invalidVersion(raw)
            }
            guard let n = Int(s), n >= 0 else {
                throw VersionBumpError.invalidVersion(raw)
            }
            return n
        }

        return ReleaseVersion(
            major: try parseNumeric(parts[0]),
            minor: try parseNumeric(parts[1]),
            patch: try parseNumeric(parts[2]),
            prerelease: prereleasePart
        )
    }

    public static func < (lhs: ReleaseVersion, rhs: ReleaseVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (_?, nil):
            return true // prerelease < stable
        case (nil, _?):
            return false
        case (let l?, let r?):
            let lParts = l.split(separator: ".")
            let rParts = r.split(separator: ".")
            for (lp, rp) in zip(lParts, rParts) where lp != rp {
                if let li = Int(lp), let ri = Int(rp) {
                    return li < ri
                }
                return lp < rp
            }
            return lParts.count < rParts.count
        }
    }
}

public enum VersionBumpError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidVersion(String)
    case invalidBuildNumber(String)
    case missingKey(String)
    case malformedPlist(String)

    public var description: String {
        switch self {
        case .invalidVersion(let v):
            "Invalid release version \"\(v)\" (expected MAJOR.MINOR.PATCH, e.g. 0.2.0)"
        case .invalidBuildNumber(let b):
            "Invalid CFBundleVersion \"\(b)\" (expected a positive integer)"
        case .missingKey(let k):
            "Info.plist is missing <key>\(k)</key><string>…</string>"
        case .malformedPlist(let msg):
            "Malformed Info.plist: \(msg)"
        }
    }
}

public struct VersionBumpResult: Equatable, Sendable {
    public let plistXML: String
    public let previousShortVersion: String
    public let newShortVersion: String
    public let previousBuildVersion: Int
    public let newBuildVersion: Int
}

/// Lossless `Info.plist` version bumper: updates only `CFBundleShortVersionString` and
/// `CFBundleVersion` string values in place while leaving all other bytes untouched.
public enum VersionBump {
    public static func readVersions(fromInfoPlist xml: String) throws -> (shortVersion: String, buildVersion: Int) {
        let short = try stringValue(forKey: "CFBundleShortVersionString", in: xml)
        let buildRaw = try stringValue(forKey: "CFBundleVersion", in: xml)
        guard let build = Int(buildRaw.trimmingCharacters(in: .whitespacesAndNewlines)), build > 0 else {
            throw VersionBumpError.invalidBuildNumber(buildRaw)
        }
        return (short, build)
    }

    public static func bumpInfoPlist(
        _ xml: String,
        toVersion version: String,
        buildNumber: Int? = nil
    ) throws -> VersionBumpResult {
        let parsed = try ReleaseVersion.parse(version)
        let current = try readVersions(fromInfoPlist: xml)

        let nextBuild: Int
        if let buildNumber {
            guard buildNumber > 0 else {
                throw VersionBumpError.invalidBuildNumber(String(buildNumber))
            }
            nextBuild = buildNumber
        } else {
            nextBuild = current.buildVersion + 1
        }

        var updated = try replaceStringValue(forKey: "CFBundleShortVersionString", with: parsed.description, in: xml)
        updated = try replaceStringValue(forKey: "CFBundleVersion", with: String(nextBuild), in: updated)

        return VersionBumpResult(
            plistXML: updated,
            previousShortVersion: current.shortVersion,
            newShortVersion: parsed.description,
            previousBuildVersion: current.buildVersion,
            newBuildVersion: nextBuild
        )
    }

    private static func valueRange(forKey key: String, in xml: String) throws -> Range<String.Index> {
        let escapedKey = NSRegularExpression.escapedPattern(for: key)
        let pattern = "<key>\(escapedKey)</key>\\s*<string>([^<]*)</string>"
        let regex = try NSRegularExpression(pattern: pattern, options: [])
        let nsRange = NSRange(xml.startIndex..<xml.endIndex, in: xml)
        let matches = regex.matches(in: xml, options: [], range: nsRange)
        guard let first = matches.first else {
            throw VersionBumpError.missingKey(key)
        }
        guard matches.count == 1 else {
            throw VersionBumpError.malformedPlist("duplicate key \(key)")
        }
        guard let range = Range(first.range(at: 1), in: xml) else {
            throw VersionBumpError.malformedPlist("unable to locate string value for \(key)")
        }
        return range
    }

    private static func stringValue(forKey key: String, in xml: String) throws -> String {
        let range = try valueRange(forKey: key, in: xml)
        return String(xml[range])
    }

    private static func replaceStringValue(forKey key: String, with newValue: String, in xml: String) throws -> String {
        let range = try valueRange(forKey: key, in: xml)
        var copy = xml
        copy.replaceSubrange(range, with: newValue)
        return copy
    }
}
