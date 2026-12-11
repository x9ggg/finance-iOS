import SwiftUI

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
