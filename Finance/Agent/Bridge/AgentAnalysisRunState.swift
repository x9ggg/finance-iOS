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

enum AgentAnalysisResult: Sendable {
    case failed(AgentAnalysisFailure)
    case cancelled
    case finished(closedBarCount: Int, outcome: AnalysisOutcome)
    case locallyCompleted(closedBarCount: Int, snapshot: AnalysisSnapshot)
}

enum AgentAnalysisRunner {
    static func run(
        settings: AgentCoreSettings,
        cancel: CancelToken,
        callbacks: StreamCallbacks,
        load: () async throws -> AgentSnapshotLoadResult,
        makeClient: () -> any LLMStreamingClient,
        traceDirectory: URL? = AgentCorePaths.recordsPendingDir,
        readiness: AgentModelServiceReadiness? = nil,
        retainedArtifacts: AgentAnalysisRetryArtifacts? = nil,
        session: AgentAnalysisRunSession? = nil,
        generation: Int = 0,
        onProgress: (@Sendable (AgentAnalysisPipelineProgress) -> Void)? = nil,
        onLocalFeatures: (@Sendable (AnalysisSnapshot) -> Void)? = nil
    ) async -> AgentAnalysisResult {
        let box = ProgressBox(onProgress: onProgress)

        func publish() async {
            await session?.acceptProgress(box.snapshot(), generation: generation)
        }

        func finish(_ result: AgentAnalysisResult) async -> AgentAnalysisResult {
            await publish()
            await session?.acceptResult(result, generation: generation)
            return result
        }

        func abort(
            _ failure: AgentAnalysisFailure,
            failing step: AgentAnalysisPipelineStep
        ) async -> AgentAnalysisResult {
            box.mutate { progress in
                progress.update(step, state: .failed, detail: .failure(failure))
                progress.skipRemaining(after: step)
            }
            return await finish(.failed(failure))
        }

        func finishCancellation() async -> AgentAnalysisResult {
            box.mutate { $0.cancelInFlight() }
            return await finish(.cancelled)
        }

        box.mutate { $0.update(.configuration, state: .inProgress) }
        await publish()
        if cancel.isCancelled {
            return await finishCancellation()
        }
        let resolvedReadiness = readiness ?? AgentModelServiceReadiness(
            settings: settings,
            providerKind: .generic,
            hasCredential: true
        )
        if let failure = resolvedReadiness.failure() {
            return await abort(failure, failing: .configuration)
        }
        box.mutate { $0.update(.configuration, state: .completed) }
        await publish()

        box.mutate { $0.update(.dailyKline, state: .inProgress) }
        await publish()
        if cancel.isCancelled {
            return await finishCancellation()
        }

        let loaded: AgentSnapshotLoadResult
        if let retainedArtifacts,
           (retainedArtifacts.boundary == .stage1 || retainedArtifacts.boundary == .stage2),
           let snapshot = retainedArtifacts.snapshot {
            // A model-boundary retry starts from the validated local artifact;
            // the Repository is intentionally not consulted again.
            loaded = .eligible(
                snapshot: snapshot,
                closedBarCount: retainedArtifacts.closedBarCount ?? snapshot.closedBars.count,
                diagnostics: retainedArtifacts.diagnostics
            )
        } else {
            do {
                loaded = try await load()
            } catch is CancellationError {
                return await finishCancellation()
            } catch {
                let failure = AgentAnalysisFailure.thrownLoadError(error)
                if failure.isCancellation {
                    return await finishCancellation()
                }
                return await abort(failure, failing: .dailyKline)
            }
        }
        if cancel.isCancelled {
            return await finishCancellation()
        }

        switch loaded {
        case .failed(let failure):
            if failure.isCancellation {
                return await finishCancellation()
            }
            return await abort(failure, failing: .dailyKline)
        case .eligible(let snapshot, let closedBarCount, let diagnostics):
            box.mutate {
                $0.setDiagnostics(diagnostics)
                $0.update(.dailyKline, state: .completed, detail: .candleCount(closedBarCount))
            }
            await publish()

            box.mutate { $0.update(.localFeatures, state: .inProgress) }
            await publish()
            if cancel.isCancelled {
                return await finishCancellation()
            }
            _ = snapshot.asKlineFrame()
            onLocalFeatures?(snapshot)
            if closedBarCount < AgentKlineQualityDiagnostics.minimumModelClosedBarCount {
                box.mutate { progress in
                    progress.update(.localFeatures, state: .completed, detail: .partial)
                    progress.update(.stage1, state: .skipped)
                    progress.update(.stage2, state: .skipped)
                }
                return await finish(.locallyCompleted(closedBarCount: closedBarCount, snapshot: snapshot))
            }
            box.mutate { $0.update(.localFeatures, state: .completed) }
            await publish()

            let wrapped = StreamCallbacks(
                onEvent: { event in
                    box.apply(event)
                    callbacks.onEvent(event)
                },
                onReasoningToken: callbacks.onReasoningToken,
                onContentToken: callbacks.onContentToken,
                onRoundRecorded: callbacks.onRoundRecorded,
                onUsage: callbacks.onUsage
            )

            let result = await AgentAnalysisPipeline.run(
                loaded: loaded,
                settings: settings,
                cancel: cancel,
                callbacks: wrapped,
                makeClient: makeClient,
                traceDirectory: traceDirectory
            )
            return await finish(seal(result, box: box))
        }
    }

