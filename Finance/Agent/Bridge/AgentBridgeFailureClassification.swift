import Foundation

// Single owner of failure classification in the Bridge. Raw errors and
// diagnostic messages are classified once here, and the complete mapping
// onto the analysis, follow-up and outbound failure vocabularies lives in
// this file and nowhere else. The intermediate classification below is
// Bridge-internal plumbing: the quality-pipeline outcome still carries it
// for the repository boundary, but consumers of the taxonomies never
// handle it — a copy-code or recovery-semantics change touches only this
// file (Views translate the typed reasons/causes they receive).

/// Raw failures classified at the Bridge boundary. Diagnostics are retained
/// for traces only; recovery semantics come from the classifier's typed
/// dispositions below.
enum AgentBridgeFailureClassification: Sendable, Equatable {
    case cancelled
    case contract(diagnostic: String)
    case http(status: Int, diagnostic: String)
    case quota(diagnostic: String)
    case badURL(diagnostic: String)
    case transport(diagnostic: String)
    case timeout(diagnostic: String)
    case tokenBudget(diagnostic: String)
    case allSources(diagnostic: String)
    case unexpected(diagnostic: String)

    var diagnostic: String {
        switch self {
        case .cancelled:
            return "cancelled"
        case .contract(let diagnostic), .http(_, let diagnostic), .quota(let diagnostic),
             .badURL(let diagnostic), .transport(let diagnostic), .timeout(let diagnostic),
             .tokenBudget(let diagnostic), .allSources(let diagnostic),
             .unexpected(let diagnostic):
            return diagnostic
        }
    }
}

/// Typed provenance used by the two presentation adapters. Model contract and
/// HTTP failures are deliberately distinct from Repository decode and HTTP
/// failures even when they share the same transport representation.
enum AgentBridgeFailureCause: Sendable, Equatable {
    case modelContractOutput
    case repositoryDecode
    case modelHTTP(status: Int)
    case repositoryHTTP(status: Int)
    case providerTransport
    case providerFailure
    case repositoryLoad
    case repositoryAllSources

}

extension AgentBridgeFailureClassification {
    /// Narrows to the sealed twin — the mirror of `generalized`. Cancellation
    /// has no sealed representation; callers answer it before delegating.
    var sealed: AgentBridgeSealedFailureClassification? {
        switch self {
        case .cancelled:
            return nil
        case .contract(let diagnostic):
            return .contract(diagnostic: diagnostic)
        case .http(let status, let diagnostic):
            return .http(status: status, diagnostic: diagnostic)
        case .quota(let diagnostic):
            return .quota(diagnostic: diagnostic)
        case .badURL(let diagnostic):
            return .badURL(diagnostic: diagnostic)
        case .transport(let diagnostic):
            return .transport(diagnostic: diagnostic)
        case .timeout(let diagnostic):
            return .timeout(diagnostic: diagnostic)
        case .tokenBudget(let diagnostic):
            return .tokenBudget(diagnostic: diagnostic)
        case .allSources(let diagnostic):
            return .allSources(diagnostic: diagnostic)
        case .unexpected(let diagnostic):
            return .unexpected(diagnostic: diagnostic)
        }
    }

    var modelCause: AgentBridgeFailureCause? {
        switch self {
        case .contract:
            return .modelContractOutput
        case .http(let status, _):
            return .modelHTTP(status: status)
        case .transport, .timeout:
            return .providerTransport
        case .unexpected:
            return .providerFailure
        case .allSources:
            return .providerFailure
        case .cancelled, .quota, .badURL, .tokenBudget:
            return nil
        }
    }

    var repositoryCause: AgentBridgeFailureCause? {
        switch self {
        case .contract:
            return .repositoryDecode
        case .http(let status, _):
            return .repositoryHTTP(status: status)
        case .transport, .timeout:
            return .providerTransport
        case .allSources:
            return .repositoryAllSources
        case .unexpected:
            return .repositoryLoad
        case .cancelled, .quota, .badURL, .tokenBudget:
            return nil
        }
    }

    /// Model-boundary default retained for callers that only have a raw
    /// classification. Repository adapters use `repositoryCause` explicitly.
    var cause: AgentBridgeFailureCause? { modelCause }
}

enum AgentBridgeNetworkFailureReason: Sendable, Equatable {
    case unavailable
    case timedOut
}

/// Canonical recovery disposition shared by base analysis and follow-up.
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

