import Foundation

/// The three product sources a No-Plan card can actually carry. Technical
/// routing states (data quality, model conclusion, terminal failure) never
/// reach this presentation — they belong to the failure pipeline — so they are
/// deliberately absent instead of modelled and rejected downstream.
enum AgentNoPlanProductSource: String, Sendable, Equatable {
    case stage1Gate
    case stage2Safety
    case analysisConflict
}

/// Stable product/audit identifiers. These are intentionally separate from
/// `NoPlanSource.rawValue`, whose Core spelling is an implementation detail.
enum AgentNoPlanMachineCode: String, Sendable, Equatable {
    case stage1Gate = "agent.source.stage1-gate"
    case stage2Safety = "agent.source.stage2-safety"
    case analysisConflict = "agent.source.analysis-conflict"
    case inconsistency = "agent.source.plan-inconsistent"
}

enum AgentNoPlanDetail: Equatable, Sendable {
    case stage1Gate
    case analysisConflict
    case immediateOpportunity
    case safetyVeto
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
}

enum AgentProgramRewriteReason: Equatable, Sendable {
    case entryBasisExtreme
    case programRule
}

struct AgentProgramRewrite: Equatable, Sendable, Identifiable {
    var field: AgentProgramRewriteField
    var auditFieldCode: String
    var before: String
    var after: String
    var reason: AgentProgramRewriteReason

    var id: String { auditFieldCode + "\u{1e}" + before + "\u{1e}" + after }
}

// MARK: - Stage 2 analysis result

enum AgentResultPriceKind: String, Equatable, Sendable {
    case entry = "entry_price"
    case stopLoss = "stop_loss_price"
    case takeProfit1 = "take_profit_price"
    case takeProfit2 = "take_profit_price_2"
}

struct AgentResultPrice: Equatable, Sendable, Identifiable {
    var kind: AgentResultPriceKind
    var value: Double

    var id: String { kind.rawValue }
}

enum AgentResultConfidenceKind: String, Equatable, Sendable {
    case diagnosis
    case trade
}

struct AgentResultConfidence: Equatable, Sendable, Identifiable {
    var kind: AgentResultConfidenceKind
    /// Model-reported confidence in `0...1`.
    var value: Double
    /// Model-produced Chinese rationale; empty is folded to nil upstream.
    var reasoning: String?

    var id: String { kind.rawValue }
}

/// Typed stage-2 result handed to Views. The plan half comes from the
/// program-sealed `ReferenceTradingPlan` rather than raw model JSON, so a
/// rejected or rewritten decision can never reach the card. The narrative half
/// stays verbatim model output under the existing Chinese-only contract.
struct AgentAnalysisResultModel: Equatable, Sendable {
    var direction: ReferenceDirection?
    var orderType: ReferenceOrderType?
    var prices: [AgentResultPrice]
    var confidences: [AgentResultConfidence]
    var reasoning: String?
    var riskAssessment: String?
    var keyFactors: [String]
    var watchPoints: [String]

    var isEmpty: Bool {
        direction == nil && orderType == nil && prices.isEmpty && confidences.isEmpty
            && reasoning == nil && riskAssessment == nil
            && keyFactors.isEmpty && watchPoints.isEmpty
    }
}

/// Pure semantic projection of orchestration output. Presentation copy,
/// formatting, color and accessibility are all owned by Views.
enum AgentOutcomeProjection {
    /// Structured replacement for the raw stage-2 JSON stream. Returns nil when
    /// the run did not seal a readable result.
    static func analysisResult(from outcome: AnalysisOutcome) -> AgentAnalysisResultModel? {
        guard outcome.terminalStatus == .succeeded, outcome.errorMessage == nil else { return nil }

        let decision = outcome.stage2?["decision"] ?? .null
        let plan = outcome.referencePlan

        var prices: [AgentResultPrice] = []
        if let plan {
            prices.append(.init(kind: .entry, value: plan.entry))
            prices.append(.init(kind: .stopLoss, value: plan.stop))
            prices.append(.init(kind: .takeProfit1, value: plan.takeProfit1))
            if let second = plan.takeProfit2 {
                prices.append(.init(kind: .takeProfit2, value: second))
            }
        }

        var confidences: [AgentResultConfidence] = []
        for (kind, valueKey, reasonKey) in [
            (AgentResultConfidenceKind.diagnosis, "diagnosis_confidence", "diagnosis_confidence_reasoning"),
            (AgentResultConfidenceKind.trade, "trade_confidence", "trade_confidence_reasoning"),
        ] {
            guard let value = decision[valueKey].doubleValue, value.isFinite else { continue }
            confidences.append(.init(
                kind: kind,
                value: min(max(value, 0), 1),
                reasoning: text(decision[reasonKey])
            ))
        }

        let model = AgentAnalysisResultModel(
            direction: plan?.direction,
            orderType: plan?.orderType,
            prices: prices,
            confidences: confidences,
            reasoning: text(decision["reasoning"]),
            riskAssessment: text(decision["risk_assessment"]),
            keyFactors: textList(decision["key_factors"]),
            watchPoints: textList(decision["watch_points"])
        )
        return model.isEmpty ? nil : model
    }