    private static func seal(
        _ result: AgentAnalysisSessionResult,
        box: ProgressBox
    ) -> AgentAnalysisResult {
        switch result {
        case .failed(let failure):
            if failure.isCancellation {
                box.mutate { $0.cancelInFlight() }
                return .cancelled
            }
            box.mutate { progress in
                progress.failInFlight(detail: .failure(failure))
                if progress.status(for: .stage1).state == .waiting {
                    progress.update(.stage1, state: .failed, detail: .failure(failure))
                    progress.update(.stage2, state: .skipped)
                } else if progress.status(for: .stage2).state == .waiting
                    || progress.status(for: .stage2).state == .inProgress {
                    progress.update(.stage2, state: .failed, detail: .failure(failure))
                }
            }
            return .failed(failure)
        case .finished(let closedBarCount, let outcome):
            if outcome.terminalStatus?.rawValue == "cancelled" {
                box.mutate { $0.cancelInFlight() }
                return .cancelled
            }
            if outcome.terminalStatus?.rawValue == "failed" {
                let message = outcome.errorMessage ?? "analysis_failed"
                let boundary: AgentAnalysisRetryBoundary = outcome.stage1 == nil ? .stage1 : .stage2
                let failure = AgentAnalysisFailure.model(message, boundary: boundary)
                box.mutate { progress in
                    if outcome.stage1 == nil {
                        progress.update(.stage1, state: .failed, detail: .failure(failure))
                        progress.update(.stage2, state: .skipped)
                    } else {
                        progress.update(.stage1, state: .completed)
                        progress.update(.stage2, state: .failed, detail: .failure(failure))
                    }
                }
                return .finished(closedBarCount: closedBarCount, outcome: outcome)
            }
            box.mutate { progress in
                if outcome.gateShortcircuited {
                    progress.update(.stage1, state: .completed, detail: .watchAndWait)
                    progress.update(.stage2, state: .skipped, detail: .skipped)
                } else {
                    progress.update(.stage1, state: .completed)
                    progress.update(.stage2, state: .completed)
                }
            }
            return .finished(closedBarCount: closedBarCount, outcome: outcome)
        }
    }

    private final class ProgressBox: @unchecked Sendable {
        private let lock = NSLock()
        private var progress = AgentAnalysisPipelineProgress.fresh()
        private let onProgress: (@Sendable (AgentAnalysisPipelineProgress) -> Void)?

        init(onProgress: (@Sendable (AgentAnalysisPipelineProgress) -> Void)?) {
            self.onProgress = onProgress
        }

        func snapshot() -> AgentAnalysisPipelineProgress {
            lock.lock(); defer { lock.unlock() }
            return progress
        }

        func mutate(_ body: (inout AgentAnalysisPipelineProgress) -> Void) {
            lock.lock()
            body(&progress)
            let next = progress
            lock.unlock()
            onProgress?(next)
        }

        func apply(_ event: OrchestratorEvent) {
            mutate { progress in
                switch event {
                case .stage1Started, .stage1Retry:
                    progress.update(.stage1, state: .inProgress)
                case .stage1Done:
                    progress.update(.stage1, state: .completed)
                case .stage1Failed(let message):
                    progress.update(
                        .stage1,
                        state: .failed,
                        detail: .failure(AgentAnalysisFailure.model(message, boundary: .stage1))
                    )
                    progress.update(.stage2, state: .skipped)
                case .stage2Started, .stage2Retry:
                    progress.update(.stage2, state: .inProgress)
                case .stage2Done:
                    if progress.status(for: .stage2).state != .skipped {
                        progress.update(.stage2, state: .completed)
                    }
                case .stage2Failed(let message):
                    progress.update(
                        .stage2,
                        state: .failed,
                        detail: .failure(AgentAnalysisFailure.model(message, boundary: .stage2))
                    )
                case .cancelled:
                    progress.cancelInFlight()
                case .insufficientData(let message):
                    progress.update(
                        .localFeatures,
                        state: .failed,
                        detail: .failure(AgentAnalysisFailure(
                            category: .unavailableData,
                            reason: .noUsableBars,
                            recovery: .none,
                            diagnostic: message
                        ))
                    )
                    progress.update(.stage1, state: .skipped)
                    progress.update(.stage2, state: .skipped)
                case .runCreated, .recordSaved:
                    break
                }
            }
        }
    }
}
