import CoreGraphics
import Foundation

/// Shared pairing from AeroSpace screens to Quartz `DisplayBoundsInfo` left-to-right.
enum DisplayBoundsPairing {
    static func pair(screens: [Screen], displays: [DisplayBoundsInfo]) -> [Int: CGRect] {
        let usable = displays.filter { $0.frame.width > 0 && $0.frame.height > 0 }
        guard !usable.isEmpty else { return [:] }
        func leftToRight(_ list: [DisplayBoundsInfo]) -> [DisplayBoundsInfo] {
            list.sorted { ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY) }
        }

        var map: [Int: CGRect] = [:]
        for (name, group) in Dictionary(grouping: screens, by: \.name) {
            let candidates = leftToRight(usable.filter { $0.name == name })
            for (screen, disp) in zip(group.sorted { $0.id < $1.id }, candidates) {
                map[screen.id] = disp.frame
            }
        }
        if map.count == screens.count { return map }

        map = [:]
        if usable.count == screens.count {
            for (screen, disp) in zip(screens.sorted { $0.id < $1.id }, leftToRight(usable)) {
                map[screen.id] = disp.frame
            }
            return map
        }
        if let main = usable.first(where: \.isMain) ?? usable.first {
            for screen in screens where map[screen.id] == nil {
                map[screen.id] = main.frame
            }
        }
        return map
    }
}

public enum OverflowEdge: String, Equatable, Sendable {
    case left, right, top, bottom
}

public struct OverflowDetail: Equatable, Sendable {
    public let windowId: Int
    public let appName: String
    public let edge: OverflowEdge
    public let overflowPoints: Int

    public init(windowId: Int, appName: String, edge: OverflowEdge, overflowPoints: Int) {
        self.windowId = windowId
        self.appName = appName
        self.edge = edge
        self.overflowPoints = overflowPoints
    }
}

public struct OverflowBalanceTrigger: Equatable, Sendable {
    public let desktopId: String
    public let screenName: String
    public let details: [OverflowDetail]

    public init(desktopId: String, screenName: String, details: [OverflowDetail]) {
        self.desktopId = desktopId
        self.screenName = screenName
        self.details = details
    }

    public var logMessage: String {
        let summary = details
            .map { "\($0.appName) (id \($0.windowId)) spills \($0.overflowPoints) pt past \($0.edge.rawValue) edge" }
            .joined(separator: "; ")
        return "auto-balance desktop \(desktopId) on \(screenName): \(summary)"
    }
}

/// Checks visible desktops for tiled windows whose frames extend past their screen edges (for example,
/// when a display is unplugged and a wide window leaves a minimum-width neighbor spilling off-screen).
/// Triggers `balance-sizes` at most once per desktop until that desktop's windows or screen dimensions change.
public struct OverflowBalancer: Equatable, Sendable {
    public static let defaultsKey = "autoBalanceOverflow"
    public static let defaultEnabled = true
    public static let edgeTolerance: CGFloat = 2

    private struct DesktopSignature: Equatable, Sendable {
        let windowIds: Set<Int>
        let monitorWidth: Int
        let monitorHeight: Int
    }

    private var balancedByDesktop: [String: DesktopSignature] = [:]

    public init() {}

    public mutating func check(
        snapshot: Snapshot,
        windowBounds: [Int: WindowBoundsInfo],
        displayBounds: [DisplayBoundsInfo],
        enabled: Bool = true
    ) -> [OverflowBalanceTrigger] {
        let monitorFrames = DisplayBoundsPairing.pair(screens: snapshot.screens, displays: displayBounds)

        // Keep deduplication state synced with current desktop window sets and screen sizes:
        // if a desktop disappears or its windows/dimensions change, re-arm it.
        var liveDesktopIds = Set<String>()
        for screen in snapshot.screens {
            let monFrame = monitorFrames[screen.id]
            for desktop in screen.desktops {
                liveDesktopIds.insert(desktop.id)
                guard let prev = balancedByDesktop[desktop.id] else { continue }
                let currentIds = Set(desktop.windows.map(\.id))
                if prev.windowIds != currentIds {
                    balancedByDesktop.removeValue(forKey: desktop.id)
                } else if let monFrame, desktop.isVisible {
                    let w = Int(monFrame.width.rounded())
                    let h = Int(monFrame.height.rounded())
                    if prev.monitorWidth != w || prev.monitorHeight != h {
                        balancedByDesktop.removeValue(forKey: desktop.id)
                    }
                }
            }
        }
        for id in Array(balancedByDesktop.keys) where !liveDesktopIds.contains(id) {
            balancedByDesktop.removeValue(forKey: id)
        }

        guard enabled else { return [] }

        var triggers: [OverflowBalanceTrigger] = []
        for screen in snapshot.screens {
            guard let monFrame = monitorFrames[screen.id], monFrame.width > 0, monFrame.height > 0 else { continue }
            let monW = Int(monFrame.width.rounded())
            let monH = Int(monFrame.height.rounded())

            for desktop in screen.desktops where desktop.isVisible {
                let sig = DesktopSignature(
                    windowIds: Set(desktop.windows.map(\.id)),
                    monitorWidth: monW,
                    monitorHeight: monH
                )
                if balancedByDesktop[desktop.id] == sig { continue }

                var details: [OverflowDetail] = []
                for window in desktop.windows {
                    if window.layout?.isFloating == true || window.isFullscreen { continue }
                    guard let info = windowBounds[window.id],
                          !info.isMinimized,
                          info.frame.width > 1,
                          info.frame.height > 1
                    else { continue }

                    // Require real overlap with this screen so windows parked in AeroSpace's
                    // off-screen hide corner are never misclassified as overflowing.
                    let inter = info.frame.intersection(monFrame)
                    guard !inter.isNull, inter.width >= 20, inter.height >= 20 else { continue }

                    if let spill = largestOverflow(frame: info.frame, inside: monFrame) {
                        details.append(OverflowDetail(
                            windowId: window.id,
                            appName: window.appName,
                            edge: spill.edge,
                            overflowPoints: spill.points
                        ))
                    }
                }

                if !details.isEmpty {
                    balancedByDesktop[desktop.id] = sig
                    triggers.append(OverflowBalanceTrigger(
                        desktopId: desktop.id,
                        screenName: screen.name,
                        details: details
                    ))
                }
            }
        }

        return triggers.sorted {
            $0.desktopId.compare($1.desktopId, options: .numeric) == .orderedAscending
        }
    }

    private func largestOverflow(frame: CGRect, inside screen: CGRect) -> (edge: OverflowEdge, points: Int)? {
        let candidates: [(OverflowEdge, CGFloat)] = [
            (.right, frame.maxX - screen.maxX),
            (.left, screen.minX - frame.minX),
            (.bottom, frame.maxY - screen.maxY),
            (.top, screen.minY - frame.minY),
        ]
        guard let worst = candidates.max(by: { $0.1 < $1.1 }), worst.1 > Self.edgeTolerance else {
            return nil
        }
        return (worst.0, Int(worst.1.rounded()))
    }
}
