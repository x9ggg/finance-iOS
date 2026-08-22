import Foundation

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