    private static func text(_ value: JSONValue) -> String? {
        guard let raw = value.stringValue else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func textList(_ value: JSONValue) -> [String] {
        (value.arrayValue ?? []).compactMap { text($0) }
    }

    static func noPlan(from outcome: AnalysisOutcome) -> AgentNoPlanSemanticModel? {
        // Only a successfully sealed program decision may produce a normal
        // No-Plan card. Core keeps `.terminalFailure` in a failed outcome for
        // audit purposes, so checking the source alone would let a transport,
        // validation, or contract failure leak into the decision presentation.
        guard outcome.terminalStatus == .succeeded,
              outcome.errorMessage == nil else { return nil }

        if isInconsistentPlan(outcome) {
            return AgentNoPlanSemanticModel(
                productSource: .analysisConflict,
                machineCode: AgentNoPlanMachineCode.inconsistency.rawValue,
                detail: .analysisConflict
            )
        }

        // Explicit model no-order is a successful conclusion, not a No-Plan;
        // data-quality and terminal-failure sources are technical routing
        // states. The remaining three sources are the approved gate decisions.
        guard let source = outcome.noPlanSource,
              source == .programGate || source == .analysisConflict || source == .immediateOpportunity
        else { return nil }

        if source == .programGate, outcome.gateShortcircuited {
            return AgentNoPlanSemanticModel(
                productSource: .stage1Gate,
                machineCode: AgentNoPlanMachineCode.stage1Gate.rawValue,
                detail: .stage1Gate
            )
        }

        switch source {
        case .programGate, .analysisConflict, .immediateOpportunity:
            let detail: AgentNoPlanDetail
            let hasReferencePlan = outcome.hasReferenceTradingPlan || outcome.referencePlan != nil
            if source == .analysisConflict || (outcome.analysisConflict != nil && hasReferencePlan) {
                detail = .analysisConflict
            } else if outcome.immediateOpportunityNotice != nil {
                detail = .immediateOpportunity
            } else {
                detail = .safetyVeto
            }
            return AgentNoPlanSemanticModel(
                productSource: source == .analysisConflict ? .analysisConflict : .stage2Safety,
                machineCode: source == .analysisConflict
                    ? AgentNoPlanMachineCode.analysisConflict.rawValue
                    : AgentNoPlanMachineCode.stage2Safety.rawValue,
                detail: detail
            )
        case .dataQuality, .modelResult, .terminalFailure:
            // Kept exhaustive for the Core enum; these are rejected by the
            // source guard above and never become user-facing No-Plan cards.
            return nil
        }
    }

    static func showsReferencePlan(outcome: AnalysisOutcome) -> Bool {
        outcome.terminalStatus == .succeeded
            && !isInconsistentPlan(outcome)
            && outcome.hasReferenceTradingPlan
    }

    static func showsConclusionBadge(outcome: AnalysisOutcome) -> Bool {
        guard outcome.terminalStatus == .succeeded, outcome.errorMessage == nil else { return false }
        if noPlan(from: outcome) != nil { return false }
        if outcome.noPlanSource == .modelResult { return true }
        return outcome.noPlanSource == nil && outcome.hasReferenceTradingPlan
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

        // Trace-file `program_overrides` rows carry only an internal rule kind
        // with no before/after, so they can only render as a contentless
        // "program rule rewrite" line. They stay in the audit trace and never
        // reach the card.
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
}
