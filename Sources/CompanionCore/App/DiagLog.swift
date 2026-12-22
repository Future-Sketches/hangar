import Foundation

/// A small rotating text log for working out what happened after the fact (an unplug, a hung
/// AeroSpace). Lines are queued and written on a background queue: callers never wait for the disk.
/// Until `configure(directory:)` is called it does nothing, so tests and the self-test write nothing.
public final class DiagLog: @unchecked Sendable {
    public static let shared = DiagLog()

    private let queue = DispatchQueue(label: "app.aerospace-companion.diag", qos: .utility)
    // Everything below is touched only on `queue`.
    private var directory: URL?
    private var handle: FileHandle?
    private var size = 0
    private var debugEnabled: Bool
    private let maxBytes: Int
    private let files: Int
    private let stamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// `maxBytes` per file, `files` files in all (the newest and `files - 1` older ones).
    public init(directory: URL? = nil, maxBytes: Int = 1_000_000, files: Int = 3, debugEnabled: Bool = false) {
        self.directory = directory
        self.maxBytes = maxBytes
        self.files = max(1, files)
        self.debugEnabled = debugEnabled
    }

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(AppInfo.supportDirName).appendingPathComponent("logs")
    }

    public func configure(directory: URL) {
        queue.async { [self] in
            try? handle?.close()
            handle = nil
            size = 0
            self.directory = directory
        }
    }

    public func setDebugEnabled(_ enabled: Bool) {
        queue.async { [self] in debugEnabled = enabled }
    }

    public var isEnabled: Bool { queue.sync { directory != nil } }
    public var isDebugEnabled: Bool { queue.sync { debugEnabled } }

    private func url(_ i: Int, in dir: URL) -> URL {
        dir.appendingPathComponent(i == 0 ? "diagnostics.log" : "diagnostics.\(i).log")
    }

    /// One line: time, category, message. Newlines in the message become spaces.
    public func log(_ category: String, _ message: String) {
        let now = Date()
        queue.async { [self] in
            writeLine(now: now, category: category, message: message)
        }
    }

    /// Debug-only line: omitted unless debug logging is explicitly enabled.
    public func debug(_ category: String, _ message: String) {
        let now = Date()
        queue.async { [self] in
            guard debugEnabled else { return }
            writeLine(now: now, category: "\(category):debug", message: message)
        }
    }

    private func writeLine(now: Date, category: String, message: String) {
        guard let dir = directory else { return }
        let flat = message.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: "")
        let line = Data("\(stamp.string(from: now)) [\(category)] \(flat)\n".utf8)
        if handle == nil { open(dir) }
        else if size + line.count > maxBytes { rotate(dir) }
        guard let handle else { return }
        do { try handle.write(contentsOf: line); size += line.count } catch { self.handle = nil }
    }

    private func open(_ dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = url(0, in: dir)
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
        guard let h = try? FileHandle(forWritingTo: file) else { return }
        size = Int((try? h.seekToEnd()) ?? 0)
        handle = h
        if size >= maxBytes { rotate(dir) }
    }

    /// log → log.1 → log.2 …; `rename` replaces the oldest, so no file is ever deleted by hand.
    private func rotate(_ dir: URL) {
        try? handle?.close()
        handle = nil
        for i in stride(from: files - 2, through: 0, by: -1) {
            rename(url(i, in: dir).path, url(i + 1, in: dir).path)
        }
        if files == 1 { try? Data().write(to: url(0, in: dir)) }
        open(dir)
    }

    /// Waits until everything logged so far is on disk (tests, and just before reading the tail).
    public func flush() { queue.sync { try? handle?.synchronize() } }

    /// The last `count` lines, oldest first, across the rotated files.
    public func tail(lines count: Int = 200) -> String {
        queue.sync {
            guard let dir = directory else { return "" }
            var pieces: [String] = []
            var have = 0
            for i in 0..<files where have < count {
                guard let text = try? String(contentsOf: url(i, in: dir), encoding: .utf8) else { continue }
                let last = text.split(separator: "\n", omittingEmptySubsequences: true).suffix(count - have)
                have += last.count
                pieces.append(last.joined(separator: "\n"))
            }
            return pieces.reversed().filter { !$0.isEmpty }.joined(separator: "\n") + "\n"
        }
    }
}

extension ScreenFingerprint {
    /// For the log: «SAMSUNG(10:1:111) + Built-in(610:3)».
    public var summary: String {
        displays.map { d in
            "\(d.name)(\(String(d.vendor, radix: 16)):\(d.model)\(d.serial.map { ":\($0)" } ?? ""))"
        }.joined(separator: " + ")
    }
}
