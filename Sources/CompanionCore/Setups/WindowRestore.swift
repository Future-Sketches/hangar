import Foundation

/// One remembered window placement captured while a screen setup was active and stable.
public struct RememberedWindow: Codable, Equatable, Hashable, Sendable {
    public let windowId: Int
    public let bundleId: String?
    public let appName: String
    public let title: String
    public let desktopId: String

    public init(windowId: Int, bundleId: String?, appName: String, title: String, desktopId: String) {
        self.windowId = windowId
        self.bundleId = bundleId
        self.appName = appName
        self.title = title
        self.desktopId = desktopId
    }
}

/// Snapshot of where windows lived the last time a given setup was active and stable.
public struct SetupWindowSnapshot: Codable, Equatable, Sendable {
    public let setupId: UUID
    public let capturedAt: Date
    public let windows: [RememberedWindow]

    public init(setupId: UUID, capturedAt: Date, windows: [RememberedWindow]) {
        self.setupId = setupId
        self.capturedAt = capturedAt
        self.windows = windows
    }
}

/// Atomic JSON persistence for per-setup window snapshots (`<supportDir>/window-snapshots.json`).
public struct WindowSnapshotStore: Sendable {
    public static let filename = "window-snapshots.json"
    private let file: URL

    public init(directory: URL) {
        self.file = directory.appendingPathComponent(Self.filename)
    }

    public func loadAll() -> [UUID: SetupWindowSnapshot] {
        guard FileManager.default.fileExists(atPath: file.path),
              let data = try? Data(contentsOf: file)
        else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let raw = try? decoder.decode([String: SetupWindowSnapshot].self, from: data) else { return [:] }
        var out: [UUID: SetupWindowSnapshot] = [:]
        for (key, snap) in raw {
            if let uuid = UUID(uuidString: key) {
                out[uuid] = snap
            }
        }
        return out
    }

    public func snapshot(for setupId: UUID) -> SetupWindowSnapshot? {
        loadAll()[setupId]
    }

    public func save(_ snapshot: SetupWindowSnapshot) throws {
        var all = loadAll()
        all[snapshot.setupId] = snapshot
        try persist(all)
    }

    public func remove(for setupId: UUID) throws {
        var all = loadAll()
        all.removeValue(forKey: setupId)
        try persist(all)
    }

    private func persist(_ all: [UUID: SetupWindowSnapshot]) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let keyed = Dictionary(uniqueKeysWithValues: all.map { ($0.key.uuidString, $0.value) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(keyed).write(to: file, options: .atomic)
    }
}

public enum WindowRestoreMatchKind: Equatable, Sendable {
    case windowId
    case bundleAndTitle
}

public struct WindowRestoreMove: Equatable, Sendable, Identifiable {
    public var id: Int { windowId }
    public let windowId: Int
    public let appName: String
    public let bundleId: String?
    public let title: String
    public let fromDesktop: String
    public let toDesktop: String
    public let matchKind: WindowRestoreMatchKind
    public let isFloating: Bool
    public let isFullscreen: Bool

    public init(
        windowId: Int,
        appName: String,
        bundleId: String?,
        title: String,
        fromDesktop: String,
        toDesktop: String,
        matchKind: WindowRestoreMatchKind,
        isFloating: Bool = false,
        isFullscreen: Bool = false
    ) {
        self.windowId = windowId
        self.appName = appName
        self.bundleId = bundleId
        self.title = title
        self.fromDesktop = fromDesktop
        self.toDesktop = toDesktop
        self.matchKind = matchKind
        self.isFloating = isFloating
        self.isFullscreen = isFullscreen
    }
}

public enum WindowRestoreSkipReason: Equatable, Sendable {
    case recentlyTouchedDesktop(String)
    case floating
    case fullscreen
    case unknownDesktop(String)
}

public struct WindowRestoreSkipped: Equatable, Sendable {
    public let windowId: Int
    public let appName: String
    public let fromDesktop: String
    public let targetDesktop: String
    public let reason: WindowRestoreSkipReason

    public init(
        windowId: Int,
        appName: String,
        fromDesktop: String,
        targetDesktop: String,
        reason: WindowRestoreSkipReason
    ) {
        self.windowId = windowId
        self.appName = appName
        self.fromDesktop = fromDesktop
        self.targetDesktop = targetDesktop
        self.reason = reason
    }
}

/// Complete restore plan computed purely from a remembered setup snapshot and the live AeroSpace snapshot.
public struct WindowRestorePlan: Equatable, Sendable {
    public let setupId: UUID
    public let setupName: String
    public let moves: [WindowRestoreMove]
    public let skippedRecentlyTouched: [WindowRestoreSkipped]
    public let skippedFloatingOrFullscreen: [WindowRestoreSkipped]
    public let skippedUnknownDesktop: [WindowRestoreSkipped]