/// Classification of a diagnostic message from a boundary whose terminal
/// state is already typed as failed. Raw text can never evidence
/// cancellation — only typed errors can — so no cancelled case exists and a
/// sealed failure cannot be re-interpreted as a cancellation by its message.
enum AgentBridgeSealedFailureClassification: Sendable, Equatable {
    case contract(diagnostic: String)
    case http(status: Int, diagnostic: String)
    case quota(diagnostic: String)
    case badURL(diagnostic: String)
    case transport(diagnostic: String)
    case timeout(diagnostic: String)
    case tokenBudget(diagnostic: String)
    case allSources(diagnostic: String)
    case unexpected(diagnostic: String)

    var diagnostic: String {
        switch self {
        case .contract(let diagnostic), .http(_, let diagnostic), .quota(let diagnostic),
             .badURL(let diagnostic), .transport(let diagnostic), .timeout(let diagnostic),
             .tokenBudget(let diagnostic), .allSources(let diagnostic),
             .unexpected(let diagnostic):
            return diagnostic
        }
    }

    /// Widens to the full classification. Message text cannot carry a
    /// cancellation, so the widened value is never `.cancelled`.
    var generalized: AgentBridgeFailureClassification {
        switch self {
        case .contract(let diagnostic):
            return .contract(diagnostic: diagnostic)
        case .http(let status, let diagnostic):
            return .http(status: status, diagnostic: diagnostic)
        case .quota(let diagnostic):
            return .quota(diagnostic: diagnostic)
        case .badURL(let diagnostic):
            return .badURL(diagnostic: diagnostic)
        case .transport(let diagnostic):
            return .transport(diagnostic: diagnostic)
        case .timeout(let diagnostic):
            return .timeout(diagnostic: diagnostic)
        case .tokenBudget(let diagnostic):
            return .tokenBudget(diagnostic: diagnostic)
        case .allSources(let diagnostic):
            return .allSources(diagnostic: diagnostic)
        case .unexpected(let diagnostic):
            return .unexpected(diagnostic: diagnostic)
        }
    }
}

/// Recovery disposition of a boundary already typed as failed — the sealed
/// counterpart of `AgentBridgeFailureDisposition` without a cancelled case.
/// `disposition(for:)` delegates here for every non-cancelled
/// classification, so the HTTP status table has a single source.
enum AgentBridgeSealedFailureDisposition: Sendable, Equatable {
    case contract
    case authentication
    case configuration
    case network(AgentBridgeNetworkFailureReason)
    case quota
    case tokenBudget
    case unrecoverable

