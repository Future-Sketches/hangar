import Foundation

public struct CommandResult: Sendable, Equatable {
    public let stdout: String
    public let stderr: String
    public let exitCode: Int32

    public init(stdout: String = "", stderr: String = "", exitCode: Int32 = 0) {
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
    }
}

/// Runs the AeroSpace CLI. `args` exclude the binary.
public protocol CommandRunner: Sendable {
    func run(_ args: [String]) async throws -> CommandResult
}

public enum CLIError: Error, Equatable {
    case notInstalled
    case timedOut
    case notRunning(String)
    case failed(CommandResult)
}
