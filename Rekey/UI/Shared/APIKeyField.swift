// STUB for the onboarding branch — replaced by the Settings branch's APIKeyField at merge
import SwiftUI

/// The API key field shared by Settings and Onboarding.
///
/// - `hint`: the saved key of the selected provider (shown as an editable mask in the real field).
/// - `placeholder`: the provider's `keyPlaceholder`.
/// - `newKey`: what the user typed; "" keeps the saved key.
/// - `onSubmit`: Return pressed.
struct APIKeyField: View {
    let hint: KeyHint
    let placeholder: String
    @Binding var newKey: String
    let onSubmit: () -> Void
    @FocusState private var focused: Bool

    init(hint: KeyHint, placeholder: String, newKey: Binding<String>, onSubmit: @escaping () -> Void = {}) {
        self.hint = hint
        self.placeholder = placeholder
        self._newKey = newKey
        self.onSubmit = onSubmit
    }

    var body: some View {
        SecureField(hint.hasKey ? "••••••••••••" + hint.last4 : placeholder, text: $newKey)
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .onSubmit(onSubmit)
            .onAppear { focused = true }
    }
}
