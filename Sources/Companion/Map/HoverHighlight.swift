import SwiftUI

/// Hover feedback for controls in the menu panel. macOS doesn't show hover on bordered or plain
/// buttons in a MenuBarExtra panel, so pointing at a button gave no sign it was clickable.
struct HoverHighlight: ViewModifier {
    var cornerRadius: CGFloat = 6
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let on = hovering && isEnabled
        return content
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(on ? 0.10 : 0))
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(on ? 0.55 : 0), lineWidth: 1)
                    .allowsHitTesting(false)
            )
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: on)
            .onHover { hovering = $0 }
    }
}

extension View {
    func hoverHighlight(cornerRadius: CGFloat = 6) -> some View {
        modifier(HoverHighlight(cornerRadius: cornerRadius))
    }
}
