import Foundation

enum AgentAnalysisPipelineStep: String, CaseIterable, Sendable, Equatable {
    case configuration
    case dailyKline
    case localFeatures
    case stage1
    case stage2
}

/// The boundary that owns a recoverable failure.  Keeping this typed in the
/// Bridge prevents Views from guessing whether a retry needs Repository data
/// or an already accepted model artifact.
enum AgentAnalysisRetryBoundary: String, Sendable, Equatable {
    case configuration
    case dailyKline
    case stage1
    case stage2

    var step: AgentAnalysisPipelineStep {
        switch self {
        case .configuration: return .configuration
        case .dailyKline: return .dailyKline
        case .stage1: return .stage1
        case .stage2: return .stage2
        }
    }

    var isRetryable: Bool { self != .configuration }
}

/// Validated artifacts retained by a page while a model boundary is failing.
/// A retry can therefore begin at the failed boundary without asking the
/// Repository for another snapshot.
struct AgentAnalysisRetryArtifacts: Sendable, Equatable {
    var boundary: AgentAnalysisRetryBoundary
    var snapshot: AnalysisSnapshot?
    var closedBarCount: Int?
    var diagnostics: AgentKlineQualityDiagnostics
    var acceptedStage1: JSONValue?

    init(
        boundary: AgentAnalysisRetryBoundary,
        snapshot: AnalysisSnapshot? = nil,
        closedBarCount: Int? = nil,
        diagnostics: AgentKlineQualityDiagnostics = .none,
        acceptedStage1: JSONValue? = nil
    ) {
        self.boundary = boundary
        self.snapshot = snapshot
        self.closedBarCount = closedBarCount
        self.diagnostics = diagnostics
        self.acceptedStage1 = acceptedStage1
    }
}

/// Supplies the previously accepted Stage-One contract on a Stage-Two retry.
/// The normalizer and safety authority still run, but no Stage-One provider
/// request is made.  The wrapped client owns the actual failed boundary.
final class AgentStage2RetryClient: LLMStreamingClient, @unchecked Sendable {
    private let wrapped: any LLMStreamingClient
    private let stage1JSON: String
    private let lock = NSLock()
    private var suppliedStage1 = false

    init(wrapped: any LLMStreamingClient, stage1: JSONValue) {
        self.wrapped = wrapped
        self.stage1JSON = stage1.serialized()
    }

    func streamChat(
        messages: [ChatMessage],
        provider: ProviderSettings,
        cancel: CancelToken,
        onReasoning: @escaping @Sendable (String) -> Void,
        onContent: @escaping @Sendable (String) -> Void
    ) async throws -> AIReply {
        let shouldSupply = lock.withLock {
            guard !suppliedStage1 else { return false }
            suppliedStage1 = true
            return true
        }
        guard shouldSupply else {
            return try await wrapped.streamChat(
                messages: messages, provider: provider, cancel: cancel,
                onReasoning: onReasoning, onContent: onContent
            )
        }
        guard !cancel.isCancelled else { throw LLMError.cancelled }
        onContent(stage1JSON)
        return AIReply(content: stage1JSON, reasoningContent: "", usage: AIUsage())
    }
}

enum AgentAnalysisPipelineStepState: String, CaseIterable, Sendable, Equatable {
    case waiting
    case inProgress
    case completed
    case skipped
    case failed
}

enum AgentAnalysisFailureCategory: String, Sendable, Equatable {
    case network
    case contract
    case authentication
    case configuration
    case unavailableData
    case quota
    case unrecoverable
}

enum AgentAnalysisFailureReason: String, Sendable, Equatable {
    case missingModel
    case missingEndpoint
    case invalidEndpoint
    case missingCredential
    case networkUnavailable
    case requestTimedOut
    case authenticationRejected
    case contractExhausted
    case noUsableBars
    case unsupportedData
    case quotaExhausted
    case tokenBudgetExhausted
    case unexpected
}

enum AgentAnalysisFailureRecovery: Sendable, Equatable {
    case retry(AgentAnalysisRetryBoundary)
    case settings
    case none
}

/// Typed error state handed to Views. Raw provider/Core text is retained only
/// for diagnostics; UI recovery and copy never depend on substring guessing.
struct AgentAnalysisFailure: Sendable, Equatable {
    let category: AgentAnalysisFailureCategory
    let reason: AgentAnalysisFailureReason
    let recovery: AgentAnalysisFailureRecovery
    let diagnostic: String?
    let cause: AgentBridgeFailureCause?
    /// Repository cancellation is normalized before it reaches Views.
    let isCancellation: Bool

