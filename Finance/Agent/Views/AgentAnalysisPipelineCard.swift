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

enum AgentAnalysisPipelineStatusTone: String, Sendable, Equatable {
    case waiting
    case skipped
    case inProgress
    case completed
    case failed
}

enum AgentAnalysisPipelineToneColor: String, Sendable, Equatable {
    case low
    case blue
    case green
    case red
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

    static func trailingText(status: AgentAnalysisPipelineStepStatus, locale: Locale = .current) -> String? {
        switch status.state {
        case .waiting:
            return AgentViewsSemanticLocalizer.localized("等待", locale: locale)
        case .inProgress:
            return AgentViewsSemanticLocalizer.localized("进行中", locale: locale)
        case .skipped:
            return AgentViewsSemanticLocalizer.localized("已跳过", locale: locale)
        case .failed:
            if case .failure(let failure) = status.detail {
                return failureReason(failure, locale: locale)
            }
            return AgentViewsSemanticLocalizer.localized("失败", locale: locale)
        case .completed:
            return completedDetail(detail: status.detail, locale: locale)
        }
    }

    static func accessibilityValue(status: AgentAnalysisPipelineStepStatus, locale: Locale = .current) -> String {
        trailingText(status: status, locale: locale) ?? ""
    }

    static func indicatorColor(_ state: AgentAnalysisPipelineStepState) -> Color {
        switch toneColorRole(state) {
        case .low:
            return state == .waiting ? DesignTokens.raised : DesignTokens.line2
        case .blue:
            return DesignTokens.acc
        case .green:
            return DesignTokens.gainLossColor(for: .green)
        case .red:
            return DesignTokens.gainLossColor(for: .red)
        }
    }

    static func titleColor(_ state: AgentAnalysisPipelineStepState) -> Color {
        switch toneColorRole(state) {
        case .low: return DesignTokens.fg3
        case .blue: return DesignTokens.fg
        case .green: return DesignTokens.gainLossColor(for: .green)
        case .red: return DesignTokens.gainLossColor(for: .red)
        }
    }

    static func detailColor(_ state: AgentAnalysisPipelineStepState) -> Color {
        switch toneColorRole(state) {
        case .low: return DesignTokens.fg2
        case .blue: return DesignTokens.acc
        case .green: return DesignTokens.gainLossColor(for: .green)
        case .red: return DesignTokens.gainLossColor(for: .red)
        }
    }

    static func statusTone(_ state: AgentAnalysisPipelineStepState) -> AgentAnalysisPipelineStatusTone {
        switch state {
        case .waiting: return .waiting
        case .skipped: return .skipped
        case .inProgress: return .inProgress
        case .completed: return .completed
        case .failed: return .failed
        }
    }

    static func toneColorRole(_ state: AgentAnalysisPipelineStepState) -> AgentAnalysisPipelineToneColor {
        switch state {
        case .waiting, .skipped: return .low
        case .inProgress: return .blue
        case .completed: return .green
        case .failed: return .red
        }
    }

    private static func completedDetail(detail: AgentAnalysisPipelineStepDetail?, locale: Locale) -> String {
        guard let detail else { return AgentViewsSemanticLocalizer.localized("完成", locale: locale) }
        switch detail {
        case .candleCount(let count):
            return String(format: AgentViewsSemanticLocalizer.localized("已取 %lld 根", locale: locale), locale: locale, Int64(count))
        case .partial:
            return AgentViewsSemanticLocalizer.localized("部分完成", locale: locale)
        case .watchAndWait:
            return AgentViewsSemanticLocalizer.localized("完成 · 建议观望", locale: locale)
        case .skipped:
            return AgentViewsSemanticLocalizer.localized("已跳过", locale: locale)
        case .cancelled:
            return AgentViewsSemanticLocalizer.localized("已停止", locale: locale)
        case .failure(let failure):
            return failureReason(failure, locale: locale)
        }
    }

