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
        lock.lock()
        let shouldSupply = !suppliedStage1
        if shouldSupply { suppliedStage1 = true }
        lock.unlock()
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

/// The model boundary has two callers (base analysis and follow-up). Keep raw
/// provider errors classified in one Bridge seam so neither caller has to
/// infer HTTP/retry semantics from localized strings independently.
enum AgentBridgeFailureClassification: Sendable, Equatable {
    case cancelled
    case contract(diagnostic: String)
    case http(status: Int, diagnostic: String)
    case quota(diagnostic: String)
    case badURL(diagnostic: String)
    case transport(diagnostic: String)
    case timeout(diagnostic: String)
    case tokenBudget(diagnostic: String)
    case unexpected(diagnostic: String)

    var diagnostic: String {
        switch self {
        case .cancelled:
            return "请求已取消"
        case .contract(let diagnostic), .http(_, let diagnostic), .quota(let diagnostic),
             .badURL(let diagnostic), .transport(let diagnostic), .timeout(let diagnostic),
             .tokenBudget(let diagnostic),
             .unexpected(let diagnostic):
            return diagnostic
        }
    }
}

/// Safe, user-facing provenance for a bridge failure.  This deliberately
/// carries no provider response body or transport error text.
enum AgentBridgeFailureCause: Sendable, Equatable {
    case contractParse
    case httpRejected(status: Int)
    case providerTransport
    case providerFailure
    case repositoryLoad
}

extension AgentBridgeFailureClassification {
    /// The only failure detail presentation adapters may use. The diagnostic
    /// remains available to internal diagnostics, but is never suitable for
    /// user-facing copy. Unknown failures intentionally have their own cause;
    /// they must not be presented as a network failure.
    var cause: AgentBridgeFailureCause? {
        switch self {
        case .contract:
            return .contractParse
        case .http(let status, _):
            return .httpRejected(status: status)
        case .quota:
            return nil
        case .transport, .timeout:
            return .providerTransport
        case .unexpected:
            return .providerFailure
        case .cancelled, .badURL, .tokenBudget:
            return nil
        }
    }
}

enum AgentBridgeNetworkFailureReason: Sendable, Equatable {
    case unavailable
    case timedOut
}

/// Canonical recovery disposition shared by base analysis and follow-up.
/// The callers retain their own typed failure contracts, but HTTP/status
/// semantics are decided exactly once at this Bridge boundary.
enum AgentBridgeFailureDisposition: Sendable, Equatable {
    case cancelled
    case contract
    case authentication
    case configuration
    case network(AgentBridgeNetworkFailureReason)
    case quota
    case tokenBudget
    case unrecoverable
}

