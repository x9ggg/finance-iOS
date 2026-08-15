import SwiftUI

enum AgentReferencePlanCopy {
    static let planLabel: LocalizedStringKey = "参考计划 · 不可执行 · 与模拟盘不联动"
    static let disclaimer: LocalizedStringKey =
        "本结论由程序规则与大模型共同生成，仅供参考，不构成投资建议，不可执行，与模拟盘账户无任何联动。"
}

/// View-owned adapter from semantic outcomes to localized product copy.
enum AgentNoPlanPresentation {
    static let inconsistencyCode = AgentOutcomeProjection.inconsistencyCode

    static func card(outcome: AnalysisOutcome) -> AgentNoPlanSemanticModel? {
        AgentOutcomeProjection.noPlan(from: outcome)
    }

    static func showsReferencePlan(outcome: AnalysisOutcome) -> Bool {
        AgentOutcomeProjection.showsReferencePlan(outcome: outcome)
    }

    static func showsConclusionBadge(outcome: AnalysisOutcome) -> Bool {
        AgentOutcomeProjection.showsConclusionBadge(outcome: outcome)
    }

    static func diagnosis(from outcome: AnalysisOutcome) -> AgentStage1DiagnosisModel? {
        AgentOutcomeProjection.diagnosis(from: outcome)
    }

    static func rewrites(stage2Raw: String?, outcome: AnalysisOutcome) -> [AgentProgramRewrite] {
        AgentOutcomeProjection.rewrites(stage2Raw: stage2Raw, outcome: outcome)
    }

    static func isInconsistentPlan(_ outcome: AnalysisOutcome) -> Bool {
        AgentOutcomeProjection.isInconsistentPlan(outcome)
    }

    static func sourceTitle(
        _ source: AgentNoPlanProductSource,
        machineCode: String? = nil,
        locale: Locale = .current
    ) -> String {
        let sourceLabel: String
        switch source {
        case .dataQuality: sourceLabel = AgentViewsSemanticLocalizer.localized("来源：数据质量", locale: locale)
        case .stage1Gate: sourceLabel = AgentViewsSemanticLocalizer.localized("来源：阶段一闸门", locale: locale)
        case .stage2Safety: sourceLabel = AgentViewsSemanticLocalizer.localized("来源：阶段二安全闸门", locale: locale)
        case .analysisConflict: sourceLabel = AgentViewsSemanticLocalizer.localized("来源：分析冲突", locale: locale)
        case .modelResult: sourceLabel = AgentViewsSemanticLocalizer.localized("来源：模型结论", locale: locale)
        case .terminalFailure: sourceLabel = AgentViewsSemanticLocalizer.localized("来源：分析失败", locale: locale)
        }
        guard let machineCode, !machineCode.isEmpty else { return sourceLabel }
        return String(
            format: AgentViewsSemanticLocalizer.localized("%@ · 代码：%@", locale: locale),
            locale: locale,
            sourceLabel,
            machineCode
        )
    }

    static func explanation(_ detail: AgentNoPlanDetail, locale: Locale = .current) -> String {
        switch detail {
        case .stage1Gate:
            return AgentViewsSemanticLocalizer.localized("阶段一闸门结论为等待或未知，未调用第二阶段。", locale: locale)
        case .dataUnavailable:
            return safeFailureExplanation(
                .init(reason: .noUsableBars, recovery: .none), locale: locale
            )
        case .analysisConflict:
            return AgentViewsSemanticLocalizer.localized("已有参考计划，但终局标记不是成交。", locale: locale)
        case .immediateOpportunity:
            return AgentViewsSemanticLocalizer.localized("阶段二安全闸门否决了参考计划。", locale: locale)
        case .safetyVeto:
            return AgentViewsSemanticLocalizer.localized("阶段二安全闸门否决了参考计划。", locale: locale)
        case .modelFailure(let failure), .terminalFailure(let failure):
            return safeFailureExplanation(failure, locale: locale)
        }
    }

    static func accessibilityLabel(for model: AgentNoPlanSemanticModel, locale: Locale = .current) -> String {
        String(
            format: AgentViewsSemanticLocalizer.localized("没有参考计划：%@，%@", locale: locale), locale: locale,
            sourceTitle(model.productSource, machineCode: model.machineCode, locale: locale),
            explanation(model.detail, locale: locale)
        )
    }

    static func rewriteField(_ field: AgentProgramRewriteField, locale: Locale = .current) -> String {
        switch field {
        case .entryPrice: return AgentViewsSemanticLocalizer.localized("入场价", locale: locale)
        case .stopLossPrice: return AgentViewsSemanticLocalizer.localized("止损价", locale: locale)
        case .takeProfitPrice: return AgentViewsSemanticLocalizer.localized("止盈价", locale: locale)
        case .takeProfitPrice2: return AgentViewsSemanticLocalizer.localized("第二止盈价", locale: locale)
        case .orderType: return AgentViewsSemanticLocalizer.localized("下单方式", locale: locale)
        case .orderDirection: return AgentViewsSemanticLocalizer.localized("计划方向", locale: locale)
        case .entryBasisExtreme: return AgentViewsSemanticLocalizer.localized("入场依据极点", locale: locale)
        case .traceOverride: return AgentViewsSemanticLocalizer.localized("程序规则改写", locale: locale)
        }
    }

