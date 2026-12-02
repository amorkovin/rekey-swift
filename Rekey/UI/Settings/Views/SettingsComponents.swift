import AppKit
import SwiftUI

// Building blocks of the Settings tabs, after the `ui.css` classes of spec 03 §1.3: section labels, the
// rounded group box with separated rows, status labels, key caps and `%text%` chips.

/// 11 pt semibold muted label above a group box (4 pt left padding).
struct SettingsSectionLabel: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(Tokens.Fonts.sectionLabel)
            .foregroundStyle(Tokens.Palette.text3)
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// `.box`: surface fill, radius 8, 1 px border. Put a `SettingsRowSeparator` between rows.
struct SettingsBox<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.box).fill(Tokens.Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.box).strokeBorder(Tokens.Palette.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.box))
    }
}

/// The 1 px line between box rows.
struct SettingsRowSeparator: View {
    var body: some View {
        Rectangle().fill(Tokens.Palette.separator).frame(height: 1)
    }
}

/// A box row: label left, control right; min height 40, padding 8×12, gap 12.
struct SettingsRow<Label: View, Control: View>: View {
    @ViewBuilder let label: Label
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 12) {
            label
                .font(Tokens.Fonts.base)
                .foregroundStyle(Tokens.Palette.text)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
            control
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 40)
    }
}

extension SettingsRow where Label == Text {
    init(_ title: String, @ViewBuilder control: () -> Control) {
        self.label = Text(title)
        self.control = control()
    }
}

/// 12 pt status with a 14 pt icon (gap 5) in ok / warn / bad / muted colors.
struct SettingsStatusLabel: View {
    enum Tone { case muted, ok, warn, bad }

    let text: String
    let tone: Tone
    var showsIcon = true

    var body: some View {
        HStack(spacing: 5) {
            if showsIcon, let icon {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                    .frame(width: 14, height: 14)
            }
            Text(text).font(.system(size: 12)).lineLimit(1)
        }
        .foregroundStyle(color)
        .accessibilityElement(children: .combine)
    }

    private var icon: String? {
        switch tone {
        case .muted: nil
        case .ok: "checkmark.circle.fill"
        case .warn: "exclamationmark.triangle.fill"
        case .bad: "xmark.circle.fill"
        }
    }

    private var color: Color {
        switch tone {
        case .muted: Tokens.Palette.text3
        case .ok: Tokens.Palette.ok
        case .warn: Tokens.Palette.warn
        case .bad: Tokens.Palette.danger
        }
    }
}

extension SettingsStatusLabel.Tone {
    init(_ tone: KeyCheckState.Tone) {
        switch tone {
        case .muted: self = .muted
        case .ok: self = .ok
        case .warn: self = .warn
        case .bad: self = .bad
        }
    }
}

/// Key caps of an accelerator (`⌃ ⌥ ⇧ G`), spec 03 §2.1. `onAccent` = the translucent white style of a
/// selected list row.
struct SettingsKeyCaps: View {
    let symbols: [String]
    var small = false
    var onAccent = false

    init(symbols: [String], small: Bool = false, onAccent: Bool = false) {
        self.symbols = symbols
        self.small = small
        self.onAccent = onAccent
    }

    init(accelerator: String, small: Bool = false, onAccent: Bool = false) {
        self.init(symbols: KeyCombo(accelerator: accelerator)?.displaySymbols ?? [], small: small, onAccent: onAccent)
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.system(size: small ? 11 : 12, weight: .medium))
                    .foregroundStyle(onAccent ? Color.white : Tokens.Palette.text)
                    .padding(.horizontal, 5)
                    .frame(minWidth: small ? 18 : 20, minHeight: small ? 18 : 20)
                    .background(
                        RoundedRectangle(cornerRadius: small ? 4 : 5)
                            .fill(onAccent ? Color.white.opacity(0.22) : Tokens.Palette.kbdBg)
                            .shadow(color: .black.opacity(onAccent ? 0 : 0.10), radius: 0, x: 0, y: 1)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: small ? 4 : 5)
                            .strokeBorder(onAccent ? Color.white.opacity(0.35) : Tokens.Palette.kbdBorder, lineWidth: 1)
                    )
            }
        }
        .accessibilityElement(children: .ignore)
    }
}

/// Inline `%text%` chip: SF Mono 11, radius 4.
struct SettingsCodeChip: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Tokens.Fonts.code)
            .foregroundStyle(Tokens.Palette.codeText)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 4).fill(Tokens.Palette.codeBg))
    }
}

/// `+` / `-` bar under a list (32×28 buttons with right borders, surface2 background).
struct SettingsListBar<Trailing: View>: View {
    let addLabel: String
    let removeLabel: String
    let canRemove: Bool
    let onAdd: () -> Void
    let onRemove: () -> Void
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 0) {
            barButton("plus", label: addLabel, enabled: true, action: onAdd)
            barButton("minus", label: removeLabel, enabled: canRemove, action: onRemove)
            trailing
                .padding(.horizontal, 8)
            Spacer(minLength: 0)
        }
        .frame(height: 28)
        .background(Tokens.Palette.surface2)
        .overlay(alignment: .top) { Rectangle().fill(Tokens.Palette.separator).frame(height: 1) }
    }

    private func barButton(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 32, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Tokens.Palette.text2 : Tokens.Palette.iconMuted)
        .disabled(!enabled)
        .overlay(alignment: .trailing) { Rectangle().fill(Tokens.Palette.border).frame(width: 1) }
        .accessibilityLabel(label)
        .help(label)
    }
}

extension SettingsListBar where Trailing == EmptyView {
    init(addLabel: String, removeLabel: String, canRemove: Bool, onAdd: @escaping () -> Void, onRemove: @escaping () -> Void) {
        self.init(addLabel: addLabel, removeLabel: removeLabel, canRemove: canRemove, onAdd: onAdd, onRemove: onRemove) { EmptyView() }
    }
}

/// 11 pt warning line under a box (role=alert). Keeps its height when empty so the layout doesn't jump.
struct SettingsWarningLine: View {
    let text: String?

    var body: some View {
        Text(text ?? " ")
            .font(Tokens.Fonts.small)
            .foregroundStyle(Tokens.Palette.warn)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)
            .opacity(text == nil ? 0 : 1)
            .accessibilityHidden(text == nil)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// A multi-line prompt editor: 13 pt, line-height 1.5, radius 8, 10×12 padding, no spellcheck.
struct SettingsPromptEditor: View {
    @Binding var text: String
    var accessibilityLabel: String
    var onFocusChange: (Bool) -> Void = { _ in }
    @FocusState private var focused: Bool

    var body: some View {
        TextEditor(text: $text)
            .font(Tokens.Fonts.base)
            .lineSpacing(3.5)
            .scrollContentBackground(.hidden)
            .autocorrectionDisabled()
            .focused($focused)
            .padding(.horizontal, 7)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.box).fill(Tokens.Palette.surface))
            .overlay(
                RoundedRectangle(cornerRadius: Tokens.Radius.box)
                    .strokeBorder(focused ? Tokens.Palette.accent : Tokens.Palette.borderStrong, lineWidth: 1)
            )
            .accessibilityLabel(accessibilityLabel)
            .onChange(of: focused) { _, newValue in onFocusChange(newValue) }
    }
}

/// An NSView behind the toolbar that drags the window (the HTML toolbar was a drag region).
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
