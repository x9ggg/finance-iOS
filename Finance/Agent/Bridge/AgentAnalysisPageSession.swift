import Foundation
import Observation
import os

/// One visit to the analysis page. The session owns the run orchestration for
/// the base analysis and its follow-ups: Views construct it with the data and
/// model-client closures, drive it through start / retry / sendFollowUp /
/// cancel, and render only its read-only state. Generation and cancellation
/// discipline lives solely in the run-session actor; stage-two raw JSON and
/// retained artifacts never cross the Bridge boundary.
@MainActor @Observable
final class AgentAnalysisPageSession {
    struct Dependencies: Sendable {
        // In the live wiring every closure reads the main-actor settings
        // store (load consults appSettings for the repository and
        // data-source kind), and every caller lives on the main-actor session.
        let load: @MainActor @Sendable () async throws -> AgentSnapshotLoadResult
        let makeClient: @MainActor @Sendable () -> any LLMStreamingClient
        let coreSettings: @MainActor @Sendable () -> AgentCoreSettings
        let providerKind: @MainActor @Sendable () -> ProviderKind
        let hasCredential: @MainActor @Sendable () -> Bool
        var followUpSessionFactory: AgentFollowUpSessionFactory = .live
        var traceDirectory: URL? = AgentCorePaths.recordsPendingDir

        /// Production wiring. Views hand over their environment objects so
        /// no View names the snapshot loader or the streaming-client factory.
        static func live(
            security: SecurityID,
            appSettings: AppSettings,
            agentSettings: AgentSettingsStore
        ) -> Dependencies {
            Dependencies(
                load: {
                    try await AgentSnapshotLoader.load(
                        security: security,
                        repository: appSettings.repository,
                        dataSourceKind: appSettings.dataSourceKind
                    )
                },
                makeClient: {
                    AgentStreamingClientFactory.make(
                        providerKind: agentSettings.providerKind,
                        security: security
                    )
                },
                coreSettings: { agentSettings.coreSettings() },
                providerKind: { agentSettings.providerKind },
                hasCredential: {
#if DEBUG
                    if AgentUITestFixtures.isEnabled { return true }
#endif
                    return agentSettings.credentialStatus.exists
                }
            )
        }
    }

    // MARK: Read-only state

    private(set) var progress: AgentAnalysisPipelineProgress = .fresh()
    private(set) var deterministicSummary: AgentDeterministicSummary?
    /// The conclusion of the current run — one call answers the decision.
    /// Nil while the run is in flight, failed, or cancelled. The stage-one
    /// diagnosis and program rewrites are sealed-run companions, not decision
    /// state, so they publish separately and stay visible on failed runs too.
    private(set) var conclusion: AgentAnalysisConclusion?
    private(set) var isAnalysisStreaming = false
    private(set) var diagnosis: AgentStage1DiagnosisModel?
    private(set) var rewrites: [AgentProgramRewrite] = []
    private(set) var basis: AgentBasisDisclosureModel?
    /// The retained outcome of the sealed run; it grounds follow-up prompts.
    private(set) var outcome: AnalysisOutcome?
    private(set) var followUpTurns: [AgentFollowUpTurn] = []
    private(set) var followUpStreaming = ""
    private(set) var isFollowUpStreaming = false
    private(set) var showsPeerNotice = false
    private(set) var askedSuggestions: Set<AgentFollowUpSuggestion> = []

    var activeFailure: AgentAnalysisFailure? {
        for step in AgentAnalysisPipelineStep.allCases.reversed() {
            if case .failure(let failure) = progress.status(for: step).detail {
                return failure
            }
        }
        return nil
    }

    var showsFollowUp: Bool {
        guard activeFailure == nil else { return false }
        // Follow-ups ground on a model-sealed decision: a badged reference
        // plan or a No-Plan. Local completion and in-flight runs stay closed.
        switch conclusion {
        case .referencePlan(_, showsBadge: true), .noPlan:
            return true
        case .referencePlan(_, false), .locallyCompleted, nil:
            return false
        }
    }

    var remainingSuggestions: [AgentFollowUpSuggestion] {
        AgentFollowUpSuggestion.allCases.filter { !askedSuggestions.contains($0) }
    }

