import Foundation
import os

// Run-orchestration internals split from the retired run-state god file.
// The file name carries the largest resident; the rest travel with it
// because they exist only to serve the visit discipline — the retry
// boundary and its retained artifacts, the stage-two retry client, and
// the sealed analysis result.

/// The boundary that owns a recoverable failure.  Keeping this typed in the
/// Bridge prevents Views from guessing whether a retry needs Repository data
/// or an already accepted model artifact.
enum AgentAnalysisRetryBoundary: String, Sendable, Equatable {
    case configuration
    case dailyKline
    case stage1
    case stage2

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
final class AgentStage2RetryClient: LLMStreamingClient, Sendable {
    private let wrapped: any LLMStreamingClient
    private let stage1JSON: String
    private let suppliedStage1 = OSAllocatedUnfairLock(initialState: false)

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
        let shouldSupply = suppliedStage1.withLock { supplied -> Bool in
            guard !supplied else { return false }
            supplied = true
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

/// Single owner of the analysis page's visit discipline: generations, cancel
/// tokens and tasks for the base run and the follow-up stream. Beginning a
/// visit retires the previous one, and only the current visit's callbacks
/// are accepted. Ending the page rejects every outstanding visit and keeps
/// the session able to begin new ones. The observable page session mirrors
/// accepted state on the main actor and cancels visit tokens synchronously
/// when it resets.
actor AgentAnalysisRunSession {
    struct Visit: Sendable {
        let generation: Int
        let token: CancelToken
    }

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
    /// cancels in-flight work so late callbacks cannot land; the session
    /// stays able to begin fresh visits.
    func endPage() {
        base.reject()
        followUp.reject()
    }

    /// Cancels the in-flight follow-up stream without touching the base run.
    func cancelFollowUpVisits() {
        followUp.reject()
    }
}

enum AgentAnalysisResult: Sendable {
    case failed(AgentAnalysisFailure)
    case cancelled
    case finished(closedBarCount: Int, outcome: AnalysisOutcome)
    case locallyCompleted(closedBarCount: Int, snapshot: AnalysisSnapshot)
}
