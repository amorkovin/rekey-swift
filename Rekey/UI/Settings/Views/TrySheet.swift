import SwiftUI

extension TryActionModel: Identifiable {}

/// "Try on sample text" dialog (sheet, 480 wide). Spec 03 §3.2.
struct TrySheet: View {
    @ObservedObject var model: TryActionModel
    let onClose: () -> Void
    @FocusState private var sampleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Tokens.Palette.text)
                .lineLimit(1)
            Text("Sample text")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Tokens.Palette.text2)
            TextEditor(text: $model.sample)
                .font(Tokens.Fonts.base)
                .scrollContentBackground(.hidden)
                .focused($sampleFocused)
                .padding(.horizontal, 5)
                .padding(.vertical, 6)
                .frame(height: 96)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.box).fill(Tokens.Palette.surface))
                .overlay(
                    RoundedRectangle(cornerRadius: Tokens.Radius.box)
                        .strokeBorder(sampleFocused ? Tokens.Palette.accent : Tokens.Palette.borderStrong, lineWidth: 1)
                )
                .accessibilityLabel("Sample text")
            result
            HStack(spacing: 8) {
                Spacer()
                Button(action: onClose) {
                    Text("Close").frame(minWidth: 52)
                }
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
                Button(action: model.run) {
                    HStack(spacing: 6) {
                        Text("Run").fontWeight(.semibold)
                        Text("⌘↩").font(.system(size: 11)).foregroundStyle(Tokens.Palette.accentText)
                    }
                    .frame(minWidth: 64)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model.isRunning)
            }
            .padding(.top, 4)
        }
        .padding(.top, 16)
        .padding(.horizontal, 18)
        .padding(.bottom, 18)
        .frame(width: 480)
        .background(Tokens.Palette.bg)
        .onAppear { sampleFocused = true }
    }

    private var result: some View {
        ScrollView {
            Group {
                switch model.state {
                case .idle:
                    Text("The result appears here").foregroundStyle(Tokens.Palette.text3)
                case .running:
                    Text("Running…").foregroundStyle(Tokens.Palette.text3)
                case .success(let text):
                    Text(text).foregroundStyle(Tokens.Palette.text).textSelection(.enabled)
                case .failure(let message):
                    Text(message).foregroundStyle(Tokens.Palette.danger).textSelection(.enabled)
                }
            }
            .font(Tokens.Fonts.base)
            .lineSpacing(4)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(minHeight: 72, maxHeight: 180)
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.box).fill(Tokens.Palette.resultBg))
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.box).strokeBorder(Tokens.Palette.resultBorder, lineWidth: 1))
        .accessibilityAddTraits(.updatesFrequently)
    }
}
