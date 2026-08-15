import Foundation

enum AgentNoPlanProductSource: String, Sendable, Equatable {
    case dataQuality
    case stage1Gate
    case stage2Safety
    case analysisConflict
    case modelResult
    case terminalFailure
}

/// Stable product/audit identifiers. These are intentionally separate from
/// `NoPlanSource.rawValue`, whose Core spelling is an implementation detail.
enum AgentNoPlanMachineCode: String, Sendable, Equatable {
    case dataQuality = "agent.source.data-quality"
    case stage1Gate = "agent.source.stage1-gate"
    case stage2Safety = "agent.source.stage2-safety"
    case analysisConflict = "agent.source.analysis-conflict"
    case modelResult = "agent.source.model-result"
    case terminalFailure = "agent.source.terminal-failure"
    case inconsistency = "agent.source.plan-inconsistent"
}

enum AgentNoPlanDetail: Equatable, Sendable {
    case stage1Gate
    case dataUnavailable
    case analysisConflict
    case immediateOpportunity
    case safetyVeto
    case modelFailure(AgentNoPlanFailureSemantic)
    case terminalFailure(AgentNoPlanFailureSemantic)
}

/// UI-safe failure facts. Provider bodies and validator messages remain in the
/// orchestration audit path; only typed recovery semantics cross into Views.
struct AgentNoPlanFailureSemantic: Equatable, Sendable {
    var reason: AgentAnalysisFailureReason
    var recovery: AgentAnalysisFailureRecovery
}

struct AgentNoPlanSemanticModel: Equatable, Sendable {
    var productSource: AgentNoPlanProductSource
    /// Audit-only machine code; Views keep it separate from localized semantics.
    var machineCode: String
    var detail: AgentNoPlanDetail
}

enum AgentStage1CyclePosition: Equatable, Sendable {
    case spike
    case microChannel
    case tightChannel
    case normalChannel
    case broadChannel
    case trendingTradingRange
    case tradingRange
    case extremeTradingRange
    case unknown

    init(machineCode: String) {
        switch machineCode {
        case "spike": self = .spike
        case "micro_channel": self = .microChannel
        case "tight_channel": self = .tightChannel
        case "normal_channel": self = .normalChannel
        case "broad_channel": self = .broadChannel
        case "trending_tr": self = .trendingTradingRange
        case "trading_range": self = .tradingRange
        case "extreme_tr": self = .extremeTradingRange
        default: self = .unknown
        }
    }
}

enum AgentStage1Direction: Equatable, Sendable {
    case bullish
    case bearish
    case neutral
    case unknown

    init(machineCode: String) {
        switch machineCode {
        case "bullish": self = .bullish
        case "bearish": self = .bearish
        case "neutral": self = .neutral
        default: self = .unknown
        }
    }
}

enum AgentStage1MarketPhase: Equatable, Sendable {
    case stable
    case transitioning
    /// Retained for existing accepted fixture/output compatibility.
    case trending
    case unknown

    init(machineCode: String) {
        switch machineCode {
        case "stable": self = .stable
        case "transitioning": self = .transitioning
        case "trending": self = .trending
        default: self = .unknown
        }
    }
}

struct AgentStage1DiagnosisModel: Equatable, Sendable {
    var cyclePosition: AgentStage1CyclePosition
    var direction: AgentStage1Direction
    var marketPhase: AgentStage1MarketPhase?
}

enum AgentProgramRewriteField: String, Equatable, Sendable {
    case entryPrice = "entry_price"
    case stopLossPrice = "stop_loss_price"
    case takeProfitPrice = "take_profit_price"
    case takeProfitPrice2 = "take_profit_price_2"
    case orderType = "order_type"
    case orderDirection = "order_direction"
    case entryBasisExtreme = "entry_basis_extreme"
    case traceOverride
}

enum AgentProgramRewriteSemantic: String, Equatable, Sendable {
    case outputNormalization
    case stage1GateShortCircuit
    case removeNextBarPrediction
    case safetyRule
    case unknown

    init(kind: String, detail: String) {
        // `detail` is deliberately consumed only at the audit boundary. It is
        // never retained or exposed as product copy.
        _ = detail
        switch kind {
        case "output_normalization": self = .outputNormalization
        case "stage1_gate_short_circuit": self = .stage1GateShortCircuit
        case "remove_next_bar_prediction": self = .removeNextBarPrediction
        case "program_rule", "safety_rule": self = .safetyRule
        default: self = .unknown
        }
    }
}

enum AgentProgramRewriteReason: Equatable, Sendable {
    case entryBasisExtreme
    case programRule
    case traceRule(AgentProgramRewriteSemantic)
}

struct AgentProgramRewrite: Equatable, Sendable, Identifiable {
    var field: AgentProgramRewriteField
    var auditFieldCode: String
    var before: String
    var after: String
    var reason: AgentProgramRewriteReason

    var id: String { auditFieldCode + "\u{1e}" + before + "\u{1e}" + after }
}

/// Pure semantic projection of orchestration output. Presentation copy,
/// formatting, color and accessibility are all owned by Views.
enum AgentOutcomeProjection {
    static let inconsistencyCode = "plan_terminal_inconsistent"

