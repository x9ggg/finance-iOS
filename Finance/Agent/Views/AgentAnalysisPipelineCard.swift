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
                    .font(DesignTypography.text(size: 13, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                Text(verbatim: modelName)
                    .font(DesignTypography.number(size: 11, weight: .medium))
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
    let step: AgentAnalysisPipelineStep
    let status: AgentAnalysisPipelineStepStatus
    let onRetry: ((AgentAnalysisPipelineStep) -> Void)?
    let onSettings: (() -> Void)?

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
            if status.state == .failed {
                if step == .configuration, onSettings != nil {
                    Button("前往设置") { onSettings?() }
                        .font(DesignTypography.text(size: 11, weight: .semibold))
                        .accessibilityLabel(Text("前往设置以修复模型服务配置"))
                        .accessibilityIdentifier("agent.pipeline.settings")
                } else if step != .configuration, onRetry != nil,
                          AgentAnalysisPipelinePresentation.isRetryableFailure(status.detail) {
                    Button("重试") { onRetry?(step) }
                        .font(DesignTypography.text(size: 11, weight: .semibold))
                        .accessibilityLabel(Text("重试\(AgentAnalysisPipelinePresentation.title(step))"))
                        .accessibilityIdentifier("agent.pipeline.retry.\(step.rawValue)")
                }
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
    enum FailureCategory: Equatable, Sendable {
        case network, contract, authentication, configuration, cancelled, unrecoverable
        var retryable: Bool { self == .network || self == .contract }
    }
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
            if case .failure(let message) = status.detail, !message.isEmpty {
                return localizedFailureMessage(message)
            }
            return String(localized: "失败")
        case .completed:
            return completedDetail(detail: status.detail)
        }
    }

    static func accessibilityValue(step: AgentAnalysisPipelineStep, status: AgentAnalysisPipelineStepStatus) -> String {
        trailingText(step: step, status: status) ?? ""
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

    private static func completedDetail(detail: AgentAnalysisPipelineStepDetail?) -> String {
        guard let detail else { return String(localized: "完成") }
        switch detail {
        case .candleCount(let count):
            return String(format: String(localized: "已取 %lld 根"), Int64(count))
        case .partial:
            return String(localized: "部分完成")
        case .watchAndWait:
            return String(localized: "完成 · 建议观望")
        case .skipped:
            return String(localized: "已跳过")
        case .failure(let message):
            return localizedFailureMessage(message)
        }
    }

    static func localizedFailureMessage(_ message: String) -> String {
        switch message {
        case "请先配置模型": return String(localized: "请先配置模型")
        case "请先填写 HTTPS 基址": return String(localized: "请先填写 HTTPS 基址")
        case "请先输入 API Key": return String(localized: "请先输入 API Key")
        case "没有可用 K 线": return String(localized: "没有可用 K 线")
        case "K 线时间戳乱序，没有可用分析序列":
            return String(localized: "K 线时间戳乱序，没有可用分析序列")
        case "K 线时间戳重复，没有可用分析序列":
            return String(localized: "K 线时间戳重复，没有可用分析序列")
        case "净化后没有可用 K 线": return String(localized: "净化后没有可用 K 线")
        case "分析已取消": return String(localized: "分析已取消")
        default: return message
        }
    }

    static func isRetryableFailure(_ detail: AgentAnalysisPipelineStepDetail?) -> Bool {
        guard case .failure(let message) = detail else { return false }
        return failureCategory(message).retryable
    }

    static func failureCategory(_ message: String) -> FailureCategory {
        switch message {
        case "网络错误", "Network error", "请求超时", "Request timed out", "HTTP 408", "HTTP 429": return .network
        case "解码失败", "Decode failed", "契约校验失败", "Contract validation failed": return .contract
        case "认证失败", "Authentication failed", "API Key 无效": return .authentication
        case "请先配置模型", "请先填写 HTTPS 基址", "请先输入 API Key": return .configuration
        case "分析已取消", "已取消": return .cancelled
        default: return .unrecoverable
        }
    }
}
