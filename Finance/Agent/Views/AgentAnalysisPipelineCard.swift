import SwiftUI

struct AgentAnalysisPipelineCard: View {
    let progress: AgentAnalysisPipelineProgress
    let modelName: String
    var onRetry: ((AgentAnalysisPipelineStep) -> Void)? = nil
    var onSettings: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("分析管线")
                    .font(DesignTypography.text(.subheadline, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                Text(verbatim: modelName)
                    .font(DesignTypography.number(.caption, weight: .medium))
                    .foregroundStyle(DesignTokens.fg2)
                    // Keep the configured model in the spoken label so VoiceOver and
                    // XCTest expose the same dynamic value as the visible row.
                    .accessibilityLabel(Text(verbatim: modelName))
                    .accessibilityHint(Text("模型"))
                    .accessibilityIdentifier("agent.pipeline.model")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            AppHairlineDivider()

            ForEach(Array(AgentAnalysisPipelineStep.allCases.enumerated()), id: \.element) { index, step in
                AgentAnalysisPipelineRow(
                    step: step,
                    status: progress.status(for: step),
                    onRetry: onRetry,
                    onSettings: onSettings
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
        .accessibilityLabel(Text("分析管线，5个步骤"))
        .accessibilityIdentifier("agent.pipeline")
    }
}

private struct AgentAnalysisPipelineRow: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let step: AgentAnalysisPipelineStep
    let status: AgentAnalysisPipelineStepStatus
    let onRetry: ((AgentAnalysisPipelineStep) -> Void)?
    let onSettings: (() -> Void)?

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    rowContent
                    recoveryAction
                }
            } else {
                HStack(spacing: 10) {
                    rowContent
                    recoveryAction
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(AgentAnalysisPipelinePresentation.title(step)))
        .accessibilityValue(Text(verbatim: AgentAnalysisPipelinePresentation.accessibilityValue(status: status, locale: locale)))
        .accessibilityIdentifier("agent.pipeline.\(step.rawValue)")
    }

    private var rowContent: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .fill(AgentAnalysisPipelinePresentation.indicatorColor(status.state))
                .frame(width: 8, height: 8)
            Text(AgentAnalysisPipelinePresentation.title(step))
                .font(DesignTypography.text(.subheadline, weight: .semibold))
                .foregroundStyle(AgentAnalysisPipelinePresentation.titleColor(status.state))
                .frame(maxWidth: .infinity, alignment: .leading)
            if let trailing = AgentAnalysisPipelinePresentation.trailingText(status: status, locale: locale) {
                Text(verbatim: trailing)
                    .font(DesignTypography.number(.caption, weight: .medium))
                    .foregroundStyle(AgentAnalysisPipelinePresentation.detailColor(status.state))
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var recoveryAction: some View {
        if status.state == .failed, case .failure(let failure) = status.detail {
            switch failure.recovery {
            case .settings:
                if onSettings != nil {
                    Button("前往设置") { onSettings?() }
                        .font(DesignTypography.text(.caption, weight: .semibold))
                        .accessibilityLabel(Text("前往设置以修复模型服务配置"))
                        .accessibilityIdentifier("agent.pipeline.settings")
                }
            case .retry:
                if onRetry != nil {
                    Button("重试") { onRetry?(step) }
                        .font(DesignTypography.text(.caption, weight: .semibold))
                        .accessibilityLabel(Text("重试") + Text(verbatim: " ") + Text(AgentAnalysisPipelinePresentation.title(step)))
                        .accessibilityIdentifier("agent.pipeline.retry.\(step.rawValue)")
                }
            case .none:
                EmptyView()
            }
        }
    }
}