    init(
        category: AgentAnalysisFailureCategory,
        reason: AgentAnalysisFailureReason,
        recovery: AgentAnalysisFailureRecovery,
        diagnostic: String? = nil,
        cause: AgentBridgeFailureCause? = nil,
        isCancellation: Bool = false
    ) {
        self.category = category
        self.reason = reason
        self.recovery = recovery
        self.diagnostic = diagnostic
        self.cause = cause
        self.isCancellation = isCancellation
    }

    static func configuration(
        reason: AgentAnalysisFailureReason,
        diagnostic: String? = nil,
        cause: AgentBridgeFailureCause? = nil
    ) -> AgentAnalysisFailure {
        AgentAnalysisFailure(
            category: .configuration,
            reason: reason,
            recovery: .settings,
            diagnostic: diagnostic,
            cause: cause
        )
    }

    static var cancellation: AgentAnalysisFailure {
        AgentAnalysisFailure(
            category: .unrecoverable,
            reason: .unexpected,
            recovery: .none,
            diagnostic: nil,
            cause: nil,
            isCancellation: true
        )
    }

    static func repository(_ failure: RepositoryKlineBridgeFailure) -> AgentAnalysisFailure {
        switch failure {
        case .unsupported:
            return AgentAnalysisFailure(
                category: .unavailableData,
                reason: .unsupportedData,
                recovery: .none,
                diagnostic: failure.localizedDescription
            )
        case .noUsableBars:
            return AgentAnalysisFailure(
                category: .unavailableData,
                reason: .noUsableBars,
                recovery: .none,
                diagnostic: failure.localizedDescription
            )
        case .fetchFailed(let message, let facts):
            if facts.failureClassification.map({ AgentBridgeFailureClassifier.disposition(for: $0) }) == .cancelled {
                return .cancellation
            }
            return classifyRepositoryFetch(
                message: message,
                classification: facts.failureClassification
            )
        }
    }

    static func thrownLoadError(_ error: Error) -> AgentAnalysisFailure {
        if let source = error as? DataSourceError {
            if case .unsupported = source {
                return AgentAnalysisFailure(
                    category: .unavailableData,
                    reason: .unsupportedData,
                    recovery: .none,
                    diagnostic: source.localizedDescription
                )
            }
        }
        let classification = AgentBridgeFailureClassifier.classify(error)
        if AgentBridgeFailureClassifier.disposition(for: classification) == .cancelled {
            return .cancellation
        }
        return classifyRepositoryFetch(message: error.localizedDescription, classification: classification)
    }

    static func model(_ message: String, boundary: AgentAnalysisRetryBoundary) -> AgentAnalysisFailure {
        let classification = AgentBridgeFailureClassifier.classify(message: message)
        switch AgentBridgeFailureClassifier.disposition(for: classification) {
        case .cancelled:
            return .cancellation
        case .authentication:
            return AgentAnalysisFailure(
                category: .authentication,
                reason: .authenticationRejected,
                recovery: .settings,
                diagnostic: classification.diagnostic,
                cause: classification.modelCause
            )
        case .configuration:
            return configuration(
                reason: .invalidEndpoint,
                diagnostic: classification.diagnostic,
                cause: classification.modelCause
            )
        case .network(let networkReason):
            return network(
                diagnostic: classification.diagnostic,
                boundary: boundary,
                reason: networkReason == .timedOut ? .requestTimedOut : .networkUnavailable,
                cause: classification.modelCause
            )
        case .quota:
            return AgentAnalysisFailure(
                category: .quota,
                reason: .quotaExhausted,
                recovery: .settings,
                diagnostic: classification.diagnostic,
                cause: classification.modelCause
            )
        case .contract:
            return contract(
                diagnostic: classification.diagnostic,
                boundary: boundary,
                cause: classification.modelCause
            )
        case .tokenBudget:
            return AgentAnalysisFailure(
                category: .unrecoverable,
                reason: .tokenBudgetExhausted,
                recovery: .none,
                diagnostic: classification.diagnostic,
                cause: classification.modelCause
            )
        case .unrecoverable:
            return AgentAnalysisFailure(
                category: .unrecoverable,
                reason: .unexpected,
                recovery: .none,
                diagnostic: classification.diagnostic,
                cause: classification.modelCause
            )
        }
    }