    public init(
        setupId: UUID,
        setupName: String,
        moves: [WindowRestoreMove],
        skippedRecentlyTouched: [WindowRestoreSkipped] = [],
        skippedFloatingOrFullscreen: [WindowRestoreSkipped] = [],
        skippedUnknownDesktop: [WindowRestoreSkipped] = []
    ) {
        self.setupId = setupId
        self.setupName = setupName
        self.moves = moves
        self.skippedRecentlyTouched = skippedRecentlyTouched
        self.skippedFloatingOrFullscreen = skippedFloatingOrFullscreen
        self.skippedUnknownDesktop = skippedUnknownDesktop
    }

    public var isEmpty: Bool { moves.isEmpty }

    public var aeroActions: [AeroAction] {
        moves.map { .moveWindow($0.windowId, toWorkspace: $0.toDesktop) }
    }

    /// Reverses every move in one undo step.
    public var undoActions: [AeroAction] {
        moves.reversed().map { .moveWindow($0.windowId, toWorkspace: $0.fromDesktop) }
    }

    public var hasSpecialWindowsMoved: Bool {
        moves.contains { $0.isFloating || $0.isFullscreen }
    }

    public var offerTitle: String {
        let n = moves.count
        return "Put \(n) \(n == 1 ? "window" : "windows") back for \(setupName)"
    }