enum AgentBridgeFailureClassifier {
    static func classify(_ error: Error) -> AgentBridgeFailureClassification {
        if error is CancellationError { return .cancelled }
        if let source = error as? DataSourceError {
            return classify(dataSourceError: source)
        }
        if error is DecodingError {
            return .contract(diagnostic: error.localizedDescription)
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut:
                return .timeout(diagnostic: urlError.localizedDescription)
            case .cancelled:
                return .cancelled
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
                 .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed,
                 .resourceUnavailable, .secureConnectionFailed, .cannotLoadFromNetwork:
                return .transport(diagnostic: urlError.localizedDescription)
            default:
                break
            }
        }
        if let error = error as? LLMError {
            switch error {
            case .cancelled:
                return .cancelled
            case .http(let status, let body):
                if status == 402 || isQuotaExhaustedText(body) {
                    return .quota(diagnostic: error.errorDescription ?? body)
                }
                return .http(
                    status: status,
                    diagnostic: error.errorDescription ?? "HTTP \(status)"
                )
            case .quotaExhausted(let message):
                return .quota(diagnostic: error.errorDescription ?? message)
            case .badURL(let message):
                return .badURL(diagnostic: error.errorDescription ?? message)
            case .transport(let message):
                return .transport(diagnostic: error.errorDescription ?? message)
            case .trackingTokenBudgetInsufficient(let message):
                return .tokenBudget(diagnostic: error.errorDescription ?? message)
            }
        }
        return classify(message: error.localizedDescription)
    }

    static func classify(dataSourceError error: DataSourceError) -> AgentBridgeFailureClassification {
        switch error {
        case .unsupported:
            return .unexpected(diagnostic: error.localizedDescription)
        case .network(let underlying):
            let underlyingClassification = classify(underlying)
            switch underlyingClassification {
            case .cancelled:
                return .cancelled
            case .timeout:
                return underlyingClassification
            default:
                return .transport(diagnostic: error.localizedDescription)
            }
        case .timeout:
            return .timeout(diagnostic: error.localizedDescription)
        case .badResponse(let message):
            // DataSourceError already identifies this as a response parsing
            // boundary. Only an explicitly carried HTTP status is promoted to
            // HTTP semantics; all other bad responses remain contract parse
            // failures and are eligible for the approved contract retry.
            let payload = message.hasPrefix("数据解析失败:")
                ? String(message.dropFirst("数据解析失败:".count)).trimmingCharacters(in: .whitespaces)
                : message
            if let status = httpStatus(in: payload) {
                return .http(status: status, diagnostic: error.localizedDescription)
            }
            return .contract(diagnostic: error.localizedDescription)
        case .allSourcesFailed:
            // The aggregate currently carries only a joined localized string,
            // not typed child failures. Its providers may have failed for
            // parsing, HTTP, unsupported, or permanent reasons, so it is not
            // evidence for a network retry. Keep the detail internal and use
            // the conservative repository-failure path instead.
            return .unexpected(diagnostic: "数据源聚合失败")
        }
    }

    static func classify(message: String) -> AgentBridgeFailureClassification {
        if let status = httpStatus(in: message) {
            if status == 402 || isQuotaExhaustedText(message) {
                return .quota(diagnostic: message)
            }
            return .http(status: status, diagnostic: message)
        }
        if message.hasPrefix("无效的 base_url：") || message.hasPrefix("无效的 base_url:") {
            return .badURL(diagnostic: message)
        }
        if message == "API 额度耗尽，请充值或更换 API" || message.hasPrefix("额度耗尽：") {
            return .quota(diagnostic: message)
        }
        if message.hasPrefix("网络错误：") {
            return .transport(diagnostic: message)
        }
        if message == "正文中未找到 JSON 对象（以 { 开头）。"
            || message == "JSON 语法错误或被截断，修复后仍无法解析。"
            || message == "归一化后不是 JSON 对象。"
            || message.hasPrefix("缺少必填字段：")
            || message.hasPrefix("字段值/一致性错误：") {
            return .contract(diagnostic: message)
        }
        if message.hasPrefix("本次运行 token 预算不足") {
            return .tokenBudget(diagnostic: message)
        }
        return .unexpected(diagnostic: message)
    }

    static func disposition(
        for classification: AgentBridgeFailureClassification
    ) -> AgentBridgeFailureDisposition {
        switch classification {
        case .cancelled:
            return .cancelled
        case .contract:
            return .contract
        case .http(let status, _):
            switch status {
            case 401, 403:
                return .authentication
            case 404:
                return .configuration
            case 408:
                return .network(.timedOut)
            case 429, 500...599:
                return .network(.unavailable)
            default:
                return .unrecoverable
            }
        case .quota:
            return .quota
        case .badURL:
            return .configuration
        case .transport:
            return .network(.unavailable)
        case .timeout:
            return .network(.timedOut)
        case .tokenBudget:
            return .tokenBudget
        case .unexpected:
            return .unrecoverable
        }
    }

    private static func httpStatus(in message: String) -> Int? {
        let prefix = Array(message.utf8.prefix(5))
        guard prefix == Array("HTTP ".utf8) else { return nil }
        let digits = message.utf8.dropFirst(5).prefix { byte in
            byte >= 48 && byte <= 57
        }
        guard !digits.isEmpty else { return nil }
        return Int(String(decoding: digits, as: UTF8.self))
    }
}

/// Typed error state handed to Views. Raw provider/Core text is retained only
/// for diagnostics; UI recovery and copy never depend on substring guessing.
struct AgentAnalysisFailure: Sendable, Equatable {
    let category: AgentAnalysisFailureCategory
    let reason: AgentAnalysisFailureReason
    let recovery: AgentAnalysisFailureRecovery
    let diagnostic: String?
    let cause: AgentBridgeFailureCause?

