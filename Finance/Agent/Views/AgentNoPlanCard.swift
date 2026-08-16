import SwiftUI

enum AgentReferencePlanCopy {
    static let planLabel: LocalizedStringKey = "参考计划 · 不可执行 · 与模拟盘不联动"
    static let disclaimer: LocalizedStringKey =
        "本结论由程序规则与大模型共同生成，仅供参考，不构成投资建议，不可执行，与模拟盘账户无任何联动。"
}

/// View-owned adapter from semantic outcomes to localized product copy.
enum AgentNoPlanPresentation {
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
            // Rewrite payloads carry raw provider numerics; prices reach the card
            // through the shared `Format` path so market decimals stay consistent.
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

/// View-owned adapter from the typed stage-2 result to localized product copy.
/// The plan half is program-sealed; the narrative half is verbatim model output
/// under the existing Chinese-only analysis contract.
enum AgentAnalysisResultPresentation {
    static func result(from outcome: AnalysisOutcome) -> AgentAnalysisResultModel? {
        AgentOutcomeProjection.analysisResult(from: outcome)
    }

    static func directionText(_ direction: ReferenceDirection, locale: Locale = .current) -> String {
        switch direction {
        case .long: return AgentViewsSemanticLocalizer.localized("做多", locale: locale)
        case .short: return AgentViewsSemanticLocalizer.localized("做空", locale: locale)
        }
    }

    /// Direction routes through the user's configured gain/loss convention, so a
    /// long plan uses the same colour as a rising quote elsewhere in the app.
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

    /// Model confidences arrive with two significant digits, so rendering them
    /// at two decimals would imply precision the source does not have.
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

/// Structured presentation of the sealed stage-2 result. It replaces the raw
/// model JSON that used to be dumped into the transcript.
struct AgentAnalysisResultCard: View {
    @Environment(\.locale) private var locale

    let model: AgentAnalysisResultModel
    let market: Market

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !model.prices.isEmpty {
                AppHairlineDivider()
                priceRows
            }
            if !model.confidences.isEmpty {
                AppHairlineDivider()
                confidenceRows
            }
            if model.reasoning != nil || model.riskAssessment != nil {
                AppHairlineDivider()
                narrative
            }
            if !model.keyFactors.isEmpty || !model.watchPoints.isEmpty {
                AppHairlineDivider()
                lists
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignTokens.panel)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(DesignTokens.line2, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: AgentAnalysisResultPresentation.accessibilityLabel(
            for: model, market: market, locale: locale
        )))
        .accessibilityIdentifier("agent.result.card")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("分析结论")
                .font(DesignTypography.text(.subheadline, weight: .semibold))
                .foregroundStyle(DesignTokens.fg)
            Spacer(minLength: 8)
            if let orderType = model.orderType {
                Text(verbatim: AgentAnalysisResultPresentation.orderTypeText(orderType, locale: locale))
                    .font(DesignTypography.text(.caption, weight: .medium))
                    .foregroundStyle(DesignTokens.fg2)
                    .accessibilityIdentifier("agent.result.order-type")
            }
            if let direction = model.direction {
                Text(verbatim: AgentAnalysisResultPresentation.directionText(direction, locale: locale))
                    .font(DesignTypography.text(.caption, weight: .bold))
                    .foregroundStyle(AgentAnalysisResultPresentation.directionColor(direction))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignTokens.raised)
                    .clipShape(Capsule())
                    .accessibilityIdentifier("agent.result.direction")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var priceRows: some View {
        VStack(spacing: 6) {
            ForEach(model.prices) { price in
                labelledRow(
                    AgentAnalysisResultPresentation.priceLabel(price.kind, locale: locale),
                    value: Format.price(price.value, market: market),
                    identifier: "agent.result.price.\(price.kind.rawValue)"
                )
            }
        }
    }

    private var confidenceRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(model.confidences) { confidence in
                VStack(alignment: .leading, spacing: 2) {
                    labelledRow(
                        AgentAnalysisResultPresentation.confidenceLabel(confidence.kind, locale: locale),
                        value: AgentAnalysisResultPresentation.confidenceText(confidence.value),
                        identifier: "agent.result.confidence.\(confidence.kind.rawValue)"
                    )
                    if let reasoning = confidence.reasoning {
                        Text(verbatim: reasoning)
                            .font(DesignTypography.text(.caption, weight: .regular))
                            .foregroundStyle(DesignTokens.fg3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var narrative: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let reasoning = model.reasoning {
                paragraph("理由", body: reasoning, identifier: "agent.result.reasoning")
            }
            if let risk = model.riskAssessment {
                paragraph("风险评估", body: risk, identifier: "agent.result.risk")
            }
        }
    }

    @ViewBuilder
    private var lists: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.keyFactors.isEmpty {
                chipList("关键因素", items: model.keyFactors, identifier: "agent.result.key-factors")
            }
            if !model.watchPoints.isEmpty {
                chipList("关注点", items: model.watchPoints, identifier: "agent.result.watch-points")
            }
        }
    }

    private func labelledRow(_ label: String, value: String, identifier: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: label)
                .font(DesignTypography.text(.caption, weight: .regular))
                .foregroundStyle(DesignTokens.fg2)
            Spacer(minLength: 8)
            Text(verbatim: value)
                .font(DesignTypography.number(.callout, weight: .medium))
                .foregroundStyle(DesignTokens.fg)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier(identifier)
    }

    private func paragraph(_ title: LocalizedStringKey, body: String, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(DesignTypography.text(.caption, weight: .semibold))
                .foregroundStyle(DesignTokens.fg2)
            Text(verbatim: body)
                .font(DesignTypography.text(.callout, weight: .regular))
                .foregroundStyle(DesignTokens.fg)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier(identifier)
    }

    private func chipList(_ title: LocalizedStringKey, items: [String], identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(DesignTypography.text(.caption, weight: .semibold))
                .foregroundStyle(DesignTokens.fg2)
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                Text(verbatim: item)
                    .font(DesignTypography.text(.caption, weight: .regular))
                    .foregroundStyle(DesignTokens.fg)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DesignTokens.raised)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier(identifier)
    }
}
