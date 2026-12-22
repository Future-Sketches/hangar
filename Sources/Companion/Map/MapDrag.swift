import AppKit
import CompanionCore
import Observation
import SwiftUI

/// Dragging a window chip inside the popover. SwiftUI's system drag-and-drop (`draggable` /
/// `dropDestination`) doesn't start inside a MenuBarExtra panel next to a tap gesture, so the map
/// tracks the pointer itself: chips report it, cards and screens report their frames.
///
/// One `DragGesture(minimumDistance: 0)` per chip feeds `changed`/`ended`; `DragTracker` decides click
/// or drag (a few points of jitter is still a click), so a click can never drop and there is no tap
/// gesture to compete with the drag. While dragging: Escape cancels, and holding the pointer near a
/// screen's top or bottom edge scrolls its list of desktops.
@MainActor @Observable
final class MapDrag {
    static let space = "map"

    struct ScrollRequest: Equatable {
        let serial: Int
        let screen: Int
        let desktop: String
        let anchor: UnitPoint?
    }

    enum Outcome { case none, tapped, dropped(DropHit?) }

    /// Only these four are observed. `location` changes on every pointer move, and only the
    /// floating preview reads it, so moving the pointer re-renders nothing else.
    private(set) var windowId: Int?
    private(set) var location: CGPoint = .zero
    private(set) var target: DropHit?
    private(set) var scrollRequest: ScrollRequest?

    @ObservationIgnored private var tracker = DragTracker()
    @ObservationIgnored private var desktopFrames: [String: CGRect] = [:]
    @ObservationIgnored private var desktopScreen: [String: Int] = [:]
    @ObservationIgnored private var screenFrames: [Int: CGRect] = [:]
    @ObservationIgnored private var driver: Task<Void, Never>?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var lastChipTap = Date.distantPast
    @ObservationIgnored private var lastScroll = Date.distantPast
    @ObservationIgnored private var dwell: (desktop: String, since: Date)?
    @ObservationIgnored private var serial = 0

    /// Where a screen's visible list starts (below its name) and how far it stops short of the bottom.
    private static let listTop: CGFloat = 26
    private static let listBottom: CGFloat = 5

    func setFrame(_ r: CGRect, desktop id: String, screen: Int) {
        if desktopFrames[id] != r { desktopFrames[id] = r }
        desktopScreen[id] = screen
    }

    func setFrame(_ r: CGRect, screen id: Int) { screenFrames[id] = r }

    /// A card's own click shouldn't fire for a click a chip inside it already took.
    var chipJustTapped: Bool { Date().timeIntervalSince(lastChipTap) < 0.25 }

    // MARK: Pointer

    func changed(window id: Int, start: CGPoint, to point: CGPoint) {
        switch tracker.changed(start: start, to: point) {
        case .began:
            windowId = id
            beginSupport()
            fallthrough
        case .moved:
            location = point
            setTarget(hit(point))
        default: break
        }
    }

    func ended(at point: CGPoint) -> Outcome {
        switch tracker.ended(at: point) {
        case .tapped:
            lastChipTap = Date()
            return .tapped
        case .dropped(let p):
            let landed = hit(p)
            reset()
            return .dropped(landed)
        default:
            reset() // cancelled with Escape: nothing to drop
            return .none
        }
    }

    /// Escape. True when a drag was in flight (and so the key is ours).
    @discardableResult
    func cancel() -> Bool {
        guard tracker.cancel() else { return false }
        reset()
        return true
    }

    private func reset() {
        driver?.cancel()
        driver = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        dwell = nil
        if windowId != nil { windowId = nil }
        setTarget(nil)
    }

    private func setTarget(_ new: DropHit?) { if new != target { target = new } }

    // MARK: Escape and auto-scroll, only while a drag is in flight

    private func beginSupport() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self else { return event }
            return MainActor.assumeIsolated { self.cancel() } ? nil : event
        }
        driver = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
                guard let self, !Task.isCancelled else { return }
                self.tick()
            }
        }
    }

    /// About 8 times a second, only while dragging: the pointer may be held still near an edge, which
    /// sends no events, and a scroll moves the cards under it.
    private func tick() {
        guard windowId != nil else { return }
        setTarget(hit(location))
        guard case .screen(let s) = DropHit.at(location, desktops: [:], screens: screenFrames),
              let frame = screenFrames[s] else { return }
        let region = listRegion(of: frame)
        let cards = desktopFrames.filter { desktopScreen[$0.key] == s }
        let now = Date()
        if now.timeIntervalSince(lastScroll) >= 0.25,
           let req = AutoScroll.request(at: location, region: region, cards: cards) {
            scroll(screen: s, desktop: req.id, anchor: req.edge == .top ? .top : .bottom)
            return
        }
        // Hovering a card for 0.6 s brings it fully into view.
        guard case .desktop(let d) = target, let card = desktopFrames[d] else { dwell = nil; return }
        if dwell?.desktop != d { dwell = (d, now); return }
        if now.timeIntervalSince(dwell!.since) >= 0.6, AutoScroll.needsReveal(card: card, in: region) {
            scroll(screen: s, desktop: d, anchor: nil)
            dwell = (d, now)
        }
    }

    private func listRegion(of screen: CGRect) -> CGRect {
        CGRect(x: screen.minX, y: screen.minY + Self.listTop,
               width: screen.width, height: max(0, screen.height - Self.listTop - Self.listBottom))
    }

    private func scroll(screen: Int, desktop: String, anchor: UnitPoint?) {
        serial += 1
        lastScroll = Date()
        scrollRequest = ScrollRequest(serial: serial, screen: screen, desktop: desktop, anchor: anchor)
    }

    /// Only cards of the screen under the pointer count: a card scrolled out of view keeps a frame.
    private func hit(_ point: CGPoint) -> DropHit? {
        guard case .screen(let s) = DropHit.at(point, desktops: [:], screens: screenFrames) else { return nil }
        let mine = desktopFrames.filter { desktopScreen[$0.key] == s }
        // A card cut off by its screen's edge doesn't take the drop where it is clipped.
        let screen = screenFrames[s]!
        let list = listRegion(of: screen)
        let visible = mine.mapValues { $0.intersection(list) }.filter { !$0.value.isNull }
        return DropHit.at(point, desktops: visible, screens: [s: screen])
    }
}

extension View {
    /// Keeps `report` up to date with this view's frame in the map's space.
    func reportsMapFrame(_ report: @escaping (CGRect) -> Void) -> some View {
        background(GeometryReader { g in
            let f = g.frame(in: .named(MapDrag.space))
            Color.clear
                .onAppear { report(f) }
                .onChange(of: f) { _, new in report(new) }
        })
    }
}
