import Foundation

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
