import Foundation

enum AgentAnalysisSessionResult: Sendable {
    case ineligible(DataQualityNoPlanOutcome)
    case failed(String)
    case finished(closedBarCount: Int, outcome: AnalysisOutcome)
}

enum AgentAnalysisPipeline {
    static func run(
        loaded: AgentSnapshotLoadResult,
        settings: AgentCoreSettings,
        cancel: CancelToken,
        callbacks: StreamCallbacks,
        makeClient: () -> any LLMStreamingClient,
        traceDirectory: URL? = nil
    ) async -> AgentAnalysisSessionResult {
        switch loaded {
        case .ineligible(let outcome):
            return .ineligible(outcome)
        case .failed(let message):
            return .failed(message)
        case .eligible(let snapshot, let closedBarCount):
            let client = makeClient()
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
