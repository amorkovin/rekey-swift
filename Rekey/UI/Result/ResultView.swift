import SwiftUI

/// State behind the result window; updated in place when a new result arrives.
@MainActor
final class ResultViewModel: ObservableObject {
    @Published var title = "Result"
    @Published var text = ""
    @Published var copied = false
    @Published var speaking = false

    var onCopy: () -> Void = {}
    var onToggleSpeak: () -> Void = {}
    var onClose: () -> Void = {}

    /// "Result" when the action name is empty (spec 03 §5).
    static func displayTitle(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Result" : title
    }
}

/// Result window content (spec 03 §5): 38 pt title row, result pane with Copy/Speak bar, Close footer.
struct ResultView: View {
    @ObservedObject var model: ResultViewModel

    private var canSpeak: Bool {
        model.speaking || !model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(model.title)
                .font(Tokens.Fonts.titlebar)
                .foregroundStyle(Tokens.Palette.text)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: Tokens.Size.titlebarHeight)
                .padding(.horizontal, 80) // keep clear of the traffic lights

            VStack(spacing: Tokens.Spacing.windowGap) {
                pane
                footer
            }
            .padding(.top, Tokens.Spacing.windowTop - 6)
            .padding(.horizontal, Tokens.Spacing.windowSide)
            .padding(.bottom, Tokens.Spacing.windowBottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Tokens.Palette.bg)
    }

    private var pane: some View {
        VStack(spacing: 0) {
            ScrollView {
                Text(model.text)
                    .font(Tokens.Fonts.pane)
                    .lineSpacing(4.5)
                    .foregroundStyle(Tokens.Palette.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Rectangle().fill(Tokens.Palette.resultSep).frame(height: 1)
            HStack {
                Button(action: model.onToggleSpeak) {
                    Image(systemName: model.speaking ? "stop.fill" : "speaker.wave.2")
                        .font(.system(size: 14))
                        .frame(width: Tokens.Size.iconButton, height: Tokens.Size.iconButton)
                        .foregroundStyle(model.speaking ? Tokens.Palette.accentStrong : Tokens.Palette.resultAction)
                }
                .buttonStyle(.plain)
                .disabled(!canSpeak)
                .opacity(canSpeak ? 1 : 0.4)
                .help(model.speaking ? "Stop speaking" : "Speak result")
                .accessibilityLabel(model.speaking ? "Stop speaking" : "Speak result")
                Spacer()
                Button(action: model.onCopy) {
                    HStack(spacing: 5) {
                        Image(systemName: model.copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 12))
                        Text(model.copied ? "Copied" : "Copy")
                            .font(Tokens.Fonts.button)
                    }
                    .foregroundStyle(Tokens.Palette.resultAction)
                    .padding(.horizontal, 8)
                    .frame(height: Tokens.Size.iconButton)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
        .background(
            RoundedRectangle(cornerRadius: Tokens.Radius.pane).fill(Tokens.Palette.resultBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Tokens.Radius.pane).stroke(Tokens.Palette.resultBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.pane))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Spacer()
            Text("esc")
                .font(Tokens.Fonts.small)
                .foregroundStyle(Tokens.Palette.text3)
            Button(action: model.onClose) {
                Text("Close")
                    .font(Tokens.Fonts.button)
                    .foregroundStyle(Tokens.Palette.text)
                    .padding(.horizontal, 14)
                    .frame(height: Tokens.Size.buttonLargeHeight)
                    .background(
                        RoundedRectangle(cornerRadius: Tokens.Radius.buttonLarge).fill(Tokens.Palette.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Tokens.Radius.buttonLarge)
                            .stroke(Tokens.Palette.borderStrong, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
    }
}
