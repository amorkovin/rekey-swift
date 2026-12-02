import AppKit
import SwiftUI

/// The onboarding window content: three steps and a footer. Spec 03 §6. Fixed 720×520.
struct OnboardingView: View {
    static let size = CGSize(width: 720, height: 520)

    @Bindable var model: OnboardingViewModel
    var icon: NSImage?

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                AppIconView(image: icon)
                    .padding(.bottom, 18)
                Group {
                    switch model.step {
                    case 1: WelcomeStep(model: model)
                    case 2: ProviderStep(model: model)
                    default: AccessibilityStep(model: model)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .padding(.top, 48)
            .padding(.horizontal, 72)

            OnboardingFooter(model: model)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Tokens.Palette.bgOnboarding)
        .foregroundStyle(Tokens.Palette.text)
        .font(Tokens.Fonts.base)
    }
}

// MARK: - Chrome

private struct AppIconView: View {
    let image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: 16).fill(Tokens.Palette.accentStrong)
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct OnboardingFooter: View {
    let model: OnboardingViewModel

    var body: some View {
        HStack {
            HStack {
                if model.step > 1 {
                    Button("Back") { model.back() }
                        .buttonStyle(OnboardingButtonStyle(kind: .secondary))
                }
                Spacer(minLength: 0)
            }
            .frame(width: 160)

            Spacer()
            StepDots(step: model.step, count: OnboardingViewModel.stepCount)
            Spacer()

            HStack {
                Spacer(minLength: 0)
                primaryButton
            }
            .frame(width: 160)
        }
        .padding(.top, 16)
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
    }

    @ViewBuilder private var primaryButton: some View {
        let button = Button(model.primaryTitle) { Task { await model.advance() } }
            .buttonStyle(OnboardingButtonStyle(kind: .primary))
            .disabled(!model.canAdvance)
        if model.step == 2 {
            button // Return is handled by the key field itself
        } else {
            button.keyboardShortcut(.defaultAction)
        }
    }
}

private struct StepDots: View {
    let step: Int
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...count, id: \.self) { index in
                Capsule()
                    .fill(index == step ? Tokens.Palette.accentStrong : Tokens.Palette.switchOff)
                    .frame(width: index == step ? 18 : 6, height: 6)
            }
        }
        .animation(.easeOut(duration: 0.2), value: step)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step) of \(count)")
    }
}

private struct OnboardingButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }
    let kind: Kind
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.buttonLarge, style: .continuous)
        configuration.label
            .font(Tokens.Fonts.button)
            .foregroundStyle(kind == .primary ? Color.white : Tokens.Palette.text)
            .padding(.horizontal, 18)
            .frame(minWidth: kind == .primary ? 0 : 60, minHeight: Tokens.Size.buttonLargeHeight)
            .background {
                switch kind {
                case .primary:
                    shape.fill(Tokens.Palette.accentStrong.opacity(configuration.isPressed ? 0.85 : 1))
                case .secondary:
                    shape.fill(configuration.isPressed ? Tokens.Palette.pressed : Tokens.Palette.surface)
                        .overlay(shape.strokeBorder(Tokens.Palette.borderStrong))
                }
            }
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(shape)
    }
}

// MARK: - Shared text

private struct StepHeading: View {
    let title: String
    let lead: String

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 26, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(lead)
                .font(.system(size: 14))
                .foregroundStyle(Tokens.Palette.text3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 500)
        }
    }
}

// MARK: - Step 1

private struct WelcomeStep: View {
    let model: OnboardingViewModel

    var body: some View {
        VStack(spacing: 28) {
            StepHeading(
                title: "Rewrite any text with a shortcut",
                lead: "Rekey sends selected text to AI with your prompt and puts the result back — in any app."
            )
            HStack(spacing: 12) {
                card {
                    Text("Select text")
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Tokens.Palette.selection, in: RoundedRectangle(cornerRadius: 3))
                } caption: {
                    Text("in Mail, Slack, Notes…")
                }
                card {
                    if let symbols = model.exampleShortcut {
                        KeyCaps(symbols: symbols)
                    } else {
                        Text("Press a shortcut")
                    }
                } caption: {
                    if let name = model.exampleActionName, model.exampleShortcut != nil {
                        Text("press a shortcut, e.g. “\(name)”")
                    } else {
                        Text("press an action’s shortcut")
                    }
                }
                card {
                    Text("Text is replaced").fontWeight(.semibold)
                } caption: {
                    Text("simplified, fixed, translated")
                }
            }
        }
    }

    private func card<Visual: View, Caption: View>(
        @ViewBuilder visual: () -> Visual, @ViewBuilder caption: () -> Caption
    ) -> some View {
        VStack(spacing: 10) {
            visual().frame(minHeight: 30)
            caption()
                .font(.system(size: 12))
                .foregroundStyle(Tokens.Palette.text3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 16).padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 100)
        .background(Tokens.Palette.surface, in: RoundedRectangle(cornerRadius: Tokens.Radius.pane, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.pane, style: .continuous).strokeBorder(Tokens.Palette.border))
    }
}

