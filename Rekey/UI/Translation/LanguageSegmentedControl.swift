import SwiftUI

/// The large segmented control of target languages (spec 03 §1.3, §4): radio semantics; with the group
/// focused, left/right arrows step the selection without wrapping. Unlike the generic segmented style the
/// selected segment is accent-filled.
struct LanguageSegmentedControl: View {
    var languages: [String]
    var selected: String?
    var onSelect: (String) -> Void
    var onStep: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(languages, id: \.self) { language in
                    segment(language)
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 7).fill(Tokens.Palette.segmentBg))
            .padding(.vertical, 2) // room for the selected segment's shadow
            .padding(.trailing, 2)
            .focusable()
            .focusEffectDisabled() // the square system ring clashes with the rounded track; the accent fill shows the selection
            .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                guard press.modifiers.isDisjoint(with: [.command, .option]) else { return .ignored }
                onStep(press.key == .leftArrow ? -1 : 1)
                return .handled
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Translate to")
        }
        .scrollBounceBehavior(.basedOnSize)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func segment(_ language: String) -> some View {
        let isSelected = language == selected
        return Button { onSelect(language) } label: {
            // The selected language is filled with the accent (white semibold text), the others are
            // plain muted text, so the target language reads at a glance in light and dark mode.
            Text(language)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.white : Tokens.Palette.text2)
                .padding(.horizontal, 14)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isSelected ? Tokens.Palette.accent : Color.clear)
                        .shadow(color: .black.opacity(isSelected ? 0.18 : 0), radius: 1, y: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// Key caps of an accelerator (spec 03 §1.3, §2.1): rounded chips, 2 pt apart.
struct TranslationKeyCaps: View {
    enum Size {
        case small

        var minSide: CGFloat { 18 }
        var radius: CGFloat { 4 }
        var font: Font { .system(size: 11, weight: .medium) }
    }

    var symbols: [String]
    var size: Size = .small

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(size.font)
                    .foregroundStyle(Tokens.Palette.text2)
                    .padding(.horizontal, 5)
                    .frame(minWidth: size.minSide, minHeight: size.minSide)
                    .background(RoundedRectangle(cornerRadius: size.radius).fill(Tokens.Palette.kbdBg))
                    .overlay(RoundedRectangle(cornerRadius: size.radius).stroke(Tokens.Palette.kbdBorder, lineWidth: 1))
                    .shadow(color: .black.opacity(0.10), radius: 0, y: 1)
            }
        }
    }
}
