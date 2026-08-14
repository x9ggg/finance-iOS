import Foundation

enum AgentAnalysisPipelineStep: String, CaseIterable, Sendable, Equatable {
    case configuration
    case dailyKline
    case localFeatures
    case stage1
    case stage2
}

enum AgentAnalysisPipelineStepState: String, CaseIterable, Sendable, Equatable {
    case waiting
    case inProgress
    case completed
    case skipped
    case failed
}

enum AgentAnalysisPipelineStepDetail: Sendable, Equatable {
    case candleCount(Int)
    case partial
    case watchAndWait
    case skipped
    case failure(String)
}

struct AgentAnalysisPipelineStepStatus: Sendable, Equatable {
    var state: AgentAnalysisPipelineStepState
    var detail: AgentAnalysisPipelineStepDetail?
}

struct AgentAnalysisPipelineProgress: Sendable, Equatable {
    private(set) var statuses: [AgentAnalysisPipelineStep: AgentAnalysisPipelineStepStatus]
    private(set) var diagnostics: AgentKlineQualityDiagnostics

    static func fresh() -> AgentAnalysisPipelineProgress {
        var statuses: [AgentAnalysisPipelineStep: AgentAnalysisPipelineStepStatus] = [:]
        statuses.reserveCapacity(AgentAnalysisPipelineStep.allCases.count)
        for step in AgentAnalysisPipelineStep.allCases {
            statuses[step] = AgentAnalysisPipelineStepStatus(state: .waiting, detail: nil)
        }
        return AgentAnalysisPipelineProgress(statuses: statuses, diagnostics: .none)
    }

    mutating func setDiagnostics(_ diagnostics: AgentKlineQualityDiagnostics) {
        self.diagnostics = diagnostics
    }

    func status(for step: AgentAnalysisPipelineStep) -> AgentAnalysisPipelineStepStatus {
        statuses[step] ?? AgentAnalysisPipelineStepStatus(state: .waiting, detail: nil)
    }

    mutating func update(
        _ step: AgentAnalysisPipelineStep,
        state: AgentAnalysisPipelineStepState,
        detail: AgentAnalysisPipelineStepDetail? = nil
    ) {
        statuses[step] = AgentAnalysisPipelineStepStatus(state: state, detail: detail)
    }

    mutating func skipRemaining(after step: AgentAnalysisPipelineStep) {
        var passed = false
        for candidate in AgentAnalysisPipelineStep.allCases {
            if candidate == step {
                passed = true
                continue
            }
            if passed {
                statuses[candidate] = AgentAnalysisPipelineStepStatus(state: .skipped, detail: nil)
            }
        }
    }

    mutating func failInFlight(detail: AgentAnalysisPipelineStepDetail?) {
        for step in AgentAnalysisPipelineStep.allCases where status(for: step).state == .inProgress {
            update(step, state: .failed, detail: detail)
        }
    }
}

/// Owns the cancellable work that belongs to one analysis destination visit.
/// The page uses the same lifecycle edge that tests exercise on disappearance.
final class AgentAnalysisPageTaskLifecycle: @unchecked Sendable {
    typealias Operation = @MainActor @Sendable (CancelToken) async -> Void

    private let lock = NSLock()
    private var activeToken: CancelToken?
    private var activeTask: Task<Void, Never>?

    @discardableResult
    func start(operation: @escaping Operation) -> Task<Void, Never> {
        cancelActive()

        let token = CancelToken()
        lock.lock()
        activeToken = token
        lock.unlock()

        let task = Task { @MainActor in
            await operation(token)
        }

        lock.lock()
        let shouldKeepTask = activeToken === token
        if shouldKeepTask {
            activeTask = task
        }
        lock.unlock()

        if !shouldKeepTask {
            task.cancel()
        }
        return task
    }

    func cancel() {
        cancelActive()
    }

    func onDisappear() {
        cancelActive()
    }

    func accepts(_ token: CancelToken) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeToken === token && !token.isCancelled
    }

    private func cancelActive() {
        lock.lock()
        let token = activeToken
        let task = activeTask
        activeToken = nil
        activeTask = nil
        lock.unlock()

        token?.cancel()
        task?.cancel()
    }
}

struct AgentModelServiceReadiness: Sendable, Equatable {
    var baseURL: String
    var model: String
    var providerKind: ProviderKind
    var hasCredential: Bool

    init(
        settings: AgentCoreSettings,
        providerKind: ProviderKind,
        hasCredential: Bool
    ) {
        self.baseURL = settings.provider.baseURL
        self.model = settings.provider.model
        self.providerKind = providerKind
        self.hasCredential = hasCredential
    }

    func failureMessage() -> String? {
        if model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "请先配置模型"
        }
        switch AgentEndpointURL.validate(baseURL, provider: providerKind) {
        case .accepted:
            break
        case .emptyPending:
            return "请先填写 HTTPS 基址"
        case .rejected(let reason):
            return reason
        }
        if !hasCredential {
            return "请先输入 API Key"
        }
        return nil
    }
}

actor AgentAnalysisRunSession {
    private(set) var generation = 0
    private(set) var progress = AgentAnalysisPipelineProgress.fresh()
    private(set) var result: AgentAnalysisResult?

    func beginVisit() -> Int {
        generation += 1
        progress = .fresh()
        result = nil
        return generation
    }

    func invalidate() {
        generation += 1
    }

    @discardableResult
    func acceptProgress(_ next: AgentAnalysisPipelineProgress, generation: Int) -> Bool {
        guard generation == self.generation else { return false }
        progress = next
        return true
    }

    @discardableResult
    func acceptResult(_ next: AgentAnalysisResult, generation: Int) -> Bool {
        guard generation == self.generation else { return false }
        result = next
        return true
    }
}
