import SwiftUI

struct AgentAnalysisPipelineCard: View {
    let progress: AgentAnalysisPipelineProgress
    let modelName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("分析管线")
                    .font(DesignTypography.text(size: 13, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                Text(verbatim: modelName)
                    .font(DesignTypography.number(size: 11, weight: .medium))
                    .foregroundStyle(DesignTokens.fg2)
                    .accessibilityIdentifier("agent.pipeline.model")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            AppHairlineDivider()

            ForEach(Array(AgentAnalysisPipelineStep.allCases.enumerated()), id: \.element) { index, step in
                AgentAnalysisPipelineRow(
                    step: step,
                    status: progress.status(for: step)
                )
                if index < AgentAnalysisPipelineStep.allCases.count - 1 {
                    AppHairlineDivider()
                        .padding(.leading, 36)
                }
            }
        }
        .background(DesignTokens.panel)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(DesignTokens.line2, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.pipeline")
    }
}

private struct AgentAnalysisPipelineRow: View {
    let step: AgentAnalysisPipelineStep
    let status: AgentAnalysisPipelineStepStatus

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(AgentAnalysisPipelinePresentation.indicatorColor(status.state))
                .frame(width: 8, height: 8)
            Text(AgentAnalysisPipelinePresentation.title(step))
                .font(DesignTypography.text(size: 13, weight: .semibold))
                .foregroundStyle(AgentAnalysisPipelinePresentation.titleColor(status.state))
                .frame(maxWidth: .infinity, alignment: .leading)
            if let trailing = AgentAnalysisPipelinePresentation.trailingText(step: step, status: status) {
                Text(trailing)
                    .font(DesignTypography.number(size: 11, weight: .medium))
                    .foregroundStyle(AgentAnalysisPipelinePresentation.detailColor(status.state))
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(AgentAnalysisPipelinePresentation.title(step)))
        .accessibilityValue(Text(AgentAnalysisPipelinePresentation.accessibilityValue(step: step, status: status)))
        .accessibilityIdentifier("agent.pipeline.\(step.rawValue)")
    }
}

enum AgentAnalysisPipelinePresentation {
    static func title(_ step: AgentAnalysisPipelineStep) -> LocalizedStringKey {
        switch step {
        case .configuration: return "模型服务配置"
        case .dailyKline: return "读取日 K"
        case .localFeatures: return "本地特征计算"
        case .stage1: return "阶段一"
        case .stage2: return "阶段二"
        }
    }

    static func trailingText(step: AgentAnalysisPipelineStep, status: AgentAnalysisPipelineStepStatus) -> String? {
        switch status.state {
        case .waiting:
            return String(localized: "等待")
        case .inProgress:
            return String(localized: "进行中")
        case .skipped:
            return String(localized: "已跳过")
        case .failed:
            if let detail = status.detail, !detail.isEmpty { return detail }
            return String(localized: "失败")
        case .completed:
            return completedDetail(step: step, detail: status.detail)
        }
    }

    static func accessibilityValue(step: AgentAnalysisPipelineStep, status: AgentAnalysisPipelineStepStatus) -> String {
        trailingText(step: step, status: status) ?? ""
    }

    static func indicatorColor(_ state: AgentAnalysisPipelineStepState) -> Color {
        switch state {
        case .waiting: return DesignTokens.raised
        case .inProgress, .completed: return DesignTokens.acc
        case .skipped: return DesignTokens.line2
        case .failed: return DesignTokens.amber
        }
    }

    static func titleColor(_ state: AgentAnalysisPipelineStepState) -> Color {
        switch state {
        case .waiting, .skipped: return DesignTokens.fg3
        case .inProgress, .completed: return DesignTokens.fg
        case .failed: return DesignTokens.amber
        }
    }

    static func detailColor(_ state: AgentAnalysisPipelineStepState) -> Color {
        switch state {
        case .failed: return DesignTokens.amber
        case .inProgress: return DesignTokens.acc
        default: return DesignTokens.fg2
        }
    }

    private static func completedDetail(step: AgentAnalysisPipelineStep, detail: String?) -> String {
        guard let detail, !detail.isEmpty else {
            return String(localized: "完成")
        }
        if step == .stage1, detail == "建议观望" || detail == "完成 · 建议观望" {
            return String(localized: "完成 · 建议观望")
        }
        if step == .dailyKline, let count = Int(detail) {
            return String(format: String(localized: "已取 %lld 根"), Int64(count))
        }
        if detail == "部分完成" {
            return String(localized: "部分完成")
        }
        return detail
    }
}
