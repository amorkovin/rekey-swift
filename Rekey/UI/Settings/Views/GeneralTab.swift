import SwiftUI

/// Settings › General. Spec 03 §3.1: groups "AI model", "Behavior", "Permissions" in a centered column
/// (max width 720, padding 16/64/20, 14 pt between groups).
struct GeneralTab: View {
    @ObservedObject var model: GeneralSettingsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                aiModelGroup
                behaviorGroup
                permissionsGroup
            }
            .frame(maxWidth: 720)
            .padding(.top, 16)
            .padding(.horizontal, 64)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: AI model

    private var aiModelGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsSectionLabel("AI model")
            SettingsBox {
                SettingsRow("Provider") {
                    Picker("Provider", selection: Binding(get: { model.provider }, set: { model.selectProvider($0) })) {
                        ForEach(ProviderID.allCases) { provider in
                            Text(provider.displayName).tag(provider)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                    .frame(maxWidth: 240, alignment: .trailing)
                }
                SettingsRowSeparator()
                SettingsRow("API key") {
                    HStack(spacing: 10) {
                        SettingsStatusLabel(text: model.keyState.text, tone: .init(model.keyState.tone))
                            .accessibilityAddTraits(.updatesFrequently)
                        APIKeyField(
                            hint: model.hint,
                            placeholder: model.provider.info.keyPlaceholder,
                            newKey: $model.newKey,
                            onSubmit: { model.commitKey() },
                            onEndEditing: { model.commitKey() }
                        )
                        .frame(width: 220)
                    }
                }
                SettingsRowSeparator()
                SettingsRow("Model") {
                    ModelComboBox(
                        text: $model.modelText,
                        placeholder: model.provider.defaultModel,
                        suggestions: model.modelSuggestions,
                        owner: model.provider,
                        onCommit: { model.commitModel($0) }
                    )
                    .frame(width: 220)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 0) {
                    Text("The key is stored in your Keychain. ")
                    Link(model.keyLinkTitle, destination: model.provider.info.keyURL)
                        .foregroundStyle(Tokens.Palette.link)
                }
                Text(model.modelHint)
            }
            .font(Tokens.Fonts.small)
            .foregroundStyle(Tokens.Palette.text3)
            .padding(.leading, 4)
            .padding(.top, 2)
        }
    }

    // MARK: Behavior

    private var behaviorGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsSectionLabel("Behavior")
            SettingsBox {
                SettingsRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Open Rekey at login")
                        if model.launchAtLogin == .requiresApproval {
                            Text("Allow Rekey in System Settings › General › Login Items")
                                .font(Tokens.Fonts.small)
                                .foregroundStyle(Tokens.Palette.warn)
                        }
                    }
                } control: {
                    HStack(spacing: 10) {
                        if model.launchAtLogin == .requiresApproval {
                            Button("Open Settings") { model.openLoginItemsSettings() }
                                .controlSize(.small)
                        }
                        settingsSwitch("Open Rekey at login", isOn: Binding(get: { model.launchAtLogin.isOn }, set: { model.setLaunchAtLogin($0) }))
                    }
                }
                SettingsRowSeparator()
                SettingsRow("Show progress next to the cursor") {
                    settingsSwitch("Show progress next to the cursor", isOn: Binding(get: { model.showIndicator }, set: { model.setShowIndicator($0) }))
                }
                SettingsRowSeparator()
                SettingsRow("Restore clipboard after replacing text") {
                    settingsSwitch("Restore clipboard after replacing text", isOn: Binding(get: { model.restoreClipboard }, set: { model.setRestoreClipboard($0) }))
                }
                SettingsRowSeparator()
                SettingsRow("Play a sound when done") {
                    settingsSwitch("Play a sound when done", isOn: Binding(get: { model.playSound }, set: { model.setPlaySound($0) }))
                }
            }
        }
    }

    private func settingsSwitch(_ label: String, isOn: Binding<Bool>) -> some View {
        Toggle(label, isOn: isOn)
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
    }

    // MARK: Permissions

    private var permissionsGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsSectionLabel("Permissions")
            SettingsBox {
                SettingsRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Accessibility")
                        Text("Needed to read and replace selected text")
                            .font(Tokens.Fonts.small)
                            .foregroundStyle(Tokens.Palette.text3)
                    }
                } control: {
                    HStack(spacing: 10) {
                        SettingsStatusLabel(
                            text: model.accessibilityTrusted ? "Allowed" : "Not allowed",
                            tone: model.accessibilityTrusted ? .ok : .warn
                        )
                        if !model.accessibilityTrusted {
                            Button("Open Settings") { model.openAccessibility() }
                        }
                    }
                }
            }
        }
    }
}
