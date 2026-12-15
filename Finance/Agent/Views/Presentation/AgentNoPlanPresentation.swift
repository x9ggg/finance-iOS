import SwiftUI

enum AgentReferencePlanCopy {
    static var planLabel: LocalizedStringKey { "参考计划 · 不可执行 · 与模拟盘不联动" }
    static var disclaimer: LocalizedStringKey {
        "本结论由程序规则与大模型共同生成，仅供参考，不构成投资建议，不可执行，与模拟盘账户无任何联动。"
    }
}

/// View-owned localization of the No-Plan semantic model and the rewrite
/// diff. Copy, formatting and accessibility live here; outcome-level
/// projection is `AgentOutcomeProjection` in the Bridge.
enum AgentNoPlanPresentation {
    static func sourceTitle(
        _ source: AgentNoPlanProductSource,
        machineCode: String? = nil,
        locale: Locale = .current
    ) -> String {
        let sourceLabel: String
        switch source {
        case .stage1Gate: sourceLabel = AgentViewsSemanticLocalizer.localized("来源：阶段一闸门", locale: locale)
        case .stage2Safety: sourceLabel = AgentViewsSemanticLocalizer.localized("来源：阶段二安全闸门", locale: locale)
        case .analysisConflict: sourceLabel = AgentViewsSemanticLocalizer.localized("来源：分析冲突", locale: locale)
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
        case .analysisConflict:
            return AgentViewsSemanticLocalizer.localized("已有参考计划，但终局标记不是成交。", locale: locale)
        case .immediateOpportunity:
            return AgentViewsSemanticLocalizer.localized("阶段二安全闸门否决了参考计划。", locale: locale)
        case .safetyVeto:
            return AgentViewsSemanticLocalizer.localized("阶段二安全闸门否决了参考计划。", locale: locale)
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
        }
    }

    static func rewriteReason(_ reason: AgentProgramRewriteReason, locale: Locale = .current) -> String {
        switch reason {
        case .entryBasisExtreme: return AgentViewsSemanticLocalizer.localized("入场价按依据棒极点由程序重算", locale: locale)
        case .programRule: return AgentViewsSemanticLocalizer.localized("程序按规则改写了模型输出", locale: locale)
        }
    }

    static func rewriteValue(
        _ value: String,
        field: AgentProgramRewriteField,
        market: Market,
        locale: Locale = .current
    ) -> String {
        if value == "null" { return AgentViewsSemanticLocalizer.localized("不可用", locale: locale) }
        if value == "true" { return AgentViewsSemanticLocalizer.localized("是", locale: locale) }
        if value == "false" { return AgentViewsSemanticLocalizer.localized("否", locale: locale) }
        switch field {
        case .entryPrice, .stopLossPrice, .takeProfitPrice, .takeProfitPrice2:
            if let numeric = Double(value) { return Format.price(numeric, market: market) }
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
}

/// View-owned localization of the typed stage-2 result. The plan half is
/// program-sealed; the narrative half is verbatim model output under the
/// existing Chinese-only analysis contract.
enum AgentAnalysisResultPresentation {
    static func directionText(_ direction: ReferenceDirection, locale: Locale = .current) -> String {
        switch direction {
        case .long: return AgentViewsSemanticLocalizer.localized("做多", locale: locale)
        case .short: return AgentViewsSemanticLocalizer.localized("做空", locale: locale)
        }
    }

    static func directionValue(_ direction: ReferenceDirection) -> Double {
        switch direction {
        case .long: return 1
        case .short: return -1
        }
    }

    static func directionColor(_ direction: ReferenceDirection) -> Color {
        UpDownColor.for_(directionValue(direction))
    }

    static func orderTypeText(_ type: ReferenceOrderType, locale: Locale = .current) -> String {
        switch type {
        case .limit: return AgentViewsSemanticLocalizer.localized("限价单", locale: locale)
        case .breakout: return AgentViewsSemanticLocalizer.localized("突破单", locale: locale)
        case .noOrder: return AgentViewsSemanticLocalizer.localized("不下单", locale: locale)
        }
    }

    static func priceLabel(_ kind: AgentResultPriceKind, locale: Locale = .current) -> String {
        switch kind {
        case .entry: return AgentViewsSemanticLocalizer.localized("入场价", locale: locale)
        case .stopLoss: return AgentViewsSemanticLocalizer.localized("止损价", locale: locale)
        case .takeProfit1: return AgentViewsSemanticLocalizer.localized("止盈价", locale: locale)
        case .takeProfit2: return AgentViewsSemanticLocalizer.localized("第二止盈价", locale: locale)
        }
    }

    static func confidenceLabel(_ kind: AgentResultConfidenceKind, locale: Locale = .current) -> String {
        switch kind {
        case .diagnosis: return AgentViewsSemanticLocalizer.localized("诊断信心", locale: locale)
        case .trade: return AgentViewsSemanticLocalizer.localized("交易信心", locale: locale)
        }
    }

    static func confidenceText(_ value: Double) -> String {
        Format.ratio(value * 100, decimals: 0) + "%"
    }

    static func accessibilityLabel(
        for model: AgentAnalysisResultModel,
        market: Market,
        locale: Locale = .current
    ) -> String {
        var parts: [String] = [AgentViewsSemanticLocalizer.localized("分析结论", locale: locale)]
        if let direction = model.direction {
            parts.append(directionText(direction, locale: locale))
        }
        if let orderType = model.orderType {
            parts.append(orderTypeText(orderType, locale: locale))
        }
        for price in model.prices {
            parts.append(priceLabel(price.kind, locale: locale) + " " + Format.price(price.value, market: market))
        }
        for confidence in model.confidences {
            parts.append(confidenceLabel(confidence.kind, locale: locale) + " " + confidenceText(confidence.value))
        }
        if let reasoning = model.reasoning { parts.append(reasoning) }
        return parts.joined(separator: AgentViewsSemanticLocalizer.localized("，", locale: locale))
    }
}