    static func rewriteReason(_ reason: AgentProgramRewriteReason, locale: Locale = .current) -> String {
        switch reason {
        case .entryBasisExtreme: return AgentViewsSemanticLocalizer.localized("入场价按依据棒极点由程序重算", locale: locale)
        case .programRule: return AgentViewsSemanticLocalizer.localized("程序按规则改写了模型输出", locale: locale)
        case .traceRule(let semantic):
            switch semantic {
            case .stage1GateShortCircuit:
                return AgentViewsSemanticLocalizer.localized("阶段一闸门短路，未调用第二阶段", locale: locale)
            case .outputNormalization, .removeNextBarPrediction, .safetyRule, .unknown:
                return AgentViewsSemanticLocalizer.localized("程序规则改写", locale: locale)
            }
        }
    }

    static func rewriteValue(_ value: String, field: AgentProgramRewriteField, locale: Locale = .current) -> String {
        if value == "null" { return AgentViewsSemanticLocalizer.localized("不可用", locale: locale) }
        if value == "true" { return AgentViewsSemanticLocalizer.localized("是", locale: locale) }
        if value == "false" { return AgentViewsSemanticLocalizer.localized("否", locale: locale) }
        switch field {
        case .orderDirection:
            if value == "long" { return AgentViewsSemanticLocalizer.localized("做多", locale: locale) }
            if value == "short" { return AgentViewsSemanticLocalizer.localized("做空", locale: locale) }
        case .orderType:
            if value == "limit" { return AgentViewsSemanticLocalizer.localized("限价", locale: locale) }
            if value == "market" { return AgentViewsSemanticLocalizer.localized("市价", locale: locale) }
            if value == "stop" { return AgentViewsSemanticLocalizer.localized("突破触发", locale: locale) }
        case .entryBasisExtreme:
            if value == "high" { return AgentViewsSemanticLocalizer.localized("高点", locale: locale) }
            if value == "low" { return AgentViewsSemanticLocalizer.localized("低点", locale: locale) }
        default:
            break
        }
        let identities: [(AgentBasisSemanticDomain, String)] = [
            (.breakoutDirection, value), (.breakoutEvent, value), (.breakoutLevel, value),
            (.zone, value), (.hlCandidate, value),
        ]
        for (domain, code) in identities {
            let rendered = AgentBasisPresentation.semanticText(.init(domain: domain, machineCode: code), locale: locale)
            if rendered != AgentViewsSemanticLocalizer.localized("未知", locale: locale)
                && rendered != AgentViewsSemanticLocalizer.localized("未知价位", locale: locale) {
                return rendered
            }
        }
        let humanized = AgentBasisPresentation.humanized(value, locale: locale)
        if humanized == value, value.contains("_") {
            return AgentViewsSemanticLocalizer.localized("未知", locale: locale)
        }
        return humanized
    }

    private static func safeFailureExplanation(_ semantic: AgentNoPlanFailureSemantic, locale: Locale) -> String {
        let failure = AgentAnalysisFailure(
            category: category(for: semantic.reason),
            reason: semantic.reason,
            recovery: semantic.recovery,
            diagnostic: nil
        )
        return AgentAnalysisPipelinePresentation.failureReason(failure, locale: locale)
            + "\n"
            + AgentAnalysisPipelinePresentation.failureNextStep(failure, locale: locale)
    }

    private static func category(
        for reason: AgentAnalysisFailureReason
    ) -> AgentAnalysisFailureCategory {
        switch reason {
        case .missingModel, .missingEndpoint, .invalidEndpoint:
            return .configuration
        case .missingCredential, .authenticationRejected:
            return .authentication
        case .networkUnavailable, .requestTimedOut:
            return .network
        case .contractExhausted:
            return .contract
        case .noUsableBars, .unsupportedData:
            return .unavailableData
        case .quotaExhausted:
            return .quota
        case .tokenBudgetExhausted, .unexpected:
            return .unrecoverable
        }
    }
}

struct AgentNoPlanCard: View {
    @Environment(\.locale) private var locale
    let model: AgentNoPlanSemanticModel

    private var sourceTitle: String {
        AgentNoPlanPresentation.sourceTitle(model.productSource, machineCode: model.machineCode, locale: locale)
    }

    private var explanation: String {
        AgentNoPlanPresentation.explanation(model.detail, locale: locale)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("没有参考计划")
                .font(DesignTypography.text(.callout, weight: .semibold))
                .foregroundStyle(DesignTokens.fg)
            Text(verbatim: sourceTitle)
                .font(DesignTypography.text(.caption, weight: .semibold))
                .foregroundStyle(DesignTokens.amber)
                .accessibilityIdentifier("agent.noplan.source")
            Text(verbatim: explanation)
                .font(DesignTypography.text(.caption, weight: .regular))
                .foregroundStyle(DesignTokens.fg2)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityIdentifier("agent.noplan.explanation")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignTokens.accSoft.opacity(0.45))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(DesignTokens.amber.opacity(0.55), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: AgentNoPlanPresentation.accessibilityLabel(for: model, locale: locale)))
        .accessibilityIdentifier("agent.noplan.card")
    }
}