    /// Widens to the full disposition.
    var generalized: AgentBridgeFailureDisposition {
        switch self {
        case .contract:
            return .contract
        case .authentication:
            return .authentication
        case .configuration:
            return .configuration
        case .network(let reason):
            return .network(reason)
        case .quota:
            return .quota
        case .tokenBudget:
            return .tokenBudget
        case .unrecoverable:
            return .unrecoverable
        }
    }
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
        return classify(sealedMessage: error.localizedDescription).generalized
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
            // A Repository response is a decode/parse boundary unless it
            // carries an explicit HTTP status.
            let payload = message.hasPrefix("数据解析失败:")
                ? String(message.dropFirst("数据解析失败:".count)).trimmingCharacters(in: .whitespaces)
                : message
            if let status = httpStatus(in: payload) {
                return .http(status: status, diagnostic: error.localizedDescription)
            }
            return .contract(diagnostic: error.localizedDescription)
        case .allSourcesFailed:
            return .allSources(diagnostic: "all_sources_failed")
        }
    }

    /// Classifies the diagnostic message of a boundary already typed as
    /// failed. The sealed result cannot express cancellation; callers that
    /// hold a typed error use `classify(_:)` instead.
    static func classify(sealedMessage message: String) -> AgentBridgeSealedFailureClassification {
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

    /// Disposition of a sealed classification. The single source of the HTTP
    /// status table: `disposition(for:)` delegates here for every
    /// non-cancelled classification.
    static func sealedDisposition(
        for classification: AgentBridgeSealedFailureClassification
    ) -> AgentBridgeSealedFailureDisposition {
        switch classification {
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
        case .allSources, .unexpected:
            return .unrecoverable
        }
    }

    static func disposition(
        for classification: AgentBridgeFailureClassification
    ) -> AgentBridgeFailureDisposition {
        guard let sealed = classification.sealed else { return .cancelled }
        return sealedDisposition(for: sealed).generalized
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

    /// Whether a typed error is a cancellation. Orchestration consults this
    /// entry instead of handling the intermediate classification itself.
    static func isCancellation(_ error: Error) -> Bool {
        disposition(for: classify(error)) == .cancelled
    }

    /// The outbound-confirmation leg of the mapping: a raw load error is
    /// projected onto the payload's technical-failure vocabulary here so the
    /// payload builder never sees the intermediate classification.
    static func outboundTechnicalFailure(for error: Error) -> AgentOutboundPayloadTechnicalFailure {
        let classification = classify(error)
        if disposition(for: classification) == .cancelled {
            return .cancelled
        }
        switch classification {
        case .contract:
            return .decode
        case .http, .transport, .timeout:
            return .network
        case .allSources:
            return .allSources
        default:
            return .unknown
        }
    }
}

// MARK: - Failure taxonomy mapping
//
// The single mapping site: raw errors, diagnostic messages and the
// repository's carried classification are converted onto the two failure
// taxonomies here and nowhere else. Consumers construct failures through
// these entry points and never handle the intermediate classification.

extension AgentAnalysisFailure {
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

    /// Maps the diagnostic message of a model boundary already typed as
    /// failed (a `.stage1Failed` / `.stage2Failed` event or a failed terminal
    /// outcome). The message refines why the run failed — copy and recovery
    /// semantics; the cancel/fail verdict is decided by typed terminal state
    /// before this is consulted and is not expressible here.
    static func model(_ message: String, boundary: AgentAnalysisRetryBoundary) -> AgentAnalysisFailure {
        let classification = AgentBridgeFailureClassifier.classify(sealedMessage: message)
        let cause = classification.generalized.modelCause
        switch AgentBridgeFailureClassifier.sealedDisposition(for: classification) {
        case .authentication:
            return AgentAnalysisFailure(
                category: .authentication,
                reason: .authenticationRejected,
                recovery: .settings,
                diagnostic: classification.diagnostic,
                cause: cause
            )
        case .configuration:
            return configuration(
                reason: .invalidEndpoint,
                diagnostic: classification.diagnostic,
                cause: cause
            )
        case .network(let networkReason):
            return network(
                diagnostic: classification.diagnostic,
                boundary: boundary,
                reason: networkReason == .timedOut ? .requestTimedOut : .networkUnavailable,
                cause: cause
            )
        case .quota:
            return AgentAnalysisFailure(
                category: .quota,
                reason: .quotaExhausted,
                recovery: .settings,
                diagnostic: classification.diagnostic,
                cause: cause
            )
        case .contract:
            return contract(
                diagnostic: classification.diagnostic,
                boundary: boundary,
                cause: cause
            )
        case .tokenBudget:
            return AgentAnalysisFailure(
                category: .unrecoverable,
                reason: .tokenBudgetExhausted,
                recovery: .none,
                diagnostic: classification.diagnostic,
                cause: cause
            )
        case .unrecoverable:
            return AgentAnalysisFailure(
                category: .unrecoverable,
                reason: .unexpected,
                recovery: .none,
                diagnostic: classification.diagnostic,
                cause: cause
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

extension AgentFollowUpFailure {
    /// The follow-up leg of the mapping: a model-boundary error is converted
    /// onto the follow-up taxonomy here. Cancellation deliberately produces
    /// no user-visible failure.
    static func classify(_ error: Error) -> AgentFollowUpFailure? {
        let classification = AgentBridgeFailureClassifier.classify(error)
        switch AgentBridgeFailureClassifier.disposition(for: classification) {
        case .cancelled:
            return nil
        case .contract:
            return AgentFollowUpFailure(
                category: .contract,
                reason: .contractExhausted,
                recovery: .retry,
                cause: classification.modelCause
            )
        case .authentication:
            return AgentFollowUpFailure(
                category: .authentication,
                reason: .authenticationRejected,
                recovery: .settings,
                cause: classification.modelCause
            )
        case .configuration:
            return AgentFollowUpFailure(
                category: .configuration,
                reason: .invalidConfiguration,
                recovery: .settings,
                cause: classification.modelCause
            )
        case .network(let networkReason):
            return AgentFollowUpFailure(
                category: .network,
                reason: networkReason == .timedOut ? .requestTimedOut : .networkUnavailable,
                recovery: .retry,
                cause: classification.modelCause
            )
        case .quota:
            return AgentFollowUpFailure(
                category: .quota,
                reason: .quotaExhausted,
                recovery: .settings,
                cause: classification.modelCause
            )
        case .tokenBudget:
            return AgentFollowUpFailure(
                category: .unrecoverable,
                reason: .tokenBudgetExhausted,
                recovery: .none,
                cause: classification.modelCause
            )
        case .unrecoverable:
            return AgentFollowUpFailure(
                category: .unrecoverable,
                reason: .unexpected,
                recovery: .none,
                cause: classification.modelCause
            )
        }
    }
}