    /// The quality diagnostics of the current run, projected so Views never
    /// walk into the pipeline progress structure.
    var diagnostics: AgentKlineQualityDiagnostics {
        progress.diagnostics
    }

    /// The security this session was constructed for; a page that changes
    /// security must construct a fresh session.
    let security: SecurityID
    private let dependencies: Dependencies
    private let runSession = AgentAnalysisRunSession()

    // Run-scoped state that never leaves the Bridge.
    private var currentBaseVisit: AgentAnalysisRunSession.Visit?
    private var currentFollowUpVisit: AgentAnalysisRunSession.Visit?
    private var retryArtifacts: AgentAnalysisRetryArtifacts?
    private var retainedSnapshot: AnalysisSnapshot?
    private var stage2RawResponse: String?
    private var followUpChat: AgentFollowUpSession?
    private var settingsRecovery = AgentSettingsRecoveryCoordinator()

    init(security: SecurityID, dependencies: Dependencies) {
        self.security = security
        self.dependencies = dependencies
    }

    // MARK: Actions

    func start() async {
        let retry = retryArtifacts
        // Cancel stragglers synchronously so a replaced visit cannot write
        // after the reset below; the actor then retires the old task.
        currentBaseVisit?.token.cancel()
        resetForNewVisit(retainingArtifacts: retry != nil)
        let begun = await runSession.beginBaseVisit(operation: { [weak self] visit in
            await self?.performAnalysis(visit: visit, retryArtifacts: retry)
        })
        currentBaseVisit = begun.visit
        await begun.task.value
    }

    func retry(at step: AgentAnalysisPipelineStep) async {
        let boundary: AgentAnalysisRetryBoundary
        switch step {
        case .configuration: return
        case .dailyKline, .localFeatures: boundary = .dailyKline
        case .stage1: boundary = .stage1
        case .stage2: boundary = .stage2
        }
        guard boundary.isRetryable else { return }
        retryArtifacts = AgentAnalysisRetryArtifacts(
            boundary: boundary,
            snapshot: retainedSnapshot,
            closedBarCount: retainedSnapshot?.closedBars.count,
            diagnostics: progress.diagnostics,
            acceptedStage1: outcome?.stage1
        )
        await start()
    }

    func retry(followUpTurn turnID: String) {
        guard !isFollowUpStreaming,
              let index = followUpTurns.firstIndex(where: { $0.id == turnID }) else { return }
        let turn = followUpTurns[index]
        guard turn.failure?.recovery == .retry else { return }
        followUpTurns[index].failure = nil
        followUpTurns[index].assistantText = ""
        dispatchFollowUp(turn.userText, isPeer: turn.isPeerComparison, existingTurnIndex: index)
    }

    func sendFollowUp(_ text: String, suggestion: AgentFollowUpSuggestion? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, showsFollowUp, !isFollowUpStreaming else { return }
        if let suggestion {
            askedSuggestions.insert(suggestion)
        }
        let isPeer = suggestion?.isPeerComparison == true
            || AgentFollowUpSemantics.isPeerComparison(trimmed)
        if isPeer { showsPeerNotice = true }
        dispatchFollowUp(trimmed, isPeer: isPeer, existingTurnIndex: nil)
    }

    /// Cancels in-flight work and rejects every late callback from the
    /// current visits. The page calls this when it leaves the screen.
    func cancel() {
        currentBaseVisit?.token.cancel()
        currentFollowUpVisit?.token.cancel()
        isFollowUpStreaming = false
        Task { await runSession.endPage() }
    }

    func beginSettingsRecovery(_ intent: AgentSettingsRecoveryIntent) {
        settingsRecovery.begin(intent)
    }

    /// Runs the pending recovery decision and returns the action taken so
    /// the View can reset its own presentation state to match.
    @discardableResult
    func finishSettingsRecovery() async -> AgentSettingsRecoveryAction {
        let action = settingsRecovery.dismiss(
            settings: dependencies.coreSettings(),
            providerKind: dependencies.providerKind(),
            hasCredential: dependencies.hasCredential()
        )
        switch action {
        case .none:
            // A failed repair still retires the old chat actor, but the sent
            // question, error and consumed suggestions remain visible.
            retireFollowUpChatPreservingTranscript()
        case .restartBaseAnalysis:
            await start()
        case .resumeFollowUp:
            // Follow-up recovery must not restart the base analysis. The next
            // question constructs a chat from repaired settings.
            retireFollowUpChatPreservingTranscript()
            makeFailedFollowUpsRetryableAfterSettingsRepair()
        }
        return action
    }