    /// Plain-language disclosure noting any floating/fullscreen or recently-touched skips (or included special windows).
    public var disclosureNote: String? {
        var parts: [String] = []
        let movedSpecial = moves.filter { $0.isFloating || $0.isFullscreen }.count
        if movedSpecial > 0 {
            parts.append("Includes \(movedSpecial) floating or fullscreen \(movedSpecial == 1 ? "window" : "windows")")
        }
        let skippedSpecial = skippedFloatingOrFullscreen.count
        if skippedSpecial > 0 {
            parts.append("Leaves \(skippedSpecial) floating or fullscreen \(skippedSpecial == 1 ? "window" : "windows") in place")
        }
        let skippedRecent = skippedRecentlyTouched.count
        if skippedRecent > 0 {
            parts.append("Skips \(skippedRecent) on recently touched desktops")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    public var logSummary: String {
        "setup=\"\(setupName)\" moves=\(moves.count) skippedRecent=\(skippedRecentlyTouched.count) skippedSpecial=\(skippedFloatingOrFullscreen.count) skippedUnknown=\(skippedUnknownDesktop.count)"
    }
}

/// Captures per-setup window layouts and plans safe, reversible window restores when a setup returns.
public enum WindowRestorePlanner {
    public static let autoRestoreDefaultsKey = "windowRestore.automatic"
    public static let defaultAutoRestore = false
    public static let defaultRecentTouchSeconds: TimeInterval = 30
    public static let quietCaptureSeconds: TimeInterval = 15

    /// Captures every window currently sitting on a non-stray desktop for `setupId`.
    public static func capture(
        snapshot: Snapshot,
        setupId: UUID,
        at date: Date = Date()
    ) -> SetupWindowSnapshot {
        var remembered: [RememberedWindow] = []
        for screen in snapshot.screens {
            for desktop in screen.desktops where !desktop.isStray {
                for w in desktop.windows {
                    remembered.append(RememberedWindow(
                        windowId: w.id,
                        bundleId: normalizedBundleId(w.bundleId),
                        appName: w.appName,
                        title: w.title,
                        desktopId: desktop.id
                    ))
                }
            }
        }
        remembered.sort { $0.windowId < $1.windowId }
        return SetupWindowSnapshot(setupId: setupId, capturedAt: date, windows: remembered)
    }

    /// Plans which live windows should move back to their remembered desktops for `saved.setupId`.
    /// - Keyed by `windowId` (verified against app identity so reused IDs never move the wrong app),
    ///   with `(bundleId/appName, title)` fallback across app restarts.
    /// - Never moves windows already on their remembered desktop.
    /// - Never moves windows to unknown desktops.
    /// - Never moves windows sitting on desktops touched by the user within `recentTouchWindowSeconds`.
    /// - Never moves floating or fullscreen windows unless `includeFloatingAndFullscreen` is explicitly `true`.
    public static func plan(
        saved: SetupWindowSnapshot,
        setupName: String,
        live: Snapshot,
        knownDesktops: Set<String> = [],
        recentlyTouchedDesktops: [String: Date] = [:],
        now: Date = Date(),
        recentTouchWindowSeconds: TimeInterval = defaultRecentTouchSeconds,
        includeFloatingAndFullscreen: Bool = false
    ) -> WindowRestorePlan {
        let liveWindows = live.screens.flatMap(\.desktops).flatMap(\.windows)
        var validDesktops = knownDesktops
        for desktop in live.screens.flatMap(\.desktops) where !desktop.isStray {
            validDesktops.insert(desktop.id)
        }

        let protectedDesktops = Set(recentlyTouchedDesktops.compactMap { desktopId, touchedAt -> String? in
            let elapsed = now.timeIntervalSince(touchedAt)
            return (elapsed >= 0 && elapsed < recentTouchWindowSeconds) ? desktopId : nil
        })

        var liveById: [Int: Window] = [:]
        for w in liveWindows { liveById[w.id] = w }

        var matchedPairs: [(remembered: RememberedWindow, live: Window, kind: WindowRestoreMatchKind)] = []
        var claimedLiveIds = Set<Int>()
        var unmatchedRemembered: [RememberedWindow] = []

        // Pass 1: Match by exact windowId, verifying the app matches so reused IDs are rejected.
        for rem in saved.windows {
            if let candidate = liveById[rem.windowId],
               !claimedLiveIds.contains(candidate.id),
               sameApp(rem, candidate) {
                claimedLiveIds.insert(candidate.id)
                matchedPairs.append((rem, candidate, .windowId))
            } else {
                unmatchedRemembered.append(rem)
            }
        }

        // Pass 2: Fallback match by app identity + title (for windows recreated across app restarts).
        let remainingLive = liveWindows
            .filter { !claimedLiveIds.contains($0.id) }
            .sorted { $0.id < $1.id }
        var availableLive = remainingLive

        for rem in unmatchedRemembered {
            let remTitle = normalizedTitle(rem.title)
            if let idx = availableLive.firstIndex(where: { candidate in
                sameApp(rem, candidate) && normalizedTitle(candidate.title) == remTitle
            }) {
                let candidate = availableLive.remove(at: idx)
                claimedLiveIds.insert(candidate.id)
                matchedPairs.append((rem, candidate, .bundleAndTitle))
            }
        }

        var moves: [WindowRestoreMove] = []
        var skippedRecent: [WindowRestoreSkipped] = []
        var skippedSpecial: [WindowRestoreSkipped] = []
        var skippedUnknown: [WindowRestoreSkipped] = []

        for (rem, win, kind) in matchedPairs {
            // Already on remembered desktop → no-op.
            if win.workspace == rem.desktopId { continue }

            // Target desktop doesn't exist in the active arrangement → skip safely.
            if !validDesktops.contains(rem.desktopId) {
                skippedUnknown.append(WindowRestoreSkipped(
                    windowId: win.id,
                    appName: win.appName,
                    fromDesktop: win.workspace,
                    targetDesktop: rem.desktopId,
                    reason: .unknownDesktop(rem.desktopId)
                ))
                continue
            }

            // Never yank a window from a desktop the user touched in the last N seconds.
            if protectedDesktops.contains(win.workspace) {
                skippedRecent.append(WindowRestoreSkipped(
                    windowId: win.id,
                    appName: win.appName,
                    fromDesktop: win.workspace,
                    targetDesktop: rem.desktopId,
                    reason: .recentlyTouchedDesktop(win.workspace)
                ))
                continue
            }

            let isFloating = win.layout?.isFloating == true
            let isFullscreen = win.isFullscreen
            if (isFloating || isFullscreen) && !includeFloatingAndFullscreen {
                skippedSpecial.append(WindowRestoreSkipped(
                    windowId: win.id,
                    appName: win.appName,
                    fromDesktop: win.workspace,
                    targetDesktop: rem.desktopId,
                    reason: isFullscreen ? .fullscreen : .floating
                ))
                continue
            }

            moves.append(WindowRestoreMove(
                windowId: win.id,
                appName: win.appName,
                bundleId: win.bundleId,
                title: win.title,
                fromDesktop: win.workspace,
                toDesktop: rem.desktopId,
                matchKind: kind,
                isFloating: isFloating,
                isFullscreen: isFullscreen
            ))
        }

        moves.sort {
            let cmp = $0.toDesktop.compare($1.toDesktop, options: .numeric)
            return cmp != .orderedSame ? cmp == .orderedAscending : $0.windowId < $1.windowId
        }

        return WindowRestorePlan(
            setupId: saved.setupId,
            setupName: setupName,
            moves: moves,
            skippedRecentlyTouched: skippedRecent,
            skippedFloatingOrFullscreen: skippedSpecial,
            skippedUnknownDesktop: skippedUnknown
        )
    }

    // MARK: Internals

    private static func normalizedBundleId(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func normalizedTitle(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func sameApp(_ remembered: RememberedWindow, _ live: Window) -> Bool {
        if let rb = normalizedBundleId(remembered.bundleId),
           let lb = normalizedBundleId(live.bundleId) {
            return rb == lb
        }
        return !remembered.appName.isEmpty && remembered.appName == live.appName
    }
}
