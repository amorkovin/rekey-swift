import SwiftUI

/// Translation window content (spec 03 §4): title row, source pane, language row, result pane, footer.
struct TranslationView: View {
    @ObservedObject var model: TranslationViewModel
    var onClose: () -> Void = {}
    var onOpenSettings: (SettingsTab) -> Void = { _ in }

    @State private var sourceFocused = false
    @State private var flash = false

    var body: some View {
        VStack(spacing: 0) {
            Text("Translate")
                .font(Tokens.Fonts.titlebar)
                .foregroundStyle(Tokens.Palette.text)
                .frame(maxWidth: .infinity)
                .frame(height: Tokens.Size.titlebarHeight)
                .padding(.horizontal, 80) // keep clear of the traffic lights
            Rectangle().fill(Tokens.Palette.separator).frame(height: 1)

            VStack(spacing: Tokens.Spacing.windowGap) {
                sourcePane
                languageRow
                resultPane
                footer
            }
            .padding(.top, Tokens.Spacing.windowTop)
            .padding(.horizontal, Tokens.Spacing.windowSide)
            .padding(.bottom, Tokens.Spacing.windowBottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Tokens.Palette.bg)
    }

    // MARK: Source pane

    private var sourcePane: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                SourceTextEditor(
                    text: $model.source,
                    focusRequest: model.focusRequest,
                    onFocusChange: { sourceFocused = $0 }
                )
                if model.source.isEmpty {
                    Text("Type or paste text — selected text appears here automatically")
                        .font(Tokens.Fonts.pane)
                        .foregroundStyle(Tokens.Palette.text3)
                        .padding(.horizontal, 14)
                        .padding(.top, 20) // the editor's 1.5 line height puts its text lower
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            Rectangle().fill(Tokens.Palette.separator).frame(height: 1)
            HStack {
                Text(model.detectedLanguage.isEmpty ? "" : "Detected: \(model.detectedLanguage)")
                    .font(Tokens.Fonts.small)
                    .foregroundStyle(Tokens.Palette.text3)
                    .lineLimit(1)
                Spacer()
                speakButton(tag: .input, label: "Speak text", action: model.toggleSpeakSource)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
        }
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.pane).fill(Tokens.Palette.surface))
        .overlay(
            RoundedRectangle(cornerRadius: Tokens.Radius.pane)
                .stroke(sourceFocused ? Tokens.Palette.accent : Tokens.Palette.borderStrong, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.pane))
    }

    private func speakButton(tag: SpeechTag, label: String, action: @escaping () -> Void) -> some View {
        let speaking = model.speakingTag == tag
        let enabled = model.canSpeak(tag)
        return Button(action: action) {
            Image(systemName: speaking ? "stop.fill" : "speaker.wave.2")
                .font(.system(size: 14))
                .frame(width: Tokens.Size.iconButton, height: Tokens.Size.iconButton)
                .foregroundStyle(speaking ? Tokens.Palette.accentStrong : (tag == .input ? Tokens.Palette.text3 : Tokens.Palette.resultAction))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .help(speaking ? "Stop speaking" : label)
        .accessibilityLabel(speaking ? "Stop speaking" : label)
    }

    // MARK: Language row

    @ViewBuilder
    private var languageRow: some View {
        if model.languages.isEmpty {
            HStack {
                Button { onOpenSettings(.translator) } label: {
                    Text("Add languages in Settings")
                        .font(Tokens.Fonts.base)
                        .foregroundStyle(Tokens.Palette.link)
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .frame(height: 34)
        } else {
            HStack(spacing: 12) {
                LanguageSegmentedControl(
                    languages: model.languages,
                    selected: model.selectedLanguage,
                    onSelect: model.selectLanguage,
                    onStep: model.stepLanguage
                )
                Spacer(minLength: 0)
                switchHint
            }
        }
    }

    @ViewBuilder
    private var switchHint: some View {
        let hint = model.switchHint
        if !hint.previous.isEmpty || !hint.next.isEmpty {
            HStack(spacing: 6) {
                if !hint.previous.isEmpty { TranslationKeyCaps(symbols: hint.previous, size: .small) }
                if !hint.next.isEmpty { TranslationKeyCaps(symbols: hint.next, size: .small) }
                Text("switch")
                    .font(Tokens.Fonts.small)
                    .foregroundStyle(Tokens.Palette.text3)
            }
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.switchHintAccessibilityLabel ?? "")
        }
    }

    // MARK: Result pane

    private var resultPane: some View {
        VStack(spacing: 0) {
            ScrollView {
                resultContent
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            Rectangle().fill(Tokens.Palette.resultSep).frame(height: 1)
            HStack {
                speakButton(tag: .translated, label: "Speak translation", action: model.toggleSpeakTranslation)
                Spacer()
                copyButton
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.pane).fill(Tokens.Palette.resultBg))
        .overlay(
            RoundedRectangle(cornerRadius: Tokens.Radius.pane).stroke(Tokens.Palette.resultBorder, lineWidth: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Tokens.Radius.pane)
                .stroke(Tokens.Palette.accent.opacity(flash ? 0.5 : 0), lineWidth: 3)
                .allowsHitTesting(false)
        )
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.pane))
        .onChange(of: model.flashCount) {
            flash = true
            withAnimation(.easeOut(duration: 0.5)) { flash = false }
        }
    }

    @ViewBuilder
    private var resultContent: some View {
        switch model.output {
        case .empty:
            Text("Translation appears here")
                .font(Tokens.Fonts.pane)
                .foregroundStyle(Tokens.Palette.text3)
        case .translating:
            HStack(spacing: 8) {
                SpinnerView()
                Text("Translating…")
                    .font(Tokens.Fonts.pane)
                    .foregroundStyle(Tokens.Palette.text3)
            }
        case .text(let text):
            Text(text)
                .font(Tokens.Fonts.pane)
                .lineSpacing(4.5)
                .foregroundStyle(Tokens.Palette.text)
                .textSelection(.enabled)
        case .failure(let failure):
            if failure.opensGeneralSettings {
                Button { onOpenSettings(.general) } label: {
                    Text(failure.message).underline()
                }
                .buttonStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Tokens.Palette.danger)
                .multilineTextAlignment(.leading)
            } else {
                Text(failure.message)
                    .font(.system(size: 13))
                    .foregroundStyle(Tokens.Palette.danger)
                    .textSelection(.enabled)
            }
        }
    }

    private var copyButton: some View {
        let enabled = model.translatedText != nil
        return Button(action: model.copy) {
            HStack(spacing: 5) {
                Image(systemName: model.copied ? "checkmark" : "doc.on.doc").font(.system(size: 12))
                Text(model.copied ? "Copied" : "Copy").font(Tokens.Fonts.button)
                Text("⌘⌥C").font(Tokens.Fonts.small).opacity(0.7)
            }
            .foregroundStyle(Tokens.Palette.resultAction)
            .padding(.horizontal, 8)
            .frame(height: Tokens.Size.iconButton)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Spacer()
            Button(action: onClose) {
                HStack(spacing: 8) {
                    Text("Close").font(Tokens.Fonts.button).foregroundStyle(Tokens.Palette.text)
                    Text("esc").font(Tokens.Fonts.small).foregroundStyle(Tokens.Palette.text3)
                }
                .padding(.horizontal, 14)
                .frame(height: Tokens.Size.buttonLargeHeight)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.buttonLarge).fill(Tokens.Palette.surface))
                .overlay(
                    RoundedRectangle(cornerRadius: Tokens.Radius.buttonLarge)
                        .stroke(Tokens.Palette.borderStrong, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            Button { model.translate() } label: {
                HStack(spacing: 8) {
                    Text("Translate").font(Tokens.Fonts.button.weight(.semibold)).foregroundStyle(.white)
                    Text("⌘↩").font(Tokens.Fonts.small).foregroundStyle(Tokens.Palette.accentText)
                }
                .padding(.horizontal, 14)
                .frame(height: Tokens.Size.buttonLargeHeight)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.buttonLarge).fill(Tokens.Palette.accentStrong))
            }
            .buttonStyle(.plain)
            .disabled(model.isTranslating)
            .opacity(model.isTranslating ? 0.5 : 1)
        }
    }
}

/// 14 px rotating arc; static under Reduce Motion.
struct SpinnerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle = 0.0

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.7)
            .stroke(Tokens.Palette.text3, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .frame(width: 14, height: 14)
            .rotationEffect(.degrees(angle))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { angle = 360 }
            }
            .accessibilityHidden(true)
    }
}