    // MARK: Base analysis

    private func resetForNewVisit(retainingArtifacts: Bool) {
        progress = .fresh()
        deterministicSummary = nil
        conclusion = nil
        isAnalysisStreaming = false
        diagnosis = nil
        rewrites = []
        stage2RawResponse = nil
        if !retainingArtifacts {
            retainedSnapshot = nil
            outcome = nil
        }
        basis = nil
        resetFollowUpState()
    }

    private func performAnalysis(
        visit: AgentAnalysisRunSession.Visit,
        retryArtifacts retry: AgentAnalysisRetryArtifacts?
    ) async {
        let result = await computeAnalysis(visit: visit, retry: retry)
        guard await runSession.isCurrentBase(visit) else { return }
        if visit.token.isCancelled || Task.isCancelled {
            applyCancellation()
            return
        }
        adopt(result)
        retryArtifacts = nil
    }

    /// Applies a sealed run: one conclusion-projection call answers the
    /// decision; the sealed companions (diagnosis, rewrites, basis, summary)
    /// publish alongside whatever the decision turned out to be.
    private func adopt(_ result: AgentAnalysisResult) {
        conclusion = AgentOutcomeProjection.conclusion(of: result)
        switch result {
        case .failed:
            break
        case .cancelled:
            applyCancellation()
        case .finished(_, let outcome):
            apply(outcome)
        case .locallyCompleted(_, let snapshot):
            retainedSnapshot = snapshot
            deterministicSummary = AgentDeterministicSummary.make(snapshot: snapshot)
        }
    }

