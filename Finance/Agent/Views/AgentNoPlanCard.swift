import SwiftUI

private final class AgentNoPlanPresentationBundleToken: NSObject {}

enum AgentReferencePlanCopy {
    static let planLabel: LocalizedStringKey = "参考计划 · 不可执行 · 与模拟盘不联动"
    static let disclaimer: LocalizedStringKey =
        "本结论由程序规则与大模型共同生成，仅供参考，不构成投资建议，不可执行，与模拟盘账户无任何联动。"
}

/// View-owned adapter from semantic outcomes to localized product copy.
enum AgentNoPlanPresentation {
    static let inconsistencyCode = AgentOutcomeProjection.inconsistencyCode
    private static let localizationBundle: Bundle = {
        let tokenBundle = Bundle(for: AgentNoPlanPresentationBundleToken.self)
        if tokenBundle.path(forResource: "Localizable", ofType: "strings", inDirectory: "en.lproj") != nil {
            return tokenBundle
        }
        return Bundle.allBundles.first {
            $0.path(forResource: "Localizable", ofType: "strings", inDirectory: "en.lproj") != nil
        } ?? tokenBundle
    }()

    private static func localized(_ key: String, locale: Locale) -> String {
        let identifiers = [locale.identifier, locale.language.languageCode?.identifier]
            .compactMap { $0 }
        for identifier in identifiers {
            guard let path = localizationBundle.path(forResource: identifier, ofType: "lproj"),
                  let bundle = Bundle(path: path) else { continue }
            let value = bundle.localizedString(forKey: key, value: nil, table: "Localizable")
            if value != key { return value }
        }
        return key
    }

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
        case .dataQuality: sourceLabel = localized("来源：数据质量", locale: locale)
        case .stage1Gate: sourceLabel = localized("来源：阶段一闸门", locale: locale)
        case .stage2Safety: sourceLabel = localized("来源：阶段二安全闸门", locale: locale)
        case .analysisConflict: sourceLabel = localized("来源：分析冲突", locale: locale)
        case .modelResult: sourceLabel = localized("来源：模型结论", locale: locale)
        case .terminalFailure: sourceLabel = localized("来源：分析失败", locale: locale)
        }
        guard let machineCode, !machineCode.isEmpty else { return sourceLabel }
        return String(
            format: localized("%@ · 代码：%@", locale: locale),
            locale: locale,
            sourceLabel,
            machineCode
        )
    }

    static func explanation(_ detail: AgentNoPlanDetail) -> String {
        switch detail {
        case .stage1Gate:
            return String(localized: "阶段一闸门结论为等待或未知，未调用第二阶段。")
        case .dataUnavailable:
            return safeFailureExplanation(
                .init(reason: .noUsableBars, recovery: .none)
            )
        case .analysisConflict:
            return String(localized: "已有参考计划，但终局标记不是成交。")
        case .immediateOpportunity:
            return String(localized: "阶段二安全闸门否决了参考计划。")
        case .safetyVeto:
            return String(localized: "阶段二安全闸门否决了参考计划。")
        case .modelFailure(let failure), .terminalFailure(let failure):
            return safeFailureExplanation(failure)
        }
    }

    static func accessibilityLabel(for model: AgentNoPlanSemanticModel) -> String {
        String(
            format: String(localized: "没有参考计划：%@，%@"),
            sourceTitle(model.productSource, machineCode: model.machineCode), explanation(model.detail)
        )
    }

    static func rewriteField(_ field: AgentProgramRewriteField, auditCode: String) -> String {
        switch field {
        case .entryPrice: return String(localized: "入场价")
        case .stopLossPrice: return String(localized: "止损价")
        case .takeProfitPrice: return String(localized: "止盈价")
        case .takeProfitPrice2: return String(localized: "第二止盈价")
        case .orderType: return String(localized: "下单方式")
        case .orderDirection: return String(localized: "计划方向")
        case .entryBasisExtreme: return String(localized: "入场依据极点")
        case .traceOverride: return String(localized: "程序规则改写")
        }
    }

    static func rewriteReason(_ reason: AgentProgramRewriteReason) -> String {
        switch reason {
        case .entryBasisExtreme: return String(localized: "入场价按依据棒极点由程序重算")
        case .programRule: return String(localized: "程序按规则改写了模型输出")
        case .traceRule(let semantic):
            switch semantic {
            case .stage1GateShortCircuit:
                return String(localized: "阶段一闸门短路，未调用第二阶段")
            case .outputNormalization, .removeNextBarPrediction, .safetyRule, .unknown:
                return String(localized: "程序规则改写")
            }
        }
    }

    static func rewriteValue(_ value: String, field: AgentProgramRewriteField) -> String {
        if value == "null" { return String(localized: "不可用") }
        if value == "true" { return String(localized: "是") }
        if value == "false" { return String(localized: "否") }
        switch field {
        case .orderDirection:
            if value == "long" { return String(localized: "做多") }
            if value == "short" { return String(localized: "做空") }
        case .orderType:
            if value == "limit" { return String(localized: "限价") }
            if value == "market" { return String(localized: "市价") }
            if value == "stop" { return String(localized: "突破触发") }
        case .entryBasisExtreme:
            if value == "high" { return String(localized: "高点") }
            if value == "low" { return String(localized: "低点") }
        default:
            break
        }
        let identities: [(AgentBasisSemanticDomain, String)] = [
            (.breakoutDirection, value), (.breakoutEvent, value), (.breakoutLevel, value),
            (.zone, value), (.hlCandidate, value),
        ]
        for (domain, code) in identities {
            let rendered = AgentBasisPresentation.semanticText(.init(domain: domain, machineCode: code))
            if rendered != String(localized: "未知") && rendered != String(localized: "未知价位") {
                return rendered
            }
        }
        let humanized = AgentBasisPresentation.humanized(value)
        if humanized == value, value.contains("_") { return String(localized: "未知") }
        return humanized
    }

    private static func safeFailureExplanation(_ semantic: AgentNoPlanFailureSemantic) -> String {
        let failure = AgentAnalysisFailure(
            category: category(for: semantic.reason),
            reason: semantic.reason,
            recovery: semantic.recovery,
            diagnostic: nil
        )
        return AgentAnalysisPipelinePresentation.failureReason(failure)
            + "\n"
            + AgentAnalysisPipelinePresentation.failureNextStep(failure)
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
    let model: AgentNoPlanSemanticModel

    private var sourceTitle: String {
        AgentNoPlanPresentation.sourceTitle(model.productSource, machineCode: model.machineCode)
    }

    private var explanation: String {
        AgentNoPlanPresentation.explanation(model.detail)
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
        .accessibilityLabel(Text(AgentNoPlanPresentation.accessibilityLabel(for: model)))
        .accessibilityIdentifier("agent.noplan.card")
    }
}
