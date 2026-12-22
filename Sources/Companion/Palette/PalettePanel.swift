import AppKit
import CompanionCore
import Observation
import SwiftUI

/// What the palette view shows and does. The logic lives in `PaletteState` (tested in the core).
@MainActor @Observable
final class PaletteModel {
    var state: PaletteState
    var query: String {
        get { state.query }
        set { state.setQuery(newValue) }
    }
    @ObservationIgnored let run: (PaletteItem) -> Void
    @ObservationIgnored let close: () -> Void

    init(state: PaletteState, run: @escaping (PaletteItem) -> Void, close: @escaping () -> Void) {
        self.state = state
        self.run = run
        self.close = close
    }

    func runSelected() { if let item = state.selected { run(item) } }
}

/// The search box: a key-capable panel near the top of the screen you're working on.
/// It never activates the app, so the window you were in keeps its focus until you pick something.
@MainActor
enum PalettePanel {
    private static var panel: FloatingPanel?
    private static var model: PaletteModel?
    private static var observers: [Any] = []

    static var isOpen: Bool { panel != nil }

    static func show(items: [PaletteItem], history: PaletteHistory, run: @escaping (PaletteItem) -> Void) {
        hide(animated: false)
        let m = PaletteModel(state: PaletteState(items: items, history: history),
                             run: { item in hide(); run(item) }, close: { hide() })
        let host = NSHostingView(rootView: PaletteView(model: m))
        let size = NSSize(width: PaletteView.width + 48, height: PaletteView.height + 48)
        let p = FloatingPanel(size: size)
        p.allowsKey = true
        p.hasShadow = false // the view draws its own
        p.contentView = host
        if let f = FloatingPanel.screenInUse()?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - f.height * 0.12 + 24))
        }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        p.alphaValue = 0
        p.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = calm ? 0.01 : 0.12
            p.animator().alphaValue = 1
        }
        panel = p
        model = m
        // Clicking another window (or app) takes the key away: that closes it.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: p, queue: .main) { _ in
            Task { @MainActor in hide() }
        })
    }

    /// Fresh data arrived while the palette is open.
    static func update(items: [PaletteItem]) { model?.state.setItems(items) }

    static func hide(animated: Bool = true) {
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
        model = nil
        guard let p = panel else { return }
        panel = nil
        guard animated else { p.orderOut(nil); return }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = calm ? 0.01 : 0.1
            p.animator().alphaValue = 0
        }, completionHandler: { Task { @MainActor in p.orderOut(nil) } })
    }
}

struct PaletteView: View {
    static let width: CGFloat = 620
    static let height: CGFloat = 456
    @Bindable var model: PaletteModel
    @FocusState private var focused: Bool

    private var isQueryEmpty: Bool {
        model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 17))
                TextField("Search windows, desktops, or actions (e.g. 'send to 3', 'stack')…", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18))
                    .focused($focused)
                    .onSubmit { model.runSelected() }
                    .onKeyPress(.upArrow) { model.state.moveSelection(by: -1); return .handled }
                    .onKeyPress(.downArrow) { model.state.moveSelection(by: 1); return .handled }
                    .onKeyPress(.escape) { model.close(); return .handled }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            Divider()
            if model.state.results.isEmpty {
                Text("Nothing matches “\(model.query)”")
                    .foregroundStyle(.secondary).font(.system(size: 13))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            if isQueryEmpty {
                                let sections = PaletteSearch.sections(for: model.state.results, isQueryEmpty: true)
                                ForEach(sections) { section in
                                    Text(section.category.rawValue)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        .textCase(.uppercase)
                                        .padding(.horizontal, 10)
                                        .padding(.top, section.id == sections.first?.id ? 4 : 10)
                                        .padding(.bottom, 2)
                                    ForEach(section.entries) { entry in
                                        PaletteRow(result: entry.result, selected: entry.flatIndex == model.state.selectedIndex)
                                            .id(entry.result.id)
                                            .contentShape(Rectangle())
                                            .onTapGesture { model.run(entry.result.item) }
                                    }
                                }
                            } else {
                                ForEach(Array(model.state.results.enumerated()), id: \.element.id) { index, result in
                                    PaletteRow(result: result, selected: index == model.state.selectedIndex)
                                        .id(result.id)
                                        .contentShape(Rectangle())
                                        .onTapGesture { model.run(result.item) }
                                }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: model.state.selectedIndex) {
                        if let id = model.state.selected?.id { proxy.scrollTo(id) }
                    }
                }
            }
            Divider()
            footerBar
        }
        .frame(width: Self.width, height: Self.height, alignment: .top)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.3), radius: 22, y: 8)
        .padding(24)
        .onAppear { focused = true }
    }

    private var footerBar: some View {
        HStack(spacing: 14) {
            hintItem(key: "↩", label: "Run")
            hintItem(key: "↑↓", label: "Navigate")
            hintItem(key: "Esc", label: "Close")
            Spacer(minLength: 8)
            Text(model.state.results.count == 1 ? "1 item" : "\(model.state.results.count) items")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .frame(height: 28)
        .background(Color.primary.opacity(0.03))
    }

    private func hintItem(key: String, label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.primary.opacity(0.08)))
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}

private struct PaletteRow: View {
    let result: PaletteResult
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            rowIcon
            VStack(alignment: .leading, spacing: 1) {
                highlighted
                    .font(.system(size: 14, weight: .medium)).lineLimit(1)
                if let sub = result.item.subtitle {
                    Text(sub).font(.system(size: 11)).foregroundStyle(selected ? .white.opacity(0.8) : .secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let shortcut = result.item.shortcut {
                HStack(spacing: 4) {
                    ForEach(shortcut.components(separatedBy: ", then "), id: \.self) { piece in
                        Text(piece)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.primary.opacity(selected ? 0.0 : 0.1)))
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(selected ? Color.white.opacity(0.5) : .primary.opacity(0.12)))
                    }
                }
                .foregroundStyle(selected ? .white : .primary)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .foregroundStyle(selected ? .white : .primary)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? Color.accentColor : .clear))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var rowIcon: some View {
        if let bundleId = result.item.bundleId {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: AppIcons.icon(bundleId: bundleId))
                    .resizable()
                    .frame(width: 18, height: 18)
                if result.item.id.hasPrefix("send:") {
                    Image(systemName: "arrow.turn.up.right")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(2)
                        .background(Circle().fill(selected ? Color.black.opacity(0.45) : Color.accentColor))
                        .offset(x: 3, y: 3)
                }
            }
            .frame(width: 22, height: 20)
        } else {
            Image(systemName: result.item.symbol)
                .frame(width: 22)
                .foregroundStyle(selected ? .white : .secondary)
        }
    }

    /// The matched letters in bold.
    private var highlighted: Text {
        let marks = Set(result.titleMatches)
        var out = Text("")
        for (i, ch) in result.item.title.enumerated() {
            let piece = Text(String(ch))
            out = out + (marks.contains(i) ? piece.bold() : piece)
        }
        return out
    }
}
