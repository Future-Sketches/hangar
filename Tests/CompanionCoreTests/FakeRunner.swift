import Foundation
@testable import CompanionCore

/// Maps args to a result or an error; records every call. Unknown args → exit 0, empty output.
final class FakeRunner: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [[String]: Result<CommandResult, CLIError>] = [:]
    private var _calls: [[String]] = []
    private var hooks: [[String]: @Sendable () -> Void] = [:]
    private var sequences: [[String]: [Result<CommandResult, CLIError>]] = [:]
    private var fallback: Result<CommandResult, CLIError> = .success(CommandResult())

    init(_ responses: [[String]: CommandResult] = [:]) {
        for (k, v) in responses { self.responses[k] = .success(v) }
    }

    func set(_ args: [String], _ result: CommandResult) { lock.lock(); responses[args] = .success(result); lock.unlock() }
    func set(_ args: [String], error: CLIError) { lock.lock(); responses[args] = .failure(error); lock.unlock() }
    /// Successive answers for the same args (the last one repeats once the list runs out).
    func sequence(_ args: [String], _ results: [Result<CommandResult, CLIError>]) {
        lock.lock(); sequences[args] = results; lock.unlock()
    }
    func setFallback(_ r: Result<CommandResult, CLIError>) { lock.lock(); fallback = r; lock.unlock() }
    /// Runs once, while the given call is "in flight" (simulates something else touching files meanwhile).
    func once(during args: [String], _ action: @escaping @Sendable () -> Void) { lock.lock(); hooks[args] = action; lock.unlock() }
    var calls: [[String]] { lock.lock(); defer { lock.unlock() }; return _calls }

    func run(_ args: [String]) async throws -> CommandResult {
        let (r, hook): (Result<CommandResult, CLIError>, (@Sendable () -> Void)?) = lock.withLock {
            _calls.append(args)
            var answer = responses[args] ?? fallback
            if var seq = sequences[args], !seq.isEmpty {
                answer = seq.count > 1 ? seq.removeFirst() : seq[0]
                sequences[args] = seq
            }
            return (answer, hooks.removeValue(forKey: args))
        }
        hook?()
        return try r.get()
    }
}

func fixture(_ name: String) throws -> String {
    guard let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures") else {
        throw CocoaError(.fileNoSuchFile)
    }
    return try String(contentsOf: url, encoding: .utf8)
}

// NOTE: test files must not `import Foundation` next to `import Testing`: the Command Line Tools
// ship a broken `_Testing_Foundation` overlay (empty Modules dir). Foundation helpers live here.
func fileURL(_ path: String) -> URL { URL(fileURLWithPath: path) }
func makeURL(_ string: String) -> URL? { URL(string: string) }
func makeUUID(_ string: String) -> UUID { UUID(uuidString: string)! }
func makeDate(_ epochSeconds: Double) -> Date { Date(timeIntervalSince1970: epochSeconds) }

func makeTempDir() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("companion-tests-" + UUID().uuidString)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func makeSetup(_ name: String, _ fp: ScreenFingerprint, text: String = "", used: Int = 0) -> Setup {
    Setup(id: UUID(), name: name, fingerprint: fp, managedText: text, lastUsed: Date(timeIntervalSince1970: Double(used)))
}

func child(_ dir: URL, _ name: String) -> URL { dir.appendingPathComponent(name) }
func createDir(_ url: URL) { try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
func writeFile(_ text: String, to url: URL) { try! text.write(to: url, atomically: true, encoding: .utf8) }
func readFile(_ url: URL) -> String { try! String(contentsOf: url, encoding: .utf8) }
func fileCount(_ dir: URL) -> Int {
    ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).count
}
/// Stand-in for the Trash: moves the file into `bin`.
func mover(into bin: URL) -> @Sendable (URL) throws -> Void {
    try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    return { url in try FileManager.default.moveItem(at: url, to: bin.appendingPathComponent(url.lastPathComponent)) }
}
typealias FileURL = URL
/// Makes a directory unwritable (or writable again): new files and atomic writes inside it fail.
func setWritable(_ url: URL, _ writable: Bool) {
    try? FileManager.default.setAttributes([.posixPermissions: writable ? 0o755 : 0o555], ofItemAtPath: url.path)
}

