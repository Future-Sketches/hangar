import CompanionCore
import SwiftUI

/// One screen, drawn at its real proportions, with its desktops inside.
struct ScreenView: View {
    let screen: Screen
    let size: CGSize
    let model: AppModel

    @Environment(MapDrag.self) private var drag
    private var targeted: Bool { drag.target == .screen(screen.id) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var compact: Bool { size.width < 140 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(screen.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.8))
                .lineLimit(1)
                .padding(.horizontal, 8).padding(.top, 6)
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(screen.desktops) { desktop in
                            DesktopCard(desktop: desktop, compact: compact, screenId: screen.id, model: model)
                        }
                    }
                    .padding(.horizontal, 5).padding(.bottom, 5)
                }
                // Dragging near the top or bottom edge, or resting on a half-hidden card, scrolls this list.
                .onChange(of: drag.scrollRequest) { _, req in
                    guard let req, req.screen == screen.id else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        proxy.scrollTo(req.desktop, anchor: req.anchor)
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(targeted ? Color.accentColor : Color.primary.opacity(0.10), lineWidth: targeted ? 2 : 1)
        )
        .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.3), value: targeted)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Screen \(screen.name)")
    }
}