    private static func classifyRepositoryFetch(
        message: String,
        classification: AgentBridgeFailureClassification?
    ) -> AgentAnalysisFailure {
        guard let classification else {
            return unrecoverableRepositoryFailure(diagnostic: message)
        }

        switch classification {
        case .transport:
            return network(
                diagnostic: message,
                boundary: .dailyKline,
                cause: classification.repositoryCause
            )
        case .timeout:
            return network(
                diagnostic: message,
                boundary: .dailyKline,
                reason: .requestTimedOut,
                cause: classification.repositoryCause
            )
        case .contract:
            return contract(
                diagnostic: message,
                boundary: .dailyKline,
                cause: classification.repositoryCause
            )
        case .http:
            switch AgentBridgeFailureClassifier.disposition(for: classification) {
            case .network(let networkReason):
                return network(
                    diagnostic: message,
                    boundary: .dailyKline,
                    reason: networkReason == .timedOut ? .requestTimedOut : .networkUnavailable,
                    cause: classification.repositoryCause
                )
            default:
                // Public repository HTTP responses are not model-service
                // configuration. A rejected response is terminal here;
                // notably HTTP 400 never receives a retry action.
                return unrecoverableRepositoryFailure(
                    diagnostic: message,
                    cause: classification.repositoryCause ?? .repositoryLoad
                )
            }
        case .allSources:
            return unrecoverableRepositoryFailure(
                diagnostic: message,
                cause: classification.repositoryCause ?? .repositoryAllSources
            )
        case .cancelled:
            return .cancellation
        case .quota, .badURL, .tokenBudget, .unexpected:
            return unrecoverableRepositoryFailure(
                diagnostic: message,
                cause: classification.repositoryCause ?? .repositoryLoad
            )
        }
    }

    private static func unrecoverableRepositoryFailure(
        diagnostic: String,
        cause: AgentBridgeFailureCause = .repositoryLoad
    ) -> AgentAnalysisFailure {
        AgentAnalysisFailure(
            category: .unrecoverable,
            reason: .unexpected,
            recovery: .none,
            diagnostic: diagnostic,
            cause: cause
        )
    }

    private static func network(
        diagnostic: String,
        boundary: AgentAnalysisRetryBoundary,
        reason: AgentAnalysisFailureReason = .networkUnavailable,
        cause: AgentBridgeFailureCause? = nil
    ) -> AgentAnalysisFailure {
        AgentAnalysisFailure(
            category: .network,
            reason: reason,
            recovery: .retry(boundary),
            diagnostic: diagnostic,
            cause: cause
        )
    }

    private static func contract(
        diagnostic: String,
        boundary: AgentAnalysisRetryBoundary,
        cause: AgentBridgeFailureCause? = nil
    ) -> AgentAnalysisFailure {
        AgentAnalysisFailure(
            category: .contract,
            reason: .contractExhausted,
            recovery: .retry(boundary),
            diagnostic: diagnostic,
            cause: cause
        )
    }
}

enum AgentAnalysisPipelineStepDetail: Sendable, Equatable {
    case candleCount(Int)
    case partial
    case watchAndWait
    case skipped
    case cancelled
    case failure(AgentAnalysisFailure)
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

    mutating func cancelInFlight() {
        for step in AgentAnalysisPipelineStep.allCases where status(for: step).state == .inProgress {
            update(step, state: .skipped, detail: .cancelled)
        }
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

    func failure() -> AgentAnalysisFailure? {
        if model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .configuration(reason: .missingModel)
        }
        switch AgentEndpointURL.validate(baseURL, provider: providerKind) {
        case .accepted:
            break
        case .emptyPending:
            return .configuration(reason: .missingEndpoint)
        case .rejected(let reason):
            return .configuration(reason: .invalidEndpoint, diagnostic: reason)
        }
        if !hasCredential {
            return .configuration(reason: .missingCredential)
        }
        return nil
    }
}

/// A configuration failure remains visible while settings are open. Once the
/// sheet is dismissed, a new run is eligible only when the saved settings now
/// pass the same readiness gate used by the runner.
enum AgentConfigurationRecovery {
    static func shouldStartNewAttempt(
        settings: AgentCoreSettings,
        providerKind: ProviderKind,
        hasCredential: Bool
    ) -> Bool {
        AgentModelServiceReadiness(
            settings: settings,
            providerKind: providerKind,
            hasCredential: hasCredential
        ).failure() == nil
    }
}

