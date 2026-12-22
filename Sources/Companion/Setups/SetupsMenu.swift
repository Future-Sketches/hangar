import CompanionCore
import SwiftUI

/// «Setups» pop-up in the header: pick one, save the current screens as a new one.
struct SetupsMenu: View {
    let model: AppModel
    @Binding var naming: Bool

    var body: some View {
        Menu {
            ForEach(model.setups) { setup in
                Button {
                    Task { await model.chooseSetup(setup.id) }
                } label: {
                    if setup.name == model.activeSetupName {
                        Label(setup.name, systemImage: "checkmark")
                    } else {
                        Text(setup.name)
                    }
                }
            }
            if !model.setups.isEmpty { Divider() }
            if let plan = model.pendingWindowRestore, !plan.isEmpty {
                Button(plan.offerTitle) { Task { await model.applyPendingWindowRestore() } }
            }
            Button("Save current screens as new setup…") { naming = true }
            if case .baseTables = model.configProblem {
                Button("Move them into this setup") { Task { await model.moveBaseTablesIntoSetup() } }
            }
            Button("Undo last change") { Task { await model.undoLastChange() } }
        } label: {
            Label("Setups", systemImage: "square.stack.3d.up")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(model.isReadOnly)
    }
}

/// Name field shown in place of the map.
struct SaveSetupForm: View {
    let model: AppModel
    @Binding var naming: Bool
    @State private var name = suggestedName(for: DisplayWatcher.currentFingerprint())

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Save current screens as a new setup").font(.headline)
            Text("It keeps where each desktop goes on these screens. Your shortcuts and app rules are shared by all setups.")
                .font(.callout).foregroundStyle(.secondary)
            TextField("Name", text: $name).textFieldStyle(.roundedBorder).onSubmit(save)
            HStack {
                Spacer()
                Button("Cancel") { naming = false }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func save() {
        let clean = name.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return }
        naming = false
        Task { await model.saveCurrentScreensAsNew(name: clean) }
    }
}