private struct KeyCaps: View {
    let symbols: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Tokens.Palette.text)
                    .frame(minWidth: 28, minHeight: 28)
                    .padding(.horizontal, symbol.count > 1 ? 6 : 0)
                    .background(Tokens.Palette.kbdBg, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Tokens.Palette.kbdBorder))
                    .shadow(color: Color.black.opacity(0.10), radius: 0, y: 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(symbols.joined(separator: " "))
    }
}

// MARK: - Step 2

private struct ProviderStep: View {
    @Bindable var model: OnboardingViewModel

    var body: some View {
        VStack(spacing: 24) {
            StepHeading(
                title: "Connect an AI provider",
                lead: "Pick a provider and paste your API key. The key stays in your Mac’s Keychain and is only sent to that provider."
            )
            VStack(alignment: .leading, spacing: 6) {
                label("Provider")
                Picker("Provider", selection: Binding(get: { model.provider }, set: { model.selectProvider($0) })) {
                    ForEach(model.providers) { Text($0.displayName).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 32)
                .disabled(model.isChecking)

                label("API key").padding(.top, 8)
                APIKeyField(
                    hint: model.hint,
                    placeholder: model.keyPlaceholder,
                    newKey: $model.newKey,
                    onSubmit: { Task { await model.continueFromKeyStep() } }
                )
                .frame(height: 32)
                .id(model.provider)

                KeyStatusLine(status: model.status)
                    .padding(.top, 2)

                Button { model.openKeyPage() } label: {
                    Text("Where do I get a key?")
                        .foregroundStyle(Tokens.Palette.link)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .frame(width: 380, alignment: .leading)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .semibold))
    }
}

private struct KeyStatusLine: View {
    let status: OnboardingViewModel.KeyStatus

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(color)
            .frame(minHeight: 16, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var text: String {
        switch status {
        case .none: ""
        case .saved: "A key is already saved"
        case .checking: "Checking…"
        case .error(let message): message
        case .keySaved: "Key saved"
        }
    }

    private var color: Color {
        switch status {
        case .none, .checking: Tokens.Palette.text3
        case .saved, .keySaved: Tokens.Palette.ok
        case .error: Tokens.Palette.danger
        }
    }
}

// MARK: - Step 3

private struct AccessibilityStep: View {
    let model: OnboardingViewModel

    var body: some View {
        VStack(spacing: 24) {
            StepHeading(
                title: "Allow Accessibility access",
                lead: "macOS needs your permission for Rekey to read the selected text and type the result back."
            )
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("System Settings › Privacy & Security › Accessibility")
                            .fontWeight(.semibold)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Turn on Rekey in the list")
                            .font(.system(size: 12))
                            .foregroundStyle(Tokens.Palette.text3)
                    }
                    Spacer(minLength: 0)
                    Button("Open") { model.openAccessibilitySettings() }
                        .buttonStyle(OpenButtonStyle())
                }
                .padding(.vertical, 12).padding(.horizontal, 14)
                .frame(width: 440)
                .background(Tokens.Palette.surface, in: RoundedRectangle(cornerRadius: Tokens.Radius.pane, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.pane, style: .continuous).strokeBorder(Tokens.Palette.border))

                HStack(spacing: 6) {
                    Image(systemName: model.accessibilityAllowed ? "checkmark.circle.fill" : "clock")
                    Text(model.accessibilityAllowed ? "Access allowed" : "Waiting for permission…")
                }
                .font(.system(size: 12))
                .foregroundStyle(model.accessibilityAllowed ? Tokens.Palette.ok : Tokens.Palette.text3)
            }
        }
        .task { await model.pollAccessibility() }
    }
}

private struct OpenButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.button, style: .continuous)
        configuration.label
            .font(Tokens.Fonts.button)
            .padding(.horizontal, 14)
            .frame(minHeight: Tokens.Size.buttonHeight)
            .background(configuration.isPressed ? Tokens.Palette.pressed : Tokens.Palette.surface, in: shape)
            .overlay(shape.strokeBorder(Tokens.Palette.borderStrong))
    }
}
