import CompanionCore
import SwiftUI

/// «Move to desktop ▸» and «Move to screen ▸»: the way to move a window without dragging it.
/// Used by the right-click menu on a chip and by the Move button next to the layout buttons.
struct MoveMenuItems: View {
    let targets: MoveTargets
    let onPick: (DropHit) -> Void

    var body: some View {
        if !targets.desktopGroups.isEmpty {
            Menu("Move to desktop") {
                ForEach(targets.desktopGroups) { group in
                    if let name = group.screenName {
                        Section(name) { entries(group.entries) }
                    } else {
                        entries(group.entries)
                    }
                }
            }
        }
        if !targets.screens.isEmpty {
            Menu("Move to screen") { entries(targets.screens) }
        }
    }

    private func entries(_ list: [MoveTargets.Entry]) -> some View {
        ForEach(list) { e in Button(e.title) { onPick(e.hit) } }
    }
}

/// The same choices as VoiceOver actions, so a chip can be moved without a pointer too.
struct MoveAccessibilityActions: ViewModifier {
    let targets: MoveTargets?
    let onPick: (DropHit) -> Void

    func body(content: Content) -> some View {
        if let targets, !targets.isEmpty {
            content.accessibilityActions {
                ForEach(targets.desktopGroups.flatMap(\.entries)) { e in
                    Button("Move to \(e.title.lowercased())") { onPick(e.hit) }
                }
                ForEach(targets.screens) { e in Button("Move to screen \(e.title)") { onPick(e.hit) } }
            }
        } else {
            content
        }
    }
}
