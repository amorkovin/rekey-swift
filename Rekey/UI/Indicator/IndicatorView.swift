import SwiftUI

/// The pill itself (spec 03 §7): always dark, icon + label + hint + optional button, with a shadow
/// drawn in-view inside a 10 pt margin.
struct IndicatorView: View {
    let state: IndicatorState

    var body: some View {
        HStack(spacing: Tokens.Spacing.indicatorGap) {
            IndicatorIcon(kind: state.kind)
            Text(state.label)
                .font(Tokens.Fonts.indicatorLabel)
                .foregroundStyle(Tokens.Indicator.text)
                .lineLimit(1)
            if let hint = state.hint, !hint.isEmpty {
                Text(hint)
                    .font(Tokens.Fonts.indicatorHint)
                    .foregroundStyle(Tokens.Indicator.hint)
                    .lineLimit(1)
            }
            if let button = state.button {
                IndicatorButtonView(title: button.title)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, state.button == nil ? 12 : 6)
        .frame(height: Tokens.Size.indicatorHeight)
        .background(Capsule().fill(Tokens.Indicator.background))
        .shadow(color: Tokens.Indicator.shadow, radius: 6, x: 0, y: 4)
        .padding(IndicatorLayout.margin)
        .fixedSize()
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
    }
}

private struct IndicatorButtonView: View {
    let title: String
    @State private var hovering = false

    var body: some View {
        Text(title)
            .font(Tokens.Fonts.indicatorButton)
            .foregroundStyle(Tokens.Indicator.text)
            .padding(.horizontal, 10)
            .frame(height: Tokens.Size.indicatorButtonHeight)
            .background(Capsule().fill(hovering ? Tokens.Indicator.buttonFillHover : Tokens.Indicator.buttonFill))
            .onHover { hovering = $0 }
    }
}

private struct IndicatorIcon: View {
    let kind: IndicatorState.Kind

    var body: some View {
        Group {
            switch kind {
            case .working:
                SpinnerArc()
            case .done:
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Tokens.Indicator.success)
            case .copied:
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Tokens.Indicator.text)
            case .error:
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Tokens.Indicator.warning)
            case .empty:
                Image(systemName: "text.alignleft")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Tokens.Indicator.emptyIcon)
            }
        }
        .frame(width: Tokens.Size.indicatorIcon, height: Tokens.Size.indicatorIcon)
    }
}

/// White arc over a 25% white track; rotates unless Reduce Motion is on.
private struct SpinnerArc: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.25), lineWidth: 2)
            Circle()
                .trim(from: 0, to: 0.28)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(spinning ? 360 : 0))
        }
        .padding(1)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) {
                spinning = true
            }
        }
    }
}

#if DEBUG
#Preview("Indicator states") {
    VStack(alignment: .leading, spacing: 0) {
        IndicatorView(state: .working("Fix grammar"))
        IndicatorView(state: .replaced)
        IndicatorView(state: .copied)
        IndicatorView(state: .empty)
        IndicatorView(state: .error("Needs Accessibility access", button: .fix))
    }
    .padding()
    .background(Color.gray)
}
#endif
