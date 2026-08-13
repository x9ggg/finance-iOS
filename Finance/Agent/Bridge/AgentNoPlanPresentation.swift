import SwiftUI

enum AgentNoPlanProductSource: String, Sendable, Equatable {
    case dataQuality
    case stage1Gate
    case stage2Safety
}

struct AgentNoPlanCardModel: Equatable, Sendable {
    var productSource: AgentNoPlanProductSource?
    var sourceTitle: String
    var machineCode: String
    var explanation: String
}

struct AgentStage1DiagnosisModel: Equatable, Sendable {
    var cyclePosition: String
    var direction: String
    var marketPhase: String?
}

struct AgentProgramRewrite: Equatable, Sendable, Identifiable {
    var field: String
    var before: String
    var after: String
    var reason: String

    var id: String { field + "\u{1e}" + before + "\u{1e}" + after }
}

enum AgentNoPlanPresentation {
    static let inconsistencyCode = "plan_terminal_inconsistent"

    static func card(
        quality: DataQualityNoPlanOutcome? = nil,
        outcome: AnalysisOutcome? = nil
    ) -> AgentNoPlanCardModel? {
        if let quality {
            let codes = quality.issues.map(\.code.rawValue)
            let code = codes.isEmpty ? NoPlanSource.dataQuality.rawValue : codes.joined(separator: ",")
            var lines = [String(localized: "分析快照未通过数据质量闸门，未调用模型。")]
            for issue in quality.issues {
                lines.append(issue.copyableLine)
            }
            return AgentNoPlanCardModel(
                productSource: .dataQuality,
                sourceTitle: String(localized: "来源：数据质量"),
                machineCode: code,
                explanation: lines.joined(separator: "\n")
            )
        }

        guard let outcome else { return nil }
        if isInconsistentPlan(outcome) {
            return AgentNoPlanCardModel(
                productSource: nil,
                sourceTitle: NoPlanSource.analysisConflict.displayLabel,
                machineCode: inconsistencyCode,
                explanation: String(localized: "已有参考计划，但终局标记不是成交。")
            )
        }

        guard let source = outcome.noPlanSource else { return nil }
        if source == .modelResult, outcome.terminalStatus == .succeeded {
            return nil
        }

        if source == .programGate, outcome.gateShortcircuited {
            let gate = outcome.stage1?["gate_result"].stringValue ?? "wait"
            return AgentNoPlanCardModel(
                productSource: .stage1Gate,
                sourceTitle: String(localized: "来源：阶段一闸门"),
                machineCode: source.rawValue,
                explanation: String(localized: "阶段一闸门结论为等待或未知，未调用第二阶段。")
                    + " gate_result=\(gate)"
            )
        }

        switch source {
        case .dataQuality:
            return AgentNoPlanCardModel(
                productSource: .dataQuality,
                sourceTitle: String(localized: "来源：数据质量"),
                machineCode: source.rawValue,
                explanation: String(localized: "分析快照未通过数据质量闸门，未调用模型。")
            )
        case .programGate, .analysisConflict, .immediateOpportunity:
            return AgentNoPlanCardModel(
                productSource: .stage2Safety,
                sourceTitle: String(localized: "来源：阶段二安全闸门"),
                machineCode: source.rawValue,
                explanation: safetyExplanation(source, outcome: outcome)
            )
        case .modelResult, .terminalFailure:
            return AgentNoPlanCardModel(
                productSource: nil,
                sourceTitle: source.displayLabel,
                machineCode: source.rawValue,
                explanation: outcome.errorMessage
                    ?? source.displayLabel
            )
        }
    }

    static func showsReferencePlan(outcome: AnalysisOutcome) -> Bool {
        guard outcome.terminalStatus == .succeeded else { return false }
        guard !isInconsistentPlan(outcome) else { return false }
        return outcome.hasReferenceTradingPlan
    }

    static func showsConclusionBadge(outcome: AnalysisOutcome) -> Bool {
        guard outcome.terminalStatus == .succeeded else { return false }
        return card(outcome: outcome) == nil
    }

    static func diagnosis(from outcome: AnalysisOutcome) -> AgentStage1DiagnosisModel? {
        guard let stage1 = outcome.stage1 else { return nil }
        let cycle = stage1["cycle_position"].stringValue ?? ""
        let direction = stage1["direction"].stringValue ?? ""
        guard !cycle.isEmpty || !direction.isEmpty else { return nil }
        return AgentStage1DiagnosisModel(
            cyclePosition: cycle,
            direction: direction,
            marketPhase: stage1["market_phase"].stringValue
        )
    }

    static func rewrites(
        stage2Raw: String?,
        outcome: AnalysisOutcome
    ) -> [AgentProgramRewrite] {
        var items: [AgentProgramRewrite] = []
        var seen = Set<String>()

        if let rawText = stage2Raw,
           let raw = try? JSONValue.parse(rawText),
           let normalized = outcome.stage2 {
            let rawDecision = raw["decision"]
            let normalizedDecision = normalized["decision"]
            let keys = [
                "entry_price", "stop_loss_price", "take_profit_price",
                "take_profit_price_2", "order_type", "order_direction",
                "entry_basis_extreme",
            ]
            for key in keys {
                let before = displayValue(rawDecision[key])
                let after = displayValue(normalizedDecision[key])
                guard before != after else { continue }
                let item = AgentProgramRewrite(
                    field: key,
                    before: before,
                    after: after,
                    reason: reason(for: key)
                )
                if seen.insert(item.id).inserted {
                    items.append(item)
                }
            }
        }

        for override in traceOverrides(url: outcome.recordURL) {
            let item = AgentProgramRewrite(
                field: override.kind,
                before: "",
                after: "",
                reason: override.detail
            )
            if seen.insert(item.id).inserted {
                items.append(item)
            }
        }
        return items
    }

    static func isInconsistentPlan(_ outcome: AnalysisOutcome) -> Bool {
        guard outcome.hasReferenceTradingPlan || outcome.referencePlan != nil else {
            return false
        }
        let terminal = outcome.stage2?["terminal"]["outcome"].stringValue ?? ""
        return terminal != "trade"
    }

    private static func safetyExplanation(
        _ source: NoPlanSource,
        outcome: AnalysisOutcome
    ) -> String {
        if let conflict = outcome.analysisConflict {
            return String(localized: "阶段二安全闸门否决了参考计划。")
                + "\n"
                + conflict.reason
        }
        if let notice = outcome.immediateOpportunityNotice {
            return String(localized: "阶段二安全闸门否决了参考计划。")
                + "\n"
                + notice.reason
        }
        if let reasoning = outcome.stage2?["decision"]["reasoning"].stringValue,
           !reasoning.isEmpty {
            return String(localized: "阶段二安全闸门否决了参考计划。")
                + "\n"
                + reasoning
        }
        return String(localized: "阶段二安全闸门否决了参考计划。")
            + " no_plan_source=\(source.rawValue)"
    }

    private static func reason(for field: String) -> String {
        if field == "entry_price" {
            return String(localized: "入场价按依据棒极点由程序重算")
        }
        return String(localized: "程序按规则改写了模型输出")
    }

    private static func displayValue(_ value: JSONValue) -> String {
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