    private func computeAnalysis(
        visit: AgentAnalysisRunSession.Visit,
        retry: AgentAnalysisRetryArtifacts?
    ) async -> AgentAnalysisResult {
        let settings = dependencies.coreSettings()
        let readiness = AgentModelServiceReadiness(
            settings: settings,
            providerKind: dependencies.providerKind(),
            hasCredential: dependencies.hasCredential()
        )
        let injected = dependencies
        let retryForClient = retry
        let makeClient: @MainActor @Sendable () -> any LLMStreamingClient = {
            let base = injected.makeClient()
            if retryForClient?.boundary == .stage2, let stage1 = retryForClient?.acceptedStage1 {
                return AgentStage2RetryClient(wrapped: base, stage1: stage1)
            }
            return base
        }
        let box = ProgressBox { [weak self] next in
            guard !visit.token.isCancelled else { return }
            Task { @MainActor [weak self] in
                await self?.adoptProgress(next, visit: visit)
            }
        }
        let callbacks = StreamCallbacks(
            onEvent: { [weak self] event in
                guard !visit.token.isCancelled else { return }
                Task { @MainActor [weak self] in
                    await self?.apply(event, visit: visit)
                }
            },
            onContentToken: { [weak self] stage, _ in
                // Stage-2 tokens are a JSON contract, not readable prose. They
                // drive the liveness flag only; the raw payload stays inside
                // the session and never reaches the transcript.
                guard stage == .stage2, !visit.token.isCancelled else { return }
                Task { @MainActor [weak self] in
                    guard let self, await self.runSession.isCurrentBase(visit) else { return }
                    self.isAnalysisStreaming = true
                }
            },
            onRoundRecorded: { [weak self] round in
                guard round.stage == .stage2, !visit.token.isCancelled else { return }
                Task { @MainActor [weak self] in
                    guard let self, await self.runSession.isCurrentBase(visit) else { return }
                    self.stage2RawResponse = round.rawResponse
                }
            }
        )

        func publish() async {
            await adoptProgress(box.snapshot(), visit: visit)
        }

        func finish(_ result: AgentAnalysisResult) async -> AgentAnalysisResult {
            await publish()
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
        if visit.token.isCancelled {
            return await finishCancellation()
        }
        if let failure = readiness.failure() {
            return await abort(failure, failing: .configuration)
        }
        box.mutate { $0.update(.configuration, state: .completed) }
        await publish()

        box.mutate { $0.update(.dailyKline, state: .inProgress) }
        await publish()
        if visit.token.isCancelled {
            return await finishCancellation()
        }

        let loaded: AgentSnapshotLoadResult
        if let retry,
           (retry.boundary == .stage1 || retry.boundary == .stage2),
           let snapshot = retry.snapshot {
            // A model-boundary retry starts from the validated local artifact;
            // the data source is intentionally not consulted again.
            loaded = .eligible(
                snapshot: snapshot,
                closedBarCount: retry.closedBarCount ?? snapshot.closedBars.count,
                diagnostics: retry.diagnostics
            )
        } else {
            do {
                loaded = try await injected.load()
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
        if visit.token.isCancelled {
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
            if visit.token.isCancelled {
                return await finishCancellation()
            }
            _ = snapshot.asKlineFrame()
            if await runSession.isCurrentBase(visit) {
                // Capture the validated snapshot at the visit-safe
                // local-feature seam. Model-boundary retries can reuse it
                // without consulting the load closure again.
                retainedSnapshot = snapshot
                deterministicSummary = AgentDeterministicSummary.make(snapshot: snapshot)
            }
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

            let pipelineResult = await AgentAnalysisPipeline.run(
                loaded: loaded,
                settings: settings,
                cancel: visit.token,
                callbacks: wrapped,
                makeClient: makeClient,
                traceDirectory: injected.traceDirectory
            )
            return await finish(Self.seal(pipelineResult, box: box))
        }
    }

    private func adoptProgress(
        _ next: AgentAnalysisPipelineProgress,
        visit: AgentAnalysisRunSession.Visit
    ) async {
        guard await runSession.isCurrentBase(visit) else { return }
        progress = next
    }

    private func apply(_ event: OrchestratorEvent, visit: AgentAnalysisRunSession.Visit) async {
        guard await runSession.isCurrentBase(visit) else { return }
        switch event {
        case .stage2Started, .stage2Retry:
            isAnalysisStreaming = true
        case .cancelled:
            applyCancellation()
        case .stage1Failed, .stage2Failed, .insufficientData:
            isAnalysisStreaming = false
        default:
            break
        }
    }

    private func apply(_ outcome: AnalysisOutcome) {
        if outcome.terminalStatus == .cancelled {
            applyCancellation()
            return
        }
        self.outcome = outcome
        retainedSnapshot = outcome.snapshot
        if let snapshot = outcome.snapshot {
            deterministicSummary = AgentDeterministicSummary.make(snapshot: snapshot)
            basis = AgentBasisProjection.make(snapshot: snapshot, outcome: outcome)
        } else {
            basis = nil
        }
        isAnalysisStreaming = false
        diagnosis = AgentOutcomeProjection.diagnosis(from: outcome)
        rewrites = AgentOutcomeProjection.rewrites(stage2Raw: stage2RawResponse, outcome: outcome)
    }

    private func applyCancellation() {
        conclusion = nil
        isAnalysisStreaming = false
        retainedSnapshot = nil
        deterministicSummary = nil
        outcome = nil
        basis = nil
        resetFollowUpState()
    }

    // MARK: Follow-ups

    /// Callers (`sendFollowUp` / `retry(followUpTurn:)`) have already applied
    /// the composer guards; this only owns turn bookkeeping and dispatch.
    private func dispatchFollowUp(
        _ trimmed: String,
        isPeer: Bool,
        existingTurnIndex: Int?
    ) {
        currentFollowUpVisit?.token.cancel()
        followUpStreaming = ""
        isFollowUpStreaming = true
        let turnIndex: Int
        if let existingTurnIndex {
            turnIndex = existingTurnIndex
        } else {
            followUpTurns.append(
                AgentFollowUpTurn(
                    // A visit-local ordinal keeps VoiceOver/UI-test identifiers
                    // stable while preserving one turn identity for retry.
                    id: "turn-\(followUpTurns.count + 1)",
                    userText: trimmed,
                    assistantText: "",
                    isPeerComparison: isPeer
                )
            )
            turnIndex = followUpTurns.count - 1
        }
        let chat = existingOrNewFollowUpChat()
        Task { @MainActor [weak self] in
            guard let self else { return }
            let begun = await self.runSession.beginFollowUpVisit(operation: { [weak self] visit in
                await self?.performFollowUp(
                    chat: chat,
                    text: trimmed,
                    turnIndex: turnIndex,
                    visit: visit
                )
            })
            self.currentFollowUpVisit = begun.visit
        }
    }

    private func performFollowUp(
        chat: AgentFollowUpSession,
        text: String,
        turnIndex: Int,
        visit: AgentAnalysisRunSession.Visit
    ) async {
        do {
            let reply = try await chat.send(
                userText: text,
                cancel: visit.token,
                onReasoning: { _ in },
                onContent: { [weak self] chunk in
                    guard !visit.token.isCancelled else { return }
                    Task { @MainActor [weak self] in
                        guard let self, await self.runSession.isCurrentFollowUp(visit) else { return }
                        self.followUpStreaming += chunk
                    }
                }
            )
            guard await runSession.isCurrentFollowUp(visit) else { return }
            if followUpTurns.indices.contains(turnIndex) {
                followUpTurns[turnIndex].assistantText = reply.reply
                followUpTurns[turnIndex].failure = nil
            }
            followUpStreaming = ""
            isFollowUpStreaming = false
        } catch is CancellationError {
            guard await runSession.isCurrentFollowUp(visit) else { return }
            isFollowUpStreaming = false
        } catch LLMError.cancelled {
            guard await runSession.isCurrentFollowUp(visit) else { return }
            isFollowUpStreaming = false
        } catch {
            guard await runSession.isCurrentFollowUp(visit) else { return }
            if followUpTurns.indices.contains(turnIndex),
               let failure = AgentFollowUpFailure.classify(error) {
                followUpTurns[turnIndex].failure = failure
            }
            followUpStreaming = ""
            isFollowUpStreaming = false
        }
    }

    private func existingOrNewFollowUpChat() -> AgentFollowUpSession {
        if let followUpChat { return followUpChat }
        let settings = dependencies.coreSettings()
        let chat = dependencies.followUpSessionFactory.make(
            record: AgentFollowUpRecord.make(
                security: security,
                settings: settings,
                outcome: outcome
            ),
            sourceSnapshot: retainedSnapshot,
            settings: settings,
            sourceRunID: outcome?.runID,
            providerKind: dependencies.providerKind(),
            security: security
        )
        followUpChat = chat
        return chat
    }

    private func resetFollowUpState() {
        cancelFollowUpStream()
        askedSuggestions = []
        followUpTurns = []
        followUpStreaming = ""
        followUpChat = nil
        showsPeerNotice = false
        isFollowUpStreaming = false
    }

    private func retireFollowUpChatPreservingTranscript() {
        cancelFollowUpStream()
        followUpStreaming = ""
        followUpChat = nil
        isFollowUpStreaming = false
    }

    private func makeFailedFollowUpsRetryableAfterSettingsRepair() {
        followUpTurns = AgentFollowUpTranscriptRecovery.makeSettingsFailuresRetryable(followUpTurns)
    }

    private func cancelFollowUpStream() {
        currentFollowUpVisit?.token.cancel()
        isFollowUpStreaming = false
        Task { await runSession.cancelFollowUpVisits() }
    }

    // MARK: Orchestration plumbing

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
            if outcome.terminalStatus == .cancelled {
                box.mutate { $0.cancelInFlight() }
                return .cancelled
            }
            if outcome.terminalStatus == .failed {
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

    private final class ProgressBox: Sendable {
        private let state = OSAllocatedUnfairLock(initialState: AgentAnalysisPipelineProgress.fresh())
        private let onProgress: (@Sendable (AgentAnalysisPipelineProgress) -> Void)?

        init(onProgress: (@Sendable (AgentAnalysisPipelineProgress) -> Void)?) {
            self.onProgress = onProgress
        }

        func snapshot() -> AgentAnalysisPipelineProgress {
            state.withLock { $0 }
        }

        func mutate(_ body: @Sendable (inout AgentAnalysisPipelineProgress) -> Void) {
            let next = state.withLock { progress -> AgentAnalysisPipelineProgress in
                body(&progress)
                return progress
            }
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

// MARK: - Settings readiness (folded in from the retired run-state file)

/// Whether the saved model-service settings can start a run at all: a
/// non-empty model, a valid endpoint and a stored credential. Lives in this
/// file because its only callers are the session's run start and the
/// settings-recovery gate below.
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
