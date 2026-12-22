import CompanionCore
import CoreGraphics
import Foundation
import Observation
import SwiftUI

/// Cross-screen drag state shared by every Overview screen panel.
/// Uses `DragGesture(minimumDistance: 0)` + `DragTracker` (SwiftUI `.draggable` doesn't start
/// reliably in non-activating panels) and converts every frame and pointer position into one
/// unified top-down global coordinate space (`OverviewCoords`) so drags cross monitors seamlessly.
@MainActor @Observable
final class OverviewDrag {
    static let space = "overview-panel"

    enum Outcome { case none, tapped, dropped(OverviewDropHit?) }

    private(set) var windowId: Int?
    private(set) var draggingDesktop: String?
    private(set) var draggingIsFloating: Bool = false
    private(set) var globalLocation: CGPoint = .zero
    private(set) var target: OverviewDropHit?
    private(set) var targetLabel: String?

    @ObservationIgnored var canvasMaxY: CGFloat = 0
    @ObservationIgnored var snapshot: Snapshot?
    @ObservationIgnored var layouts: [String: DesktopMiniLayout] = [:]
    @ObservationIgnored var onDragBegan: (() -> Void)?
    @ObservationIgnored var onDragEnded: (() -> Void)?

    @ObservationIgnored private var tracker = DragTracker()
    @ObservationIgnored private var windowFrames: [Int: WindowDropBox] = [:]
    @ObservationIgnored private var desktopFrames: [String: CGRect] = [:]
    @ObservationIgnored private var screenFrames: [Int: CGRect] = [:]
    @ObservationIgnored private var lastWindowTap = Date.distantPast

    var windowJustTapped: Bool { Date().timeIntervalSince(lastWindowTap) < 0.25 }

    func setWindowFrame(
        _ local: CGRect,
        windowId: Int,
        desktop: String,
        isFloating: Bool = false,
        panelFrame: CGRect
    ) {
        let global = OverviewCoords.toGlobal(localRect: local, panelFrame: panelFrame, canvasMaxY: canvasMaxY)
        let box = WindowDropBox(windowId: windowId, desktop: desktop, rect: global, isFloating: isFloating)
        if windowFrames[windowId] != box { windowFrames[windowId] = box }
    }

    func setDesktopFrame(_ local: CGRect, desktop: String, panelFrame: CGRect) {
        let global = OverviewCoords.toGlobal(localRect: local, panelFrame: panelFrame, canvasMaxY: canvasMaxY)
        if desktopFrames[desktop] != global { desktopFrames[desktop] = global }
    }

    func setScreenFrame(_ local: CGRect, screenId: Int, panelFrame: CGRect) {
        let global = OverviewCoords.toGlobal(localRect: local, panelFrame: panelFrame, canvasMaxY: canvasMaxY)
        if screenFrames[screenId] != global { screenFrames[screenId] = global }
    }

    func pruneStaleFrames(for snapshot: Snapshot) {
        let validWindows = Set(snapshot.screens.flatMap(\.desktops).flatMap(\.windows).map(\.id))
        let validDesktops = Set(snapshot.screens.flatMap(\.desktops).map(\.id))
        let validScreens = Set(snapshot.screens.map(\.id))
        windowFrames = windowFrames.filter { validWindows.contains($0.key) }
        desktopFrames = desktopFrames.filter { validDesktops.contains($0.key) }
        screenFrames = screenFrames.filter { validScreens.contains($0.key) }
    }

    func resetAll() {
        _ = tracker.cancel()
        clearActiveDrag()
        windowFrames = [:]
        desktopFrames = [:]
        screenFrames = [:]
    }

    func changed(
        window id: Int,
        desktop: String,
        isFloating: Bool = false,
        startLocal: CGPoint,
        toLocal: CGPoint,
        panelFrame: CGRect
    ) {
        let start = OverviewCoords.toGlobal(localPoint: startLocal, panelFrame: panelFrame, canvasMaxY: canvasMaxY)
        let point = OverviewCoords.toGlobal(localPoint: toLocal, panelFrame: panelFrame, canvasMaxY: canvasMaxY)
        switch tracker.changed(start: start, to: point) {
        case .began:
            windowId = id
            draggingDesktop = desktop
            draggingIsFloating = isFloating
            onDragBegan?()
            fallthrough
        case .moved:
            globalLocation = point
            updateTarget(at: point, dragging: id)
        default:
            break
        }
    }

    func ended(atLocal: CGPoint, panelFrame: CGRect) -> Outcome {
        let point = OverviewCoords.toGlobal(localPoint: atLocal, panelFrame: panelFrame, canvasMaxY: canvasMaxY)
        switch tracker.ended(at: point) {
        case .tapped:
            lastWindowTap = Date()
            return .tapped
        case .dropped(let p):
            let landed = windowId.flatMap { actionableHit(at: p, dragging: $0) }
            clearActiveDrag()
            onDragEnded?()
            return .dropped(landed)
        default:
            clearActiveDrag()
            onDragEnded?()
            return .none
        }
    }

    @discardableResult
    func cancel() -> Bool {
        guard tracker.cancel() else { return false }
        clearActiveDrag()
        return true
    }

    private func clearActiveDrag() {
        if windowId != nil { windowId = nil }
        if draggingDesktop != nil { draggingDesktop = nil }
        if draggingIsFloating { draggingIsFloating = false }
        if target != nil { target = nil }
        if targetLabel != nil { targetLabel = nil }
    }

    private func updateTarget(at point: CGPoint, dragging id: Int) {
        let hit = actionableHit(at: point, dragging: id)
        if hit != target { target = hit }
        let label = hit.flatMap { h in snapshot.flatMap { OverviewDropPlanner.label(for: h, in: $0) } }
        if label != targetLabel { targetLabel = label }
    }

    private func actionableHit(at point: CGPoint, dragging id: Int) -> OverviewDropHit? {
        guard let hit = OverviewHitTest.hit(
            at: point,
            dragging: id,
            draggingDesktop: draggingDesktop,
            draggingIsFloating: draggingIsFloating,
            windows: Array(windowFrames.values),
            desktops: desktopFrames,
            screens: screenFrames
        ) else { return nil }
        guard let snapshot else { return hit }
        return OverviewDropPlanner.actions(windowId: id, onto: hit, in: snapshot, layouts: layouts).isEmpty ? nil : hit
    }
}

extension View {
    func reportsOverviewFrame(_ report: @escaping (CGRect) -> Void) -> some View {
        background(GeometryReader { g in
            let f = g.frame(in: .named(OverviewDrag.space))
            Color.clear
                .onAppear { report(f) }
                .onChange(of: f) { _, new in report(new) }
        })
    }
}
