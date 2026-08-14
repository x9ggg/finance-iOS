import SwiftUI

struct AgentNoPlanCard: View {
    let model: AgentNoPlanCardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("没有参考计划")
                .font(DesignTypography.text(size: 13, weight: .semibold))
                .foregroundStyle(DesignTokens.fg)
            Text(model.sourceTitle)
                .font(DesignTypography.text(size: 12, weight: .semibold))
                .foregroundStyle(DesignTokens.amber)
                .accessibilityIdentifier("agent.noplan.source")
            Text(String(format: String(localized: "原因码 %@"), model.machineCode))
                .font(DesignTypography.number(size: 11, weight: .medium))
                .foregroundStyle(DesignTokens.fg2)
                .textSelection(.enabled)
                .accessibilityIdentifier("agent.noplan.code")
            Text(model.explanation)
                .font(DesignTypography.text(size: 12, weight: .regular))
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("没有参考计划：\(model.sourceTitle)，原因码 \(model.machineCode)，\(model.explanation)"))
        .accessibilityIdentifier("agent.noplan.card")
    }
}
