import Combine
import Foundation

struct AgentAPIKeySheetIdentity: Identifiable, Hashable {
    let id: UUID

    init(id: UUID = UUID()) {
        self.id = id
    }
}

@MainActor
final class AgentAPIKeyDraftModel: ObservableObject {
    let id: UUID
    @Published var draft = "" {
        didSet {
            guard draft != oldValue else { return }
            forgetTestResult()
        }
    }
    @Published var isRevealed = false
    @Published var testPresentation: AgentConnectionTestPresentation = .idle
    @Published private(set) var isTesting = false

    private var testGeneration = 0

    init(id: UUID = UUID()) {
        self.id = id
    }

    var canSave: Bool {
        AgentAPIKeyDraft.canSave(draft, isTesting: isTesting)
    }

    var canTest: Bool {
        AgentAPIKeyDraft.canSave(draft, isTesting: isTesting)
    }

    func clearDraft() {
        draft = ""
    }

    func cancelTesting() {
        testGeneration += 1
        isTesting = false
        if testPresentation == .inProgress {
            testPresentation = .idle
        }
    }

    func testConnection(baseURL: String, provider: ProviderKind) async {
        guard !isTesting else { return }
        testGeneration += 1
        let generation = testGeneration

        switch AgentConnectionTestRequest.prepare(
            draft: draft,
            baseURL: baseURL,
            provider: provider
        ) {
        case .failure(let outcome):
            adopt(.finished(outcome), generation: generation)
        case .success(let prepared):
            adopt(.inProgress, generation: generation)
            let outcome = await AgentConnectionTester.perform(prepared)
            guard !Task.isCancelled else { return }
            let current = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            guard current == prepared.token else { return }
            adopt(.finished(outcome), generation: generation)
        }
    }

    private func forgetTestResult() {
        testGeneration += 1
        isTesting = false
        if testPresentation != .idle {
            testPresentation = .idle
        }
    }

    private func adopt(_ presentation: AgentConnectionTestPresentation, generation: Int) {
        guard generation == testGeneration else { return }
        testPresentation = presentation
        isTesting = presentation == .inProgress
    }
}
