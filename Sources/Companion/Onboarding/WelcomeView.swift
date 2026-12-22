import CompanionCore
import SwiftUI

struct WelcomeView: View {
    let model: WelcomeModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var content: WelcomeContent { model.content }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch model.step {
                case .welcome:
                    welcomeStep
                case .surfaces:
                    surfacesStep
                case .modes:
                    modesStep
                case .safeConfig:
                    safeConfigStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 32)
            .padding(.bottom, 16)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.step)

            Divider()
            footerBar
        }
        .frame(width: 640, height: 460)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var topBar: some View {
        HStack {
            Text("Step \(model.step.stepNumber) of \(WelcomeStep.totalSteps)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            if !model.step.isLast {
                Button("Skip") { model.onDismiss() }
                    .buttonStyle(.borderless)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .help("Close this guide (Esc)")
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    // MARK: Screen 1 — Welcome

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(content.headline)
                    .font(.system(size: 26, weight: .bold))
                Text(content.tagline)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            menuBarDiagram

            statusRow

            if !model.canContinue {
                Text("Start AeroSpace to continue through setup, or click Skip to close this guide.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 8)
    }

    private var menuBarDiagram: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Circle().fill(Color.primary.opacity(0.16)).frame(width: 7, height: 7)
                    Circle().fill(Color.primary.opacity(0.16)).frame(width: 7, height: 7)
                    Circle().fill(Color.primary.opacity(0.16)).frame(width: 7, height: 7)
                }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "rectangle.3.group")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.accentColor))
                    Text("Click here anytime")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                }
                Image(systemName: "wifi")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Image(systemName: "battery.100")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )

            Text("Hangar lives in your menu bar and talks to AeroSpace through its CLI — no Accessibility or Screen Recording permissions required.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var statusRow: some View {
        AeroSpaceHealthView(model: model.appModel, showHealthyCard: true)
    }

    // MARK: Screen 2 — Three ways to work

    private var surfacesStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Three ways to work")
                    .font(.system(size: 22, weight: .bold))
                Text("Pick whichever fits the moment — they all stay in sync and teach your real AeroSpace keys.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 12) {
                ForEach(content.surfaces) { item in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: item.symbol)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                            Spacer(minLength: 4)
                            Text(item.shortcutBadge)
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.08)))
                                .lineLimit(1)
                        }
                        Text(item.title)
                            .font(.system(size: 14, weight: .semibold))
                        Text(item.summary)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.09), lineWidth: 1))
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }

    // MARK: Screen 3 — How AeroSpace modes work

    private var modesStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("How AeroSpace modes work")
                    .font(.system(size: 22, weight: .bold))
                Text("Modes group related actions under short single-key presses so you don’t need awkward four-key chords.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if content.modes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Live mode keys will appear once AeroSpace is running", systemImage: "keyboard")
                        .font(.callout.weight(.semibold))
                    Text("Your everyday shortcuts live in Main mode. Temporary sub-modes (like Split or Service) let you press one key to rearrange windows or reload config, then press Esc to return to Main.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(content.modes, id: \.name) { mode in
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 8) {
                                        Text(mode.title)
                                            .font(.system(size: 13, weight: .semibold))
                                        if let entry = mode.entryShortcut {
                                            Text(entry)
                                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.accentColor.opacity(0.14)))
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    Text(mode.summary)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                                if let exit = mode.exitHint {
                                    Text(exit)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                        }
                    }
                }
                .frame(maxHeight: 175)
            }

            if content.hasSubModes {
                HStack(spacing: 6) {
                    flowPill("Press entry key")
                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                    flowPill("Key Guide appears")
                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                    flowPill("Press one key")
                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                    flowPill("Esc returns to Main")
                    Spacer(minLength: 0)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }

    private func flowPill(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
    }

    // MARK: Screen 4 — Safe setups & undo

    private var safeConfigStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Safe setups & one-click undo")
                    .font(.system(size: 22, weight: .bold))
                Text("Change your monitors, shortcuts, or app rules without worrying about breaking ~/.aerospace.toml.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                safetyRow(
                    symbol: "square.stack.3d.up",
                    title: "Automatic Setups",
                    detail: content.activeSetupSummary
                )
                safetyRow(
                    symbol: "checkmark.shield",
                    title: "Validated & Backed Up First",
                    detail: "Every change shows a plain-English preview, runs an AeroSpace dry-run check, and saves a backup before writing."
                )
                safetyRow(
                    symbol: "arrow.uturn.backward",
                    title: "One-Click Undo",
                    detail: "Restore your previous config anytime with “Undo last change” in the menu bar, Command Palette, or Settings."
                )
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }

    private func safetyRow(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    // MARK: Footer

    private var footerBar: some View {
        HStack {
            if !model.step.isFirst {
                Button("Back") { model.goBack() }
                    .buttonStyle(.bordered)
            } else {
                Spacer().frame(width: 56)
            }

            Spacer()

            HStack(spacing: 8) {
                ForEach(WelcomeStep.allCases) { s in
                    let allowed = s == .welcome || model.canContinue
                    Button {
                        if allowed { model.step = s }
                    } label: {
                        Circle()
                            .fill(s == model.step ? Color.accentColor : Color.primary.opacity(allowed ? 0.22 : 0.10))
                            .frame(width: 8, height: 8)
                    }
                    .buttonStyle(.plain)
                    .disabled(!allowed)
                    .accessibilityLabel("Step \(s.stepNumber)")
                }
            }

            Spacer()

            if model.step.isLast {
                HStack(spacing: 8) {
                    Button("Open Settings") { model.onOpenSettings() }
                        .buttonStyle(.bordered)
                    Button("Start using \(AppInfo.name)") { model.onDismiss() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                Button("Next") { model.goNext() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canContinue)
                    .help(model.canContinue ? "Next step" : "Waiting for AeroSpace to answer — you can still click Skip")
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(.bar)
    }
}