/// A subscribe stream the test can feed and end.
final class FakeEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [AsyncStream<AeroEvent>.Continuation] = []
    var made: Int { lock.withLock { continuations.count } }
    func make() -> AsyncStream<AeroEvent> {
        AsyncStream { c in lock.withLock { continuations.append(c) } }
    }
    func send(_ e: AeroEvent) { lock.withLock { continuations.last }?.yield(e) }
    func end() { lock.withLock { continuations.last }?.finish() }
}

/// A fake `aerospace` whose `subscribe` prints one event, writes its pid to `pidFile`, then waits.
func fakeSubscribeBinary(pidFile: URL) -> URL {
    let dir = makeTempDir()
    let bin = child(dir, "aerospace")
    writeFile("""
    #!/bin/sh
    echo $$ > '\(pidFile.path)'
    echo '{"_event":"mode-changed","mode":"main"}'
    exec sleep 60
    """, to: bin)
    try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
    return bin
}

func processIsAlive(pidFile: URL) -> Bool {
    guard let text = try? String(contentsOf: pidFile, encoding: .utf8),
          let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
    return kill(pid, 0) == 0
}

func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }
func fileNames(_ dir: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
}
func fileSize(_ url: URL) -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int) ?? 0
}
/// Every file in `dir` with its bytes: to prove that nothing was written.
func dirSnapshot(_ dir: URL) -> [String: [UInt8]] {
    var out: [String: [UInt8]] = [:]
    let walker = FileManager.default.enumerator(atPath: dir.path)
    while let rel = walker?.nextObject() as? String {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: dir.appendingPathComponent(rel).path, isDirectory: &isDir)
        out[rel] = isDir.boolValue ? [] : Array((try? Data(contentsOf: dir.appendingPathComponent(rel))) ?? Data())
    }
    return out
}

final class FlipLog: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Bool] = []
    func add(_ b: Bool) { lock.withLock { all.append(b) } }
    var values: [Bool] { lock.withLock { all } }
}

/// Synthetic in-memory `SymbolicHotKeysBackend` for unit tests (never touches real macOS prefs).
final class FakeSymbolicHotKeysBackend: SymbolicHotKeysBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var store: [String: Data]
    private var spaces: MacOSSpacesSettings
    private var _mutationCalls: [[String: SymbolicHotKeyMutation]] = []

    init(
        entries: [String: [UInt8]] = [:],
        spacesSettings: MacOSSpacesSettings = MacOSSpacesSettings()
    ) {
        self.store = entries.mapValues { Data($0) }
        self.spaces = spacesSettings
    }

    func readAllEntries() throws -> [String: Data] {
        lock.withLock { store }
    }

    func applyMutations(_ mutations: [String: SymbolicHotKeyMutation]) throws {
        lock.withLock {
            _mutationCalls.append(mutations)
            for (k, v) in mutations {
                switch v {
                case .set(let data):
                    store[k] = data
                case .remove:
                    store.removeValue(forKey: k)
                }
            }
        }
    }

    func readSpacesSettings() -> MacOSSpacesSettings {
        lock.withLock { spaces }
    }

    func setEntryBytes(_ id: String, _ bytes: [UInt8]?) {
        lock.withLock {
            if let bytes {
                store[id] = Data(bytes)
            } else {
                store.removeValue(forKey: id)
            }
        }
    }

    func entryBytes(_ id: String) -> [UInt8]? {
        lock.withLock { store[id].map { Array($0) } }
    }

    var allKeys: Set<String> {
        lock.withLock { Set(store.keys) }
    }

    var mutationCallCount: Int {
        lock.withLock { _mutationCalls.count }
    }

    var lastMutatedKeys: Set<String> {
        lock.withLock { Set(_mutationCalls.last?.keys.map { $0 } ?? []) }
    }
}

final class FakeSymbolicHotKeysActivator: SymbolicHotKeysActivator, @unchecked Sendable {
    private let lock = NSLock()
    private var result: MacOSShortcutsActivationResult
    private var _calls = 0

    init(result: MacOSShortcutsActivationResult = .activated) {
        self.result = result
    }

    func activate() async -> MacOSShortcutsActivationResult {
        lock.withLock {
            _calls += 1
            return result
        }
    }

    var callCount: Int { lock.withLock { _calls } }
}

func makePlistEntryBytes(enabled: Bool, parameters: [Int], extra: [String: String] = [:]) -> [UInt8] {
    var dict: [String: Any] = [
        "enabled": enabled,
        "value": [
            "type": "standard",
            "parameters": parameters,
        ],
    ]
    for (k, v) in extra { dict[k] = v }
    return Array(try! SymbolicHotKeyPlist.encodeObject(dict))
}
