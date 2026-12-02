import Foundation

/// The "Try on sample text…" dialog. Spec 03 §3.2, spec 01 §3.9 (`settings:try-action`).
@MainActor
final class TryActionModel: ObservableObject {
    enum State: Equatable {
        case idle
        case running
        case success(String)
        case failure(String)
    }

    static let sampleText = "In light of the fact that the aforementioned deliverables have not yet been finalised, it would be advisable for us to reconsider the timeline."

    /// `Try “<action name or Untitled>”`.
    let title: String
    /// The action's current prompt (already including unsaved edits).
    let prompt: String
    @Published var sample = TryActionModel.sampleText
    @Published private(set) var state: State = .idle

    private let services: SettingsServices
    private var task: Task<Void, Never>?

    init(actionName: String, prompt: String, services: SettingsServices) {
        title = "Try “\(ActionsSettingsModel.displayName(actionName))”"
        self.prompt = prompt
        self.services = services
    }

    var isRunning: Bool { state == .running }

    /// Run / ⌘↩: every `%text%` → the sample, sent to the active provider and model. Ignored while running.
    func run() {
        guard !isRunning else { return }
        let filled = PromptTemplate.fill(prompt, text: sample)
        let general = services.settings.settings.general
        let provider = general.provider
        let model = general.activeModel
        let key = ((try? services.secrets.apiKey(for: provider)) ?? nil) ?? ""
        guard !key.isEmpty else {
            state = .failure(Self.noKeyMessage(provider))
            return
        }
        state = .running
        let llm = services.llm
        task = Task { [weak self] in
            let result: State
            do throws(LLMError) {
                result = .success(try await llm.complete(prompt: filled, provider: provider, model: model, apiKey: key))
            } catch .noAPIKey(let provider) {
                result = .failure(Self.noKeyMessage(provider))
            } catch {
                result = .failure(error.message)
            }
            self?.state = result
        }
    }

    /// Waits for the running request (tests).
    func waitForRun() async {
        await task?.value
    }

    /// `Add your <Provider> API key in General first.`
    static func noKeyMessage(_ provider: ProviderID) -> String {
        "Add your \(provider.shortName) API key in General first."
    }
}
