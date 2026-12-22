import Foundation

public struct SemVer: Comparable, Sendable, Equatable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(_ major: Int, _ minor: Int, _ patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public static func < (a: SemVer, b: SemVer) -> Bool {
        (a.major, a.minor, a.patch) < (b.major, b.minor, b.patch)
    }

    public var description: String { "\(major).\(minor).\(patch)" }
}

public struct RunningApp: Codable, Hashable, Sendable, Identifiable {
    public var id: String { bundleId }
    public let bundleId: String
    public let name: String

    public init(bundleId: String, name: String) {
        self.bundleId = bundleId
        self.name = name
    }

    enum CodingKeys: String, CodingKey {
        case bundleId = "app-bundle-id"
        case name = "app-name"
    }

    /// Merges multiple app lists (e.g. CLI `list-apps`, `NSWorkspace`, snapshot windows), deduplicating
    /// by `bundleId`, preferring the first non-empty display name, and sorting alphabetically.
    public static func merged(_ sources: [[RunningApp]]) -> [RunningApp] {
        var byId: [String: String] = [:]
        for list in sources {
            for app in list where !app.bundleId.isEmpty {
                if let existing = byId[app.bundleId], !existing.isEmpty { continue }
                byId[app.bundleId] = app.name
            }
        }
        return byId.map { RunningApp(bundleId: $0.key, name: $0.value.isEmpty ? $0.key : $0.value) }
            .sorted {
                let c = $0.name.localizedCaseInsensitiveCompare($1.name)
                return c == .orderedSame ? $0.bundleId < $1.bundleId : c == .orderedAscending
            }
    }
}

public struct AeroSpaceClient: Sendable {
    public let runner: CommandRunner

    public init(runner: CommandRunner) {
        self.runner = runner
    }

    /// Runs a command; non-zero exit becomes `.notRunning` (server down) or `.failed`.
    @discardableResult
    func exec(_ args: [String]) async throws -> CommandResult {
        let result = try await runner.run(args)
        guard result.exitCode == 0 else {
            // Text from the 0.21.3 binary: "Can't connect to AeroSpace server. Is AeroSpace.app running?"
            let text = (result.stderr + "\n" + result.stdout).lowercased()
            if text.contains("can't connect to aerospace server") {
                throw CLIError.notRunning(result.stderr.isEmpty ? result.stdout : result.stderr)
            }
            throw CLIError.failed(result)
        }
        return result
    }

    private func decode<T: Decodable>(_ type: T.Type, _ args: [String]) async throws -> T {
        let result = try await exec(args)
        return try JSONDecoder().decode(T.self, from: Data(result.stdout.utf8))
    }

    public func version() async throws -> SemVer {
        let result = try await exec(["--version"])
        let first = result.stdout.split(separator: "\n").first.map(String.init) ?? ""
        guard let m = first.firstMatch(of: /(\d+)\.(\d+)\.(\d+)/),
              let a = Int(m.1), let b = Int(m.2), let c = Int(m.3)
        else { throw CLIError.failed(result) }
        return SemVer(a, b, c)
    }

    public func monitors() async throws -> [Monitor] {
        try await decode([Monitor].self, ["list-monitors", "--json"])
    }

    public static let workspacesFormat =
        "%{workspace}%{monitor-id}%{workspace-is-visible}%{workspace-root-container-layout}"
    public static let windowsFormat =
        "%{window-id}%{app-name}%{app-bundle-id}%{window-title}%{workspace}%{monitor-id}%{window-layout}%{window-is-fullscreen}"

    public func workspaces() async throws -> [Workspace] {
        try await decode([Workspace].self, [
            "list-workspaces", "--all", "--json",
            "--format", Self.workspacesFormat,
        ])
    }

    public func windows() async throws -> [Window] {
        try await decode([Window].self, [
            "list-windows", "--all", "--json",
            "--format", Self.windowsFormat,
        ])
    }

    public func apps() async throws -> [RunningApp] {
        let raw = try await decode([RunningApp].self, ["list-apps", "--json"])
        return RunningApp.merged([raw])
    }

    /// The focused window's id, or nil when none is focused (the CLI then fails or returns []).
    /// `--focused` is documented upstream; not probed against a live AeroSpace.
    public func focusedWindowId() async throws -> Int? {
        struct Row: Decodable { let id: Int; enum CodingKeys: String, CodingKey { case id = "window-id" } }
        do {
            let rows = try await decode([Row].self, ["list-windows", "--focused", "--json", "--format", "%{window-id}"])
            return rows.first?.id
        } catch CLIError.failed { return nil }
    }

    public func modes() async throws -> [String] {
        let result = try await exec(["config", "--get", "mode", "--keys"])
        return result.stdout.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    public func bindings(mode: String) async throws -> [String: String] {
        try await decode([String: String].self, ["config", "--get", "mode.\(mode).binding", "--json"])
    }

    public func configPath() async throws -> URL {
        let result = try await exec(["config", "--config-path"])
        return URL(fileURLWithPath: result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
