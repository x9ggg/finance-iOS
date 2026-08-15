import Foundation

enum AgentFollowUpFailureCategory: String, Sendable, Equatable {
    case network
    case contract
    case authentication
    case configuration
    case quota
    case unrecoverable
}

enum AgentFollowUpFailureReason: String, Sendable, Equatable {
    case networkUnavailable
    case requestTimedOut
    case authenticationRejected
    case invalidConfiguration
    case contractExhausted
    case quotaExhausted
    case tokenBudgetExhausted
    case unexpected
}

enum AgentFollowUpFailureRecovery: Sendable, Equatable {
    case retry
    case settings
    case none
}

/// Follow-up failures are classified once at the model boundary. Views receive
/// only a closed category/recovery contract and never inspect or display raw
/// provider text. Cancellation deliberately produces no user-visible failure.
struct AgentFollowUpFailure: Sendable, Equatable {
    let category: AgentFollowUpFailureCategory
    let reason: AgentFollowUpFailureReason
    let recovery: AgentFollowUpFailureRecovery

    static func classify(_ error: Error) -> AgentFollowUpFailure? {
        if error is CancellationError { return nil }
        if error is DecodingError {
            return AgentFollowUpFailure(
                category: .contract,
                reason: .contractExhausted,
                recovery: .retry
            )
        }
        guard let error = error as? LLMError else {
            return AgentFollowUpFailure(
                category: .unrecoverable,
                reason: .unexpected,
                recovery: .none
            )
        }
        switch error {
        case .cancelled:
            return nil
        case .http(let status, _):
            switch status {
            case 401, 403:
                return AgentFollowUpFailure(
                    category: .authentication,
                    reason: .authenticationRejected,
                    recovery: .settings
                )
            case 402:
                return AgentFollowUpFailure(
                    category: .quota,
                    reason: .quotaExhausted,
                    recovery: .settings
                )
            case 404:
                return AgentFollowUpFailure(
                    category: .configuration,
                    reason: .invalidConfiguration,
                    recovery: .settings
                )
            case 408:
                return AgentFollowUpFailure(
                    category: .network,
                    reason: .requestTimedOut,
                    recovery: .retry
                )
            case 429, 500...599:
                return AgentFollowUpFailure(
                    category: .network,
                    reason: .networkUnavailable,
                    recovery: .retry
                )
            default:
                return AgentFollowUpFailure(
                    category: .unrecoverable,
                    reason: .unexpected,
                    recovery: .none
                )
            }
        case .quotaExhausted:
            return AgentFollowUpFailure(
                category: .quota,
                reason: .quotaExhausted,
                recovery: .settings
            )
        case .badURL:
            return AgentFollowUpFailure(
                category: .configuration,
                reason: .invalidConfiguration,
                recovery: .settings
            )
        case .transport:
            return AgentFollowUpFailure(
                category: .network,
                reason: .networkUnavailable,
                recovery: .retry
            )
        case .trackingTokenBudgetInsufficient:
            return AgentFollowUpFailure(
                category: .unrecoverable,
                reason: .tokenBudgetExhausted,
                recovery: .none
            )
        }
    }
}

