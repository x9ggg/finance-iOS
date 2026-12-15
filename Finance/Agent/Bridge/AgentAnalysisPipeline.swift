import Foundation

enum AgentAnalysisSessionResult: Sendable {
    case failed(AgentAnalysisFailure)
    case finished(closedBarCount: Int, outcome: AnalysisOutcome)
}

enum AgentAnalysisPipeline {
    static func run(
        loaded: AgentSnapshotLoadResult,
        settings: AgentCoreSettings,
        cancel: CancelToken,
        callbacks: StreamCallbacks,
        makeClient: @MainActor @Sendable () -> any LLMStreamingClient,
        traceDirectory: URL? = nil
    ) async -> AgentAnalysisSessionResult {
        switch loaded {
        case .failed(let failure):
            return .failed(failure)
        case .eligible(let snapshot, let closedBarCount, _):
            let client = await makeClient()
            let orchestrator: TwoStageOrchestrator
            if let traceDirectory {
                orchestrator = TwoStageOrchestrator(client: client, traceDirectory: traceDirectory)
            } else {
                orchestrator = TwoStageOrchestrator(client: client)
            }
            let outcome = await orchestrator.submit(
                snapshot: snapshot,
                settings: settings,
                cancel: cancel,
                callbacks: callbacks
            )
            return .finished(closedBarCount: closedBarCount, outcome: outcome)
        }
    }
}