    static func noPlan(from outcome: AnalysisOutcome) -> AgentNoPlanSemanticModel? {
        if isInconsistentPlan(outcome) {
            return AgentNoPlanSemanticModel(
                productSource: .analysisConflict,
                machineCode: AgentNoPlanMachineCode.inconsistency.rawValue,
                detail: .analysisConflict
            )
        }

        guard let source = outcome.noPlanSource else { return nil }
        if source == .modelResult, outcome.terminalStatus == .succeeded { return nil }

        if source == .programGate, outcome.gateShortcircuited {
            return AgentNoPlanSemanticModel(
                productSource: .stage1Gate,
                machineCode: AgentNoPlanMachineCode.stage1Gate.rawValue,
                detail: .stage1Gate
            )
        }

        switch source {
        case .dataQuality:
            return AgentNoPlanSemanticModel(
                productSource: .dataQuality,
                machineCode: AgentNoPlanMachineCode.dataQuality.rawValue,
                detail: .dataUnavailable
            )
        case .programGate, .analysisConflict, .immediateOpportunity:
            let detail: AgentNoPlanDetail
            if outcome.analysisConflict != nil {
                detail = .analysisConflict
            } else if outcome.immediateOpportunityNotice != nil {
                detail = .immediateOpportunity
            } else {
                detail = .safetyVeto
            }
            return AgentNoPlanSemanticModel(
                productSource: .stage2Safety,
                machineCode: source == .analysisConflict
                    ? AgentNoPlanMachineCode.analysisConflict.rawValue
                    : AgentNoPlanMachineCode.stage2Safety.rawValue,
                detail: detail
            )
        case .modelResult:
            return AgentNoPlanSemanticModel(
                productSource: .modelResult,
                machineCode: AgentNoPlanMachineCode.modelResult.rawValue,
                detail: .modelFailure(failureSemantic(from: outcome))
            )
        case .terminalFailure:
            return AgentNoPlanSemanticModel(
                productSource: .terminalFailure,
                machineCode: AgentNoPlanMachineCode.terminalFailure.rawValue,
                detail: .terminalFailure(failureSemantic(from: outcome))
            )
        }
    }

    private static func failureSemantic(from outcome: AnalysisOutcome) -> AgentNoPlanFailureSemantic {
        let boundary: AgentAnalysisRetryBoundary = outcome.stage1 == nil ? .stage1 : .stage2
        let failure = AgentAnalysisFailure.model(outcome.errorMessage ?? "", boundary: boundary)
        return AgentNoPlanFailureSemantic(reason: failure.reason, recovery: failure.recovery)
    }

    static func showsReferencePlan(outcome: AnalysisOutcome) -> Bool {
        outcome.terminalStatus == .succeeded
            && !isInconsistentPlan(outcome)
            && outcome.hasReferenceTradingPlan
    }

    static func showsConclusionBadge(outcome: AnalysisOutcome) -> Bool {
        outcome.terminalStatus == .succeeded && noPlan(from: outcome) == nil
    }

    static func diagnosis(from outcome: AnalysisOutcome) -> AgentStage1DiagnosisModel? {
        guard let stage1 = outcome.stage1 else { return nil }
        let cycleCode = stage1["cycle_position"].stringValue
        let directionCode = stage1["direction"].stringValue
        guard cycleCode != nil || directionCode != nil else { return nil }
        return AgentStage1DiagnosisModel(
            cyclePosition: AgentStage1CyclePosition(machineCode: cycleCode ?? ""),
            direction: AgentStage1Direction(machineCode: directionCode ?? ""),
            marketPhase: stage1["market_phase"].stringValue.map(AgentStage1MarketPhase.init(machineCode:))
        )
    }

    static func rewrites(stage2Raw: String?, outcome: AnalysisOutcome) -> [AgentProgramRewrite] {
        var items: [AgentProgramRewrite] = []
        var seen = Set<String>()

        if let rawText = stage2Raw,
           let raw = try? JSONValue.parse(rawText),
           let normalized = outcome.stage2 {
            let rawDecision = raw["decision"]
            let normalizedDecision = normalized["decision"]
            let fields: [AgentProgramRewriteField] = [
                .entryPrice, .stopLossPrice, .takeProfitPrice,
                .takeProfitPrice2, .orderType, .orderDirection, .entryBasisExtreme,
            ]
            for field in fields {
                let before = auditValue(rawDecision[field.rawValue])
                let after = auditValue(normalizedDecision[field.rawValue])
                guard before != after else { continue }
                let item = AgentProgramRewrite(
                    field: field,
                    auditFieldCode: field.rawValue,
                    before: before,
                    after: after,
                    reason: field == .entryPrice ? .entryBasisExtreme : .programRule
                )
                if seen.insert(item.id).inserted { items.append(item) }
            }
        }

        for override in traceOverrides(url: outcome.recordURL) {
            let item = AgentProgramRewrite(
                field: .traceOverride,
                auditFieldCode: override.kind,
                before: "",
                after: "",
                reason: .traceRule(AgentProgramRewriteSemantic(
                    kind: override.kind,
                    detail: override.detail
                ))
            )
            if seen.insert(item.id).inserted { items.append(item) }
        }
        return items
    }

    static func isInconsistentPlan(_ outcome: AnalysisOutcome) -> Bool {
        guard outcome.hasReferenceTradingPlan || outcome.referencePlan != nil else { return false }
        return outcome.stage2?["terminal"]["outcome"].stringValue != "trade"
    }

    private static func auditValue(_ value: JSONValue) -> String {
        if value.isNull { return "null" }
        if let text = value.stringValue { return text }
        if let number = value.doubleValue {
            if number.isFinite, number == number.rounded(), abs(number) < 1e15 {
                return String(Int(number))
            }
            return String(number)
        }
        if let flag = value.boolValue { return flag ? "true" : "false" }
        return value.serialized()
    }

    private static func traceOverrides(url: URL?) -> [(kind: String, detail: String)] {
        guard let url,
              let text = try? String(contentsOf: url, encoding: .utf8),
              let json = try? JSONValue.parse(text),
              let rows = json["program_overrides"].arrayValue
        else { return [] }
        return rows.compactMap { row in
            guard let kind = row["kind"].stringValue, !kind.isEmpty else { return nil }
            return (kind, row["detail"].stringValue ?? "")
        }
    }
}
