import SwiftUI
import UniformTypeIdentifiers

/// Settings › Translator: shortcuts and languages on the left, the prompt on the right. Spec 03 §3.3.
struct TranslatorTab: View {
    @ObservedObject var model: TranslatorSettingsModel
    @ObservedObject var hotkeyStatus: HotkeyStatusModel

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                SettingsSectionLabel("Translation window")
                SettingsBox {
                    recorderRow("Open with", slot: .translator, isGlobal: true)
                    SettingsRowSeparator()
                    recorderRow("Previous language", slot: .previousLanguage, isGlobal: false)
                    SettingsRowSeparator()
                    recorderRow("Next language", slot: .nextLanguage, isGlobal: false)
                }
                SettingsWarningLine(text: model.warning)
                SettingsSectionLabel("Languages")
                    .padding(.top, 8)
                LanguageListView(model: model)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: 300)
            .frame(maxHeight: .infinity, alignment: .top)

            promptColumn
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func recorderRow(_ title: String, slot: ShortcutSlot, isGlobal: Bool) -> some View {
        SettingsRow(title) {
            ShortcutRecorder(
                accelerator: model.accelerator(for: slot),
                label: title,
                width: nil,
                isGlobal: isGlobal,
                hasProblem: slot == .translator && model.shortcutHasProblem,
                hotkeyStatus: hotkeyStatus,
                onChange: { model.setShortcut($0, for: slot) }
            )
            .fixedSize()
        }
    }

    private var promptColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                SettingsSectionLabel("Prompt")
                Spacer()
                Text("Variables")
                    .font(Tokens.Fonts.small)
                    .foregroundStyle(Tokens.Palette.text3)
                SettingsCodeChip("%lang%")
                SettingsCodeChip("%text%")
            }
            SettingsPromptEditor(
                text: Binding(get: { model.prompt }, set: { model.setPrompt($0) }),
                accessibilityLabel: "Translation prompt",
                onFocusChange: { focused in if !focused { model.flush() } }
            )
            .frame(minHeight: 120, maxHeight: .infinity)
            HStack {
                Spacer()
                Button("Restore default") { model.restoreDefaultPrompt() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Language list

/// Rows with a grip, inline rename (double-click or Return), drag and ⌘↑/⌘↓ reorder, Backspace/Delete to
/// remove, and the +/- bar.
private struct LanguageListView: View {
    @ObservedObject var model: TranslatorSettingsModel
    @State private var draftName = ""
    @State private var dragSource: Int?
    @State private var dropTarget: Int?
    @FocusState private var focus: Focus?

    private enum Focus: Hashable { case list, field }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(model.list.items.enumerated()), id: \.offset) { index, name in
                        row(index: index, name: name)
                    }
                }
                .padding(4)
            }
            .frame(maxHeight: .infinity)
            .focusable()
            .focusEffectDisabled()
            .focused($focus, equals: .list)
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                let offset = press.key == .upArrow ? -1 : 1
                if press.modifiers.contains(.command) || press.modifiers.contains(.option) {
                    model.editList { $0.moveSelectedLanguage(by: offset) }
                } else {
                    model.list.moveSelection(by: offset)
                }
                return .handled
            }
            .onKeyPress(.return) {
                guard let index = model.list.selection else { return .ignored }
                beginRename(index)
                return .handled
            }
            .onKeyPress(keys: [.delete, .deleteForward]) { _ in
                model.editList { $0.removeSelected() }
                return .handled
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Languages")

            SettingsListBar(
                addLabel: "Add language",
                removeLabel: "Remove language",
                canRemove: !model.list.items.isEmpty,
                onAdd: add,
                onRemove: { model.editList { $0.removeSelected() } }
            ) {
                Text("Drag to reorder · double-click to rename")
                    .font(Tokens.Fonts.small)
                    .foregroundStyle(Tokens.Palette.text3)
                    .lineLimit(1)
            }
        }
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.box).fill(Tokens.Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.box).strokeBorder(Tokens.Palette.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.box))
        .onChange(of: focus) { old, new in
            if old == .field && new != .field { commitRename() }
        }
    }

    @ViewBuilder private func row(index: Int, name: String) -> some View {
        let isSelected = model.list.selection == index
        HStack(spacing: 8) {
            GripIcon()
            if model.list.editing == index {
                TextField("Language name", text: $draftName)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .focused($focus, equals: .field)
                    .onSubmit(commitRename)
                    .onExitCommand(perform: cancelRename)
                    .accessibilityLabel("Language name")
            } else {
                Text(name)
                    .font(Tokens.Fonts.base)
                    .foregroundStyle(Tokens.Palette.text)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Tokens.Palette.pressed : Color.clear))
        .opacity(dragSource == index ? 0.4 : 1)
        .overlay(alignment: .top) { insertionLine(visible: dropTarget == index) }
        .overlay(alignment: .bottom) {
            insertionLine(visible: dropTarget == model.list.items.count && index == model.list.items.count - 1)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { beginRename(index) }
        .onTapGesture {
            if model.list.editing != nil { commitRename() }
            model.list.selection = index
            focus = .list
        }
        .onDrag {
            dragSource = index
            return NSItemProvider(object: String(index) as NSString)
        }
        .onDrop(of: [.text], delegate: LanguageDropDelegate(
            index: index, rowHeight: 32, count: model.list.items.count,
            source: $dragSource, target: $dropTarget,
            perform: { source, destination in model.editList { $0.move(from: source, to: destination) } }
        ))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func insertionLine(visible: Bool) -> some View {
        Rectangle()
            .fill(Tokens.Palette.accent)
            .frame(height: 2)
            .opacity(visible ? 1 : 0)
            .allowsHitTesting(false)
    }

    private func add() {
        model.editList { list in
            list.add()
            return false
        }
        draftName = ""
        focus = .field
    }

    private func beginRename(_ index: Int) {
        guard model.list.items.indices.contains(index) else { return }
        model.list.beginRenaming(at: index)
        draftName = model.list.items[index]
        focus = .field
        DispatchQueue.main.async {
            NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
        }
    }

    private func commitRename() {
        guard model.list.editing != nil else { return }
        let name = draftName
        model.editList { $0.commitEditing(name) }
        focus = .list
    }

    private func cancelRename() {
        model.editList { list in
            list.cancelEditing()
            return false
        }
        focus = .list
    }
}

/// The 6-dot drag grip (2 × 3 dots, muted).
private struct GripIcon: View {
    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 2) {
                    Circle().frame(width: 2.5, height: 2.5)
                    Circle().frame(width: 2.5, height: 2.5)
                }
            }
        }
        .foregroundStyle(Tokens.Palette.iconMuted)
        .frame(width: 10, height: 14)
        .accessibilityHidden(true)
    }
}

/// Drop on a row: before it when the pointer is in its upper half, after it otherwise (2 pt accent line).
private struct LanguageDropDelegate: DropDelegate {
    let index: Int
    let rowHeight: CGFloat
    let count: Int
    @Binding var source: Int?
    @Binding var target: Int?
    let perform: (Int, Int) -> Void

    private func destination(_ info: DropInfo) -> Int {
        info.location.y < rowHeight / 2 ? index : index + 1
    }

    func dropEntered(info: DropInfo) { target = destination(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        target = destination(info)
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { if target == destination(info) { target = nil } }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            source = nil
            target = nil
        }
        guard let source else { return false }
        perform(source, destination(info))
        return true
    }
}