/// Memory-only follow-up turns; never calls PendingWriter.
actor AgentFollowUpSession {
    private let record: JSONValue
    private let sourceSnapshot: AnalysisSnapshot?
    private let sourceRunID: AnalysisRunID?
    private let snapshotIdentity: AnalysisSnapshotIdentity?
    private let settings: AgentCoreSettings
    private let client: any LLMStreamingClient
    private let cachedPrefix: [ChatMessage]

    private var historyFull: [(role: String, content: String, reasoning: String?)] = []
    private var turn = 0
    private(set) var followUpEvents: [FollowUpEvent] = []

    init(
        record: JSONValue,
        sourceSnapshot: AnalysisSnapshot?,
        settings: AgentCoreSettings,
        sourceRunID: AnalysisRunID?,
        client: any LLMStreamingClient
    ) {
        self.record = record
        self.sourceSnapshot = sourceSnapshot
        self.sourceRunID = sourceRunID
        self.snapshotIdentity = sourceSnapshot.map(AnalysisSnapshotIdentity.init)
        self.settings = settings
        self.client = client
        self.cachedPrefix = AgentFollowUpPrefix.build(record: record, snapshot: sourceSnapshot)
    }

    var frozenSnapshot: AnalysisSnapshot? { sourceSnapshot }
    var frozenSnapshotIdentity: AnalysisSnapshotIdentity? { snapshotIdentity }

    func send(
        userText: String,
        cancel: CancelToken,
        onReasoning: @escaping @Sendable (String) -> Void,
        onContent: @escaping @Sendable (String) -> Void
    ) async throws -> (reply: String, event: FollowUpEvent?) {
        let trimmed = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RunRelationshipError.emptyUserText }

        turn += 1
        let turnNumber = turn
        var history = cachedPrefix
        for message in historyFull {
            history.append(ChatMessage(role: message.role, content: message.content))
        }
        history.append(ChatMessage(role: "user", content: composedUserContent(trimmed)))

        if cancel.isCancelled {
            let event = try makeEvent(
                turnNumber: turnNumber,
                user: trimmed,
                content: "",
                reasoning: nil,
                usage: AIUsage(),
                cancelled: true
            )
            if let event { followUpEvents.append(event) }
            throw LLMError.cancelled
        }

        let reply: AIReply
        do {
            var provider = settings.provider
            provider.apiKey = ""
            reply = try await client.streamChat(
                messages: history,
                provider: provider,
                cancel: cancel,
                onReasoning: onReasoning,
                onContent: onContent
            )
        } catch LLMError.cancelled {
            let event = try makeEvent(
                turnNumber: turnNumber,
                user: trimmed,
                content: "",
                reasoning: nil,
                usage: AIUsage(),
                cancelled: true
            )
            if let event { followUpEvents.append(event) }
            throw LLMError.cancelled
        }

        historyFull.append((role: "user", content: trimmed, reasoning: nil))
        historyFull.append((
            role: "assistant",
            content: reply.content,
            reasoning: reply.reasoningContent
        ))
        let event = try makeEvent(
            turnNumber: turnNumber,
            user: trimmed,
            content: reply.content,
            reasoning: reply.reasoningContent.isEmpty ? nil : reply.reasoningContent,
            usage: reply.usage,
            cancelled: false
        )
        if let event { followUpEvents.append(event) }
        return (reply.content, event)
    }

    private func composedUserContent(_ userText: String) -> String {
        var parts: [String] = []
        if let snapshot = sourceSnapshot, let identity = snapshotIdentity {
            let table = KlineTableRenderer.renderKlineTable(snapshot.asKlineFrame())
            if !table.isEmpty {
                parts.append("## 源 Analysis Snapshot K线数据（固定；Follow-up Event 禁止刷新行情）")
                parts.append("")
                parts.append("snapshot_series: \(identity.seriesIdentityKey)")
                parts.append("k1_open_time_utc_ms: \(Int(identity.k1OpenTimeUTCMs))")
                parts.append("bars_fingerprint: \(identity.barsFingerprint)")
                parts.append("")
                parts.append(table)
                parts.append("")
                parts.append("---")
                parts.append("")
            }
        }
        if AgentFollowUpSemantics.isPeerComparison(userText) {
            parts.append("（程序注：本次分析未纳入板块横截面数据。）")
            parts.append("")
        }
        parts.append(userText)
        return parts.joined(separator: "\n")
    }

    private func makeEvent(
        turnNumber: Int,
        user: String,
        content: String,
        reasoning: String?,
        usage: AIUsage,
        cancelled: Bool
    ) throws -> FollowUpEvent? {
        guard let snapshot = sourceSnapshot, let runID = sourceRunID else { return nil }
        return try RunRelationshipService.makeFollowUpEventOnSourceSnapshot(
            sourceRunID: runID,
            sourceSnapshot: snapshot,
            turnNumber: turnNumber,
            userText: user,
            assistantText: content,
            reasoningText: reasoning,
            usage: usage,
            cancelled: cancelled
        )
    }
}
