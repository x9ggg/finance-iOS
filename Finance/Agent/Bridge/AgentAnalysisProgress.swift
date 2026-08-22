import Foundation

enum AgentAnalysisPipelineStep: String, CaseIterable, Sendable, Equatable {
    case configuration
    case dailyKline
    case localFeatures
    case stage1
    case stage2
}

enum AgentAnalysisPipelineStepState: String, CaseIterable, Sendable, Equatable {
    case waiting
    case inProgress
    case completed
    case skipped
    case failed
}

enum AgentAnalysisPipelineStepDetail: Sendable, Equatable {
    case candleCount(Int)
    case partial
    case watchAndWait
    case skipped
    case cancelled
    case failure(AgentAnalysisFailure)
}

struct AgentAnalysisPipelineStepStatus: Sendable, Equatable {
    var state: AgentAnalysisPipelineStepState
    var detail: AgentAnalysisPipelineStepDetail?
}

struct AgentAnalysisPipelineProgress: Sendable, Equatable {
    private(set) var statuses: [AgentAnalysisPipelineStep: AgentAnalysisPipelineStepStatus]
    private(set) var diagnostics: AgentKlineQualityDiagnostics

    static func fresh() -> AgentAnalysisPipelineProgress {
        var statuses: [AgentAnalysisPipelineStep: AgentAnalysisPipelineStepStatus] = [:]
        statuses.reserveCapacity(AgentAnalysisPipelineStep.allCases.count)
        for step in AgentAnalysisPipelineStep.allCases {
            statuses[step] = AgentAnalysisPipelineStepStatus(state: .waiting, detail: nil)
        }
        return AgentAnalysisPipelineProgress(statuses: statuses, diagnostics: .none)
    }

    mutating func setDiagnostics(_ diagnostics: AgentKlineQualityDiagnostics) {
        self.diagnostics = diagnostics
    }

    func status(for step: AgentAnalysisPipelineStep) -> AgentAnalysisPipelineStepStatus {
        statuses[step] ?? AgentAnalysisPipelineStepStatus(state: .waiting, detail: nil)
    }

    mutating func update(
        _ step: AgentAnalysisPipelineStep,
        state: AgentAnalysisPipelineStepState,
        detail: AgentAnalysisPipelineStepDetail? = nil
    ) {
        statuses[step] = AgentAnalysisPipelineStepStatus(state: state, detail: detail)
    }

    mutating func skipRemaining(after step: AgentAnalysisPipelineStep) {
        var passed = false
        for candidate in AgentAnalysisPipelineStep.allCases {
            if candidate == step {
                passed = true
                continue
            }
            if passed {
                statuses[candidate] = AgentAnalysisPipelineStepStatus(state: .skipped, detail: nil)
            }
        }
    }

    mutating func failInFlight(detail: AgentAnalysisPipelineStepDetail?) {
        for step in AgentAnalysisPipelineStep.allCases where status(for: step).state == .inProgress {
            update(step, state: .failed, detail: detail)
        }
    }

    mutating func cancelInFlight() {
        for step in AgentAnalysisPipelineStep.allCases where status(for: step).state == .inProgress {
            update(step, state: .skipped, detail: .cancelled)
        }
    }
}
