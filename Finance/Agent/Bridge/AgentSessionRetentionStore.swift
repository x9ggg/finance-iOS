import Foundation

struct AgentSessionConfigurationFingerprint: Equatable, Sendable {
    var providerKind: ProviderKind
    var model: String
    var baseURL: String
    var decisionStance: DecisionStance
    var enableNextBarPrediction: Bool
    var stage1InjectPatternBriefs: Bool
    var stage2LoadFullStrategyLibrary: Bool

    init(providerKind: ProviderKind, settings: AgentCoreSettings) {
        self.providerKind = providerKind
        self.model = settings.provider.model.trimmingCharacters(in: .whitespacesAndNewlines)
        self.baseURL = settings.provider.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.decisionStance = settings.general.decisionStance
        self.enableNextBarPrediction = settings.general.enableNextBarPrediction
        self.stage1InjectPatternBriefs = settings.prompt.stage1InjectPatternBriefs
        self.stage2LoadFullStrategyLibrary = settings.prompt.stage2LoadFullStrategyLibrary
    }
}

/// Retains recently sealed `AgentAnalysisPageSession` instances in memory so
/// popping back to inspect a chart and returning to the same stock restores the
/// finished diagnosis and follow-up transcript immediately without re-spending
/// model tokens. In-flight, cancelled, or failed visits are never retained.
@MainActor
final class AgentSessionRetentionStore {
    static let shared = AgentSessionRetentionStore()

    private struct Entry {
        var session: AgentAnalysisPageSession
        var fingerprint: AgentSessionConfigurationFingerprint
        var parkedAt: Date
    }

    private let maxRetainedCount: Int
    private var entries: [SecurityID: Entry] = [:]

    init(maxRetainedCount: Int = 16) {
        self.maxRetainedCount = max(1, maxRetainedCount)
    }

    func canRetain(_ session: AgentAnalysisPageSession) -> Bool {
        session.conclusion != nil
            && session.activeFailure == nil
            && !session.isAnalysisStreaming
            && !session.isFollowUpStreaming
    }

    func park(
        _ session: AgentAnalysisPageSession,
        providerKind: ProviderKind,
        settings: AgentCoreSettings,
        now: Date = Date()
    ) {
        guard canRetain(session) else {
            entries.removeValue(forKey: session.security)
            return
        }
        let fingerprint = AgentSessionConfigurationFingerprint(
            providerKind: providerKind,
            settings: settings
        )
        entries[session.security] = Entry(
            session: session,
            fingerprint: fingerprint,
            parkedAt: now
        )
        trimIfNeeded()
    }

    func retainedSession(
        for security: SecurityID,
        providerKind: ProviderKind,
        matching settings: AgentCoreSettings
    ) -> AgentAnalysisPageSession? {
        guard let entry = entries[security] else { return nil }
        let expected = AgentSessionConfigurationFingerprint(
            providerKind: providerKind,
            settings: settings
        )
        guard entry.fingerprint == expected, canRetain(entry.session) else {
            entries.removeValue(forKey: security)
            return nil
        }
        return entry.session
    }

    func evict(security: SecurityID) {
        entries.removeValue(forKey: security)
    }

    func clearAll() {
        entries.removeAll(keepingCapacity: false)
    }

    var retainedCount: Int {
        entries.count
    }

    private func trimIfNeeded() {
        guard entries.count > maxRetainedCount else { return }
        let overflow = entries.count - maxRetainedCount
        let oldestKeys = entries
            .sorted { $0.value.parkedAt < $1.value.parkedAt }
            .prefix(overflow)
            .map(\.key)
        for key in oldestKeys {
            entries.removeValue(forKey: key)
        }
    }
}