/// Single owner of the analysis page's visit discipline: generations, cancel
/// tokens and tasks for the base run and the follow-up stream. Beginning a
/// visit retires the previous one, and only the current visit's callbacks
<<<<<<< Updated upstream
/// are accepted. The observable page session mirrors accepted state on the
/// main actor and cancels visit tokens synchronously when it resets.
=======
/// are accepted. Ending the page rejects outstanding visits but keeps the
/// session able to begin new ones, because a page that reappears starts a
/// fresh visit on the same session. The observable page session mirrors
/// accepted state on the main actor and cancels visit tokens synchronously
/// when it resets.
>>>>>>> Stashed changes
actor AgentAnalysisRunSession {
    struct Visit: Sendable {
        let generation: Int
        let token: CancelToken
    }

<<<<<<< Updated upstream
    private var acceptingVisits = true
    private var baseGeneration = 0
    private var followUpGeneration = 0
    private var baseTask: Task<Void, Never>?
    private var baseToken: CancelToken?
    private var followUpTask: Task<Void, Never>?
    private var followUpToken: CancelToken?

    /// Begins a base visit and runs `operation` for it on the main actor.
    /// Returns nil once the page has ended: a discarded session accepts no
    /// further visits.
    func beginBaseVisit(
        operation: @escaping @MainActor @Sendable (Visit) async -> Void
    ) -> (visit: Visit, task: Task<Void, Never>)? {
        guard acceptingVisits else { return nil }
        retireBase()
        baseGeneration += 1
        let token = CancelToken()
        baseToken = token
        let visit = Visit(generation: baseGeneration, token: token)
        let task = Task { @MainActor in await operation(visit) }
        baseTask = task
        return (visit, task)
    }

    func beginFollowUpVisit(
        operation: @escaping @MainActor @Sendable (Visit) async -> Void
    ) -> Visit? {
        guard acceptingVisits else { return nil }
        retireFollowUp()
        followUpGeneration += 1
        let token = CancelToken()
        followUpToken = token
        let visit = Visit(generation: followUpGeneration, token: token)
        let task = Task { @MainActor in await operation(visit) }
        followUpTask = task
        return visit
    }

    func isCurrentBase(_ visit: Visit) -> Bool {
        visit.generation == baseGeneration && !visit.token.isCancelled
    }

    func isCurrentFollowUp(_ visit: Visit) -> Bool {
        visit.generation == followUpGeneration && !visit.token.isCancelled
    }

    /// Ends the page: rejects every outstanding visit and cancels in-flight
    /// work so late callbacks cannot land in a discarded session.
    func endPage() {
        acceptingVisits = false
        baseGeneration += 1
        followUpGeneration += 1
        retireBase()
        retireFollowUp()
=======
    /// One independently-numbered visit stream (base analysis, follow-ups).
    private struct Slot {
        var generation = 0
        var task: Task<Void, Never>?
        var token: CancelToken?

        mutating func begin(
            operation: @escaping @MainActor @Sendable (Visit) async -> Void
        ) -> (visit: Visit, task: Task<Void, Never>) {
            retire()
            generation += 1
            let token = CancelToken()
            self.token = token
            let visit = Visit(generation: generation, token: token)
            let task = Task { @MainActor in await operation(visit) }
            self.task = task
            return (visit, task)
        }

        mutating func retire() {
            token?.cancel()
            token = nil
            task?.cancel()
            task = nil
        }

        /// Invalidates the current visit without cancelling a successor that
        /// a later `begin` has already installed.
        mutating func reject() {
            generation += 1
            retire()
        }

        func isCurrent(_ visit: Visit) -> Bool {
            visit.generation == generation && !visit.token.isCancelled
        }
    }

    private var base = Slot()
    private var followUp = Slot()

    /// Begins a base visit and runs `operation` for it on the main actor.
    func beginBaseVisit(
        operation: @escaping @MainActor @Sendable (Visit) async -> Void
    ) -> (visit: Visit, task: Task<Void, Never>) {
        base.begin(operation: operation)
    }

    func beginFollowUpVisit(
        operation: @escaping @MainActor @Sendable (Visit) async -> Void
    ) -> (visit: Visit, task: Task<Void, Never>) {
        followUp.begin(operation: operation)
    }

    func isCurrentBase(_ visit: Visit) -> Bool {
        base.isCurrent(visit)
    }

    func isCurrentFollowUp(_ visit: Visit) -> Bool {
        followUp.isCurrent(visit)
    }

    /// Ends the current page appearance: rejects every outstanding visit and
    /// cancels in-flight work so late callbacks cannot land; a reappearing
    /// page can still begin fresh visits.
    func endPage() {
        base.reject()
        followUp.reject()
>>>>>>> Stashed changes
    }

    /// Cancels the in-flight follow-up stream without touching the base run.
    func cancelFollowUpVisits() {
<<<<<<< Updated upstream
        followUpGeneration += 1
        retireFollowUp()
    }

    private func retireBase() {
        baseToken?.cancel()
        baseToken = nil
        baseTask?.cancel()
        baseTask = nil
    }

    private func retireFollowUp() {
        followUpToken?.cancel()
        followUpToken = nil
        followUpTask?.cancel()
        followUpTask = nil
=======
        followUp.reject()
>>>>>>> Stashed changes
    }
}

enum AgentAnalysisResult: Sendable {
    case failed(AgentAnalysisFailure)
    case cancelled
    case finished(closedBarCount: Int, outcome: AnalysisOutcome)
    case locallyCompleted(closedBarCount: Int, snapshot: AnalysisSnapshot)
}