    init(
        category: AgentAnalysisFailureCategory,
        reason: AgentAnalysisFailureReason,
        recovery: AgentAnalysisFailureRecovery,
        diagnostic: String? = nil,
        cause: AgentBridgeFailureCause? = nil
    ) {
        self.category = category
        self.reason = reason
        self.recovery = recovery
        self.diagnostic = diagnostic
        self.cause = cause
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
        return classifyRepositoryFetch(
            message: error.localizedDescription,
            classification: AgentBridgeFailureClassifier.classify(error)
        )
    }

    static func model(_ message: String, boundary: AgentAnalysisRetryBoundary) -> AgentAnalysisFailure {
        let classification = AgentBridgeFailureClassifier.classify(message: message)
        switch AgentBridgeFailureClassifier.disposition(for: classification) {
        case .cancelled:
            return AgentAnalysisFailure(
                category: .unrecoverable,
                reason: .unexpected,
                recovery: .none,
                diagnostic: message,
                cause: classification.cause
            )
        case .authentication:
            return AgentAnalysisFailure(
                category: .authentication,
                reason: .authenticationRejected,
                recovery: .settings,
                diagnostic: classification.diagnostic,
                cause: classification.cause
            )
        case .configuration:
            return configuration(
                reason: .invalidEndpoint,
                diagnostic: classification.diagnostic,
                cause: classification.cause
            )
        case .network(let networkReason):
            return network(
                diagnostic: classification.diagnostic,
                boundary: boundary,
                reason: networkReason == .timedOut ? .requestTimedOut : .networkUnavailable,
                cause: classification.cause
            )
        case .quota:
            return AgentAnalysisFailure(
                category: .quota,
                reason: .quotaExhausted,
                recovery: .settings,
                diagnostic: classification.diagnostic,
                cause: classification.cause
            )
        case .contract:
            return contract(
                diagnostic: classification.diagnostic,
                boundary: boundary,
                cause: classification.cause
            )
        case .tokenBudget:
            return AgentAnalysisFailure(
                category: .unrecoverable,
                reason: .tokenBudgetExhausted,
                recovery: .none,
                diagnostic: classification.diagnostic,
                cause: classification.cause
            )
        case .unrecoverable:
            return AgentAnalysisFailure(
                category: .unrecoverable,
                reason: .unexpected,
                recovery: .none,
                diagnostic: classification.diagnostic,
                cause: classification.cause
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
                cause: .repositoryLoad
            )
        case .timeout:
            return network(
                diagnostic: message,
                boundary: .dailyKline,
                reason: .requestTimedOut,
                cause: .repositoryLoad
            )
        case .contract:
            return contract(
                diagnostic: message,
                boundary: .dailyKline,
                cause: .contractParse
            )
        case .http(let status, _):
            switch AgentBridgeFailureClassifier.disposition(for: classification) {
            case .network(let networkReason):
                return network(
                    diagnostic: message,
                    boundary: .dailyKline,
                    reason: networkReason == .timedOut ? .requestTimedOut : .networkUnavailable,
                    cause: .httpRejected(status: status)
                )
            default:
                // Public repository HTTP responses are not model-service
                // configuration. A rejected response is terminal here;
                // notably HTTP 400 never receives a retry action.
                return unrecoverableRepositoryFailure(
                    diagnostic: message,
                    cause: .httpRejected(status: status)
                )
            }
        case .cancelled, .quota, .badURL, .tokenBudget, .unexpected:
            return unrecoverableRepositoryFailure(diagnostic: message)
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
        do {
            loaded = try await load()
        } catch is CancellationError {
            return await finishCancellation()
        } catch {
            return await abort(
                AgentAnalysisFailure.thrownLoadError(error),
                failing: .dailyKline
            )
        }
        if cancel.isCancelled {
            return await finishCancellation()
        }

        switch loaded {
        case .failed(let failure):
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
                let message = outcome.errorMessage ?? "分析失败"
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