    static func failureReason(_ failure: AgentAnalysisFailure, locale: Locale = .current) -> String {
        switch failure.cause {
        case .repositoryDecode:
            return AgentViewsSemanticLocalizer.localized("刷新失败：响应无法解析", locale: locale)
        case .repositoryHTTP(let status):
            return String(
                format: AgentViewsSemanticLocalizer.localized("刷新失败：HTTP %lld", locale: locale),
                locale: locale,
                Int64(status)
            )
        case .modelHTTP(let status) where failure.reason == .unexpected:
            return String(
                format: AgentViewsSemanticLocalizer.localized("模型服务返回了无法恢复的错误 · HTTP %lld", locale: locale),
                locale: locale,
                Int64(status)
            )
        default:
            break
        }
        switch failure.reason {
        case .missingModel: return AgentViewsSemanticLocalizer.localized("尚未选择分析模型", locale: locale)
        case .missingEndpoint: return AgentViewsSemanticLocalizer.localized("尚未配置模型服务地址", locale: locale)
        case .invalidEndpoint: return AgentViewsSemanticLocalizer.localized("模型服务地址无效", locale: locale)
        case .missingCredential: return AgentViewsSemanticLocalizer.localized("尚未配置 API Key", locale: locale)
        case .networkUnavailable: return AgentViewsSemanticLocalizer.localized("网络请求未能完成", locale: locale)
        case .requestTimedOut: return AgentViewsSemanticLocalizer.localized("网络请求已超时", locale: locale)
        case .authenticationRejected: return AgentViewsSemanticLocalizer.localized("模型服务拒绝了认证", locale: locale)
        case .contractExhausted: return AgentViewsSemanticLocalizer.localized("模型输出在重试后仍不符合契约", locale: locale)
        case .noUsableBars: return AgentViewsSemanticLocalizer.localized("没有可用于分析的已收盘 K 线", locale: locale)
        case .unsupportedData: return AgentViewsSemanticLocalizer.localized("当前数据源不支持所需日 K 数据", locale: locale)
        case .quotaExhausted: return AgentViewsSemanticLocalizer.localized("模型服务额度已耗尽", locale: locale)
        case .tokenBudgetExhausted: return AgentViewsSemanticLocalizer.localized("本次分析的 token 预算不足", locale: locale)
        case .unexpected:
            switch failure.cause {
            case .modelHTTP(let status):
                return String(
                    format: AgentViewsSemanticLocalizer.localized("模型服务返回了无法恢复的错误 · HTTP %lld", locale: locale),
                    locale: locale,
                    Int64(status)
                )
            case .repositoryHTTP(let status):
                return String(
                    format: AgentViewsSemanticLocalizer.localized("刷新失败：HTTP %lld", locale: locale),
                    locale: locale,
                    Int64(status)
                )
            case .repositoryDecode:
                return AgentViewsSemanticLocalizer.localized("刷新失败：响应无法解析", locale: locale)
            case .repositoryLoad:
                return AgentViewsSemanticLocalizer.localized("加载失败", locale: locale)
            case .repositoryAllSources:
                return AgentViewsSemanticLocalizer.localized("加载失败", locale: locale)
            case .providerFailure, .providerTransport, .modelContractOutput, .none:
                return AgentViewsSemanticLocalizer.localized("分析服务返回了无法恢复的错误", locale: locale)
            }
        }
    }

    static func failureNextStep(_ failure: AgentAnalysisFailure, locale: Locale = .current) -> String {
        switch failure.recovery {
        case .retry:
            return AgentViewsSemanticLocalizer.localized("请重试当前步骤；已完成的分析结果会保留。", locale: locale)
        case .settings:
            return AgentViewsSemanticLocalizer.localized("请前往设置检查模型、服务地址、API Key 或额度。", locale: locale)
        case .none:
            switch failure.cause {
            case .repositoryLoad, .repositoryDecode, .repositoryAllSources, .providerTransport,
                 .repositoryHTTP(_):
                return AgentViewsSemanticLocalizer.localized("请稍后刷新行情，确认取得有效日 K 后再分析。", locale: locale)
            default:
                break
            }
            switch failure.reason {
            case .noUsableBars:
                return AgentViewsSemanticLocalizer.localized("请稍后刷新行情，确认取得有效日 K 后再分析。", locale: locale)
            case .unsupportedData:
                return AgentViewsSemanticLocalizer.localized("请返回并选择支持日 K 的市场或数据源。", locale: locale)
            case .tokenBudgetExhausted:
                return AgentViewsSemanticLocalizer.localized("请新建一次分析并减少本次模型上下文。", locale: locale)
            default:
                return AgentViewsSemanticLocalizer.localized("请稍后新建一次分析；若问题持续，请检查模型设置。", locale: locale)
            }
        }
    }

    static func failureAccessibilityLabel(_ failure: AgentAnalysisFailure, locale: Locale = .current) -> String {
        failureReason(failure, locale: locale) + " " + failureNextStep(failure, locale: locale)
    }
}
