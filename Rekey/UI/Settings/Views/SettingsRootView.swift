import SwiftUI

/// Which tab the window shows (pushed by `show(tab:)`).
@MainActor
final class SettingsWindowState: ObservableObject {
    @Published var tab: SettingsTab = .general
}

extension SettingsTab {
    /// Window title and tab label.
    var title: String {
        switch self {
        case .general: "General"
        case .actions: "Actions"
        case .translator: "Translator"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .actions: "keyboard"
        case .translator: "globe"
        }
    }
}

/// The whole window: toolbar (title row + tab buttons) over the selected tab. Spec 03 §3 "Chrome".
struct SettingsRootView: View {
    @ObservedObject var state: SettingsWindowState
    let general: GeneralSettingsModel
    let actions: ActionsSettingsModel
    let translator: TranslatorSettingsModel
    let hotkeyStatus: HotkeyStatusModel
    let makeTryModel: (Action) -> TryActionModel

    var body: some View {
        VStack(spacing: 0) {
            SettingsToolbar(tab: $state.tab)
            Group {
                switch state.tab {
                case .general:
                    GeneralTab(model: general)
                case .actions:
                    ActionsTab(model: actions, hotkeyStatus: hotkeyStatus, makeTryModel: makeTryModel)
                case .translator:
                    TranslatorTab(model: translator, hotkeyStatus: hotkeyStatus)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(state.tab.title)
        }
        .frame(minWidth: 680, minHeight: 500)
        .background(Tokens.Palette.bg)
        .font(Tokens.Fonts.base)
    }
}

/// Toolbar color, centered 13 pt title (30 pt row), centered 76 pt tab buttons, 1 px bottom border. The
/// background drags the window.
struct SettingsToolbar: View {
    @Binding var tab: SettingsTab

    var body: some View {
        VStack(spacing: 0) {
            Text(tab.title)
                .font(Tokens.Fonts.titlebar)
                .foregroundStyle(Tokens.Palette.text)
                .frame(height: 30)
                .allowsHitTesting(false)
            HStack(spacing: 2) {
                ForEach(SettingsTab.allCases, id: \.self) { item in
                    SettingsTabButton(tab: item, isSelected: item == tab) { tab = item }
                }
            }
            .padding(.top, 2)
            .padding(.bottom, 8)
            .focusable()
            .focusEffectDisabled()
            .onMoveCommand { direction in
                let all = SettingsTab.allCases
                guard let index = all.firstIndex(of: tab) else { return }
                switch direction {
                case .left: tab = all[(index + all.count - 1) % all.count]
                case .right: tab = all[(index + 1) % all.count]
                default: break
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isTabBar)
        }
        .frame(maxWidth: .infinity)
        .background(WindowDragArea())
        .background(Tokens.Palette.toolbar)
        .overlay(alignment: .bottom) { Rectangle().fill(Tokens.Palette.border).frame(height: 1) }
    }
}

private struct SettingsTabButton: View {
    let tab: SettingsTab
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: tab.symbolName)
                    .font(.system(size: 18))
                    .frame(height: 22)
                Text(tab.title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
            }
            .foregroundStyle(isSelected ? Tokens.Palette.link : Tokens.Palette.text2)
            .frame(width: 76, height: 46)
            .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Tokens.Palette.pressed : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}
