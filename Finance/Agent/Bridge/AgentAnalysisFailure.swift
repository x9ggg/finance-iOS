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
/// The classification mapping that produces these values lives entirely in
/// AgentBridgeFailureClassification.swift.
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
}
