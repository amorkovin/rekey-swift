import AppKit
import SwiftUI

/// Settings › Actions: list on the left, editor of the selected action on the right. Spec 03 §3.2.
struct ActionsTab: View {
    @ObservedObject var model: ActionsSettingsModel
    @ObservedObject var hotkeyStatus: HotkeyStatusModel
    /// Builds the Try dialog's model for the selected action.
    let makeTryModel: (Action) -> TryActionModel

    @State private var pendingRemoval: Action?
    @State private var tryModel: TryActionModel?
    @FocusState private var focus: Field?

    private enum Field: Hashable { case list, name }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            actionList
                .frame(minWidth: 190, maxWidth: 236) // 236; narrower only near the minimum window width
                .layoutPriority(1)
            if let action = model.selectedAction {
                editor(action)
            } else {
                Spacer() // empty state: the right column is blank
            }
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .alert(
            pendingRemoval.map(ActionsSettingsModel.removeConfirmation(for:)) ?? "",
            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })
        ) {
            Button("Remove", role: .destructive) {
                if let action = pendingRemoval { model.remove(action.id) }
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        }
        .sheet(item: $tryModel) { tryModel in
            TrySheet(model: tryModel, onClose: { self.tryModel = nil })
        }
    }

    // MARK: List

    private var actionList: some View {
        VStack(spacing: 0) {
            Text("Actions")
                .font(Tokens.Fonts.sectionLabel)
                .foregroundStyle(Tokens.Palette.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 4)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.actions) { action in
                            ActionListRow(
                                action: action,
                                isSelected: action.id == model.selectedID,
                                showsFocus: focus == .list && action.id == model.selectedID,
                                failed: model.hasRegistrationFailure(action)
                            )
                            .id(action.id)
                            .onTapGesture {
                                model.select(action.id)
                                focus = .list
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.bottom, 4)
                }
                .onChange(of: model.selectedID) { _, id in
                    if let id { withAnimation(nil) { proxy.scrollTo(id) } }
                }
            }
            .frame(maxHeight: .infinity)
            SettingsListBar(
                addLabel: "Add action",
                removeLabel: "Remove action",
                canRemove: model.selectedAction != nil,
                onAdd: addAction,
                onRemove: { pendingRemoval = model.selectedAction }
            )
        }
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.box).fill(Tokens.Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.box).strokeBorder(Tokens.Palette.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.box))
        .focusable()
        .focusEffectDisabled()
        .focused($focus, equals: .list)
        .onMoveCommand { direction in
            switch direction {
            case .up: model.moveSelection(by: -1)
            case .down: model.moveSelection(by: 1)
            default: break
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions")
    }

    private func addAction() {
        model.add()
        focus = .name
        DispatchQueue.main.async {
            NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
        }
    }

    // MARK: Editor

    private func editor(_ action: Action) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsBox {
                SettingsRow("Name") {
                    TextField("Name", text: Binding(get: { action.name }, set: { model.setName($0) }))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 260)
                        .focused($focus, equals: .name)
                        .onSubmit { model.flush() }
                }
                SettingsRowSeparator()
                SettingsRow("Shortcut") {
                    ShortcutRecorder(
                        accelerator: action.shortcut,
                        label: "Shortcut",
                        width: 260,
                        isGlobal: true,
                        hasProblem: model.shortcutHasProblem,
                        hotkeyStatus: hotkeyStatus,
                        onChange: { model.setShortcut($0) }
                    )
                    .id(action.id) // a new recorder (not recording) per action
                }
                SettingsRowSeparator()
                SettingsRow("Result") {
                    Picker("Result", selection: Binding(get: { action.mode }, set: { model.setMode($0) })) {
                        Text("Replace selection").tag(ResultMode.replace)
                        Text("Copy to clipboard").tag(ResultMode.copy)
                        Text("Show in window").tag(ResultMode.window)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .frame(maxWidth: 360)
                }
                SettingsRowSeparator()
                SettingsRow("Enabled") {
                    Toggle("Enabled", isOn: Binding(get: { action.enabled }, set: { model.setEnabled($0) }))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                }
            }
            SettingsWarningLine(text: model.warning)
            promptBlock(action)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: focus) { old, _ in
            if old == .name { model.flush() }
        }
    }

    private func promptBlock(_ action: Action) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                Text("Prompt").font(.system(size: 13, weight: .semibold)).foregroundStyle(Tokens.Palette.text)
                Spacer()
                if ActionsSettingsModel.promptHasPlaceholder(action.prompt) {
                    Text("Selected text goes into ").foregroundStyle(Tokens.Palette.text3)
                    SettingsCodeChip("%text%")
                } else {
                    Text("Add ").foregroundStyle(Tokens.Palette.warn)
                    SettingsCodeChip("%text%")
                    Text(" — that’s where the selected text goes").foregroundStyle(Tokens.Palette.warn)
                }
            }
            .font(Tokens.Fonts.small)
            SettingsPromptEditor(
                text: Binding(get: { action.prompt }, set: { model.setPrompt($0) }),
                accessibilityLabel: "Prompt",
                onFocusChange: { focused in if !focused { model.flush() } }
            )
            .frame(minHeight: 120, maxHeight: .infinity)
            .id(action.id)
            HStack {
                Text(model.modelNote)
                    .font(Tokens.Fonts.small)
                    .foregroundStyle(Tokens.Palette.text3)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Try on sample text…") {
                    model.flush()
                    tryModel = makeTryModel(action)
                }
            }
        }
    }
}

/// One row of the action list: name (Untitled when empty) + key caps; accent fill when selected.
private struct ActionListRow: View {
    let action: Action
    let isSelected: Bool
    let showsFocus: Bool
    let failed: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(ActionsSettingsModel.displayName(action.name))
                .font(.system(size: 13, weight: action.enabled ? .medium : .regular))
                .foregroundStyle(nameColor)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            SettingsKeyCaps(accelerator: action.shortcut, small: true, onAccent: isSelected)
        }
        .padding(.horizontal, 8)
        .frame(height: 36)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? Tokens.Palette.accent : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Tokens.Palette.accent.opacity(0.45), lineWidth: 3)
                .opacity(showsFocus ? 1 : 0)
        )
        .contentShape(Rectangle())
        .help(failed && action.enabled ? ShortcutConflicts.rowFailureTooltip : action.enabled ? "" : "Disabled")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ActionsSettingsModel.displayName(action.name))
        .accessibilityValue(KeyCombo(accelerator: action.shortcut)?.spokenLabel ?? "")
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    private var nameColor: Color {
        if isSelected { return .white }
        return action.enabled ? Tokens.Palette.text : Tokens.Palette.text3
    }
}
