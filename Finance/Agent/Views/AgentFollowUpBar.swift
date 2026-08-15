import SwiftUI

enum AgentFollowUpPresentation {
    static func text(_ suggestion: AgentFollowUpSuggestion) -> String {
        text(suggestion, locale: .current)
    }

    static func text(_ suggestion: AgentFollowUpSuggestion, locale: Locale) -> String {
        switch suggestion {
        case .direction:
            return AgentViewsSemanticLocalizer.localized("程序投票的方向依据是什么？", locale: locale)
        case .invalidation:
            return AgentViewsSemanticLocalizer.localized("结构失效位在哪，破了意味着什么？", locale: locale)
        case .peers:
            return AgentViewsSemanticLocalizer.localized("和同业比，这只股票算强还是弱？", locale: locale)
        case .geometry:
            return AgentViewsSemanticLocalizer.localized("最近几根 K 线的逐棒几何怎么读？", locale: locale)
        }
    }

    static func crossSectionNotice(locale: Locale = .current) -> String {
        AgentViewsSemanticLocalizer.localized("本次分析未纳入板块横截面数据。", locale: locale)
    }

    static var crossSectionNotice: String {
        crossSectionNotice(locale: .current)
    }

    static func matchingSuggestion(_ text: String, locale: Locale = .current) -> AgentFollowUpSuggestion? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return AgentFollowUpSuggestion.allCases.first { self.text($0, locale: locale) == trimmed }
    }
}

enum AgentMessageAccessibility {
    static func user(_ message: String, locale: Locale = .current) -> String {
        String(format: AgentViewsSemanticLocalizer.localized("用户消息：%@", locale: locale), locale: locale, message)
    }

    static func assistant(_ message: String, locale: Locale = .current) -> String {
        guard !message.isEmpty else { return AgentViewsSemanticLocalizer.localized("AI 正在回复", locale: locale) }
        return String(format: AgentViewsSemanticLocalizer.localized("AI 回复：%@", locale: locale), locale: locale, message)
    }

    static func retry(turnID: String, locale: Locale = .current) -> String {
        String(format: AgentViewsSemanticLocalizer.localized("重试追问 %@", locale: locale), locale: locale, turnID)
    }
}

enum AgentFollowUpFailurePresentation {
    static func reason(_ failure: AgentFollowUpFailure, locale: Locale = .current) -> String {
        switch failure.reason {
        case .networkUnavailable: return AgentViewsSemanticLocalizer.localized("追问请求未能完成", locale: locale)
        case .requestTimedOut: return AgentViewsSemanticLocalizer.localized("追问请求已超时", locale: locale)
        case .authenticationRejected: return AgentViewsSemanticLocalizer.localized("追问服务拒绝了认证", locale: locale)
        case .invalidConfiguration: return AgentViewsSemanticLocalizer.localized("模型服务配置需要修复", locale: locale)
        case .contractExhausted: return AgentViewsSemanticLocalizer.localized("追问服务输出无法解析", locale: locale)
        case .quotaExhausted: return AgentViewsSemanticLocalizer.localized("模型服务额度已耗尽", locale: locale)
        case .tokenBudgetExhausted: return AgentViewsSemanticLocalizer.localized("本次追问的 token 预算不足", locale: locale)
        case .unexpected:
            switch failure.cause {
            case .modelHTTP(let status):
                let base = AgentViewsSemanticLocalizer.localized(
                    "追问服务返回了无法恢复的错误",
                    locale: locale
                )
                return "\(base) · HTTP \(status)"
            case .repositoryLoad:
                return AgentViewsSemanticLocalizer.localized("加载失败", locale: locale)
            case .repositoryDecode, .repositoryHTTP(_), .repositoryAllSources,
                 .providerFailure, .providerTransport, .modelContractOutput, .none:
                return AgentViewsSemanticLocalizer.localized("追问服务返回了无法恢复的错误", locale: locale)
            }
        }
    }

    static func nextStep(_ failure: AgentFollowUpFailure, locale: Locale = .current) -> String {
        switch failure.recovery {
        case .retry: return AgentViewsSemanticLocalizer.localized("请检查网络后重试追问；已发送的问题会保留。", locale: locale)
        case .settings: return AgentViewsSemanticLocalizer.localized("请前往设置检查服务地址、API Key 或额度。", locale: locale)
        case .none: return AgentViewsSemanticLocalizer.localized("请稍后重新提问。", locale: locale)
        }
    }
}

struct AgentFollowUpTurn: Identifiable, Equatable {
    let id: String
    var userText: String
    var assistantText: String
    var isPeerComparison: Bool
    var failure: AgentFollowUpFailure? = nil
}

enum AgentFollowUpTranscriptRecovery {
    /// Settings repair retires the actor, not the in-memory transcript. Only
    /// the failed turn's action changes so retry can reuse its one user bubble.
    static func makeSettingsFailuresRetryable(
        _ turns: [AgentFollowUpTurn]
    ) -> [AgentFollowUpTurn] {
        turns.map { turn in
            guard let failure = turn.failure,
                  failure.recovery == .settings else { return turn }
            var repaired = turn
            repaired.failure = AgentFollowUpFailure(
                category: failure.category,
                reason: failure.reason,
                recovery: .retry,
                cause: failure.cause
            )
            return repaired
        }
    }
}

struct AgentFollowUpTranscript: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let turns: [AgentFollowUpTurn]
    let streamingText: String
    let showsPeerNotice: Bool
    let remainingSuggestions: [AgentFollowUpSuggestion]
    let isStreaming: Bool
    let onAsk: (AgentFollowUpSuggestion) -> Void
    let onRetry: (String) -> Void
    let onSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("追问")
                .font(DesignTypography.text(.callout, weight: .semibold))
                .foregroundStyle(DesignTokens.fg2)
                .accessibilityAddTraits(.isHeader)
            if showsPeerNotice {
                    Text(verbatim: AgentFollowUpPresentation.crossSectionNotice(locale: locale))
                    .font(DesignTypography.text(.callout, weight: .medium))
                    .foregroundStyle(DesignTokens.amber)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("agent.followup.cross-section")
            }
            ForEach(Array(turns.enumerated()), id: \.element.id) { _, turn in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Spacer(minLength: 24)
                        Text(verbatim: turn.userText)
                            .font(DesignTypography.text(.body, weight: .semibold))
                            .foregroundStyle(DesignTokens.accInk)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(DesignTokens.acc)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .frame(maxWidth: bubbleMaxWidth, alignment: .trailing)
                            .accessibilityLabel(Text(verbatim: AgentMessageAccessibility.user(turn.userText, locale: locale)))
                            .accessibilityIdentifier("agent.followup.user-bubble.\(turn.id)")
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("agent.followup.user-message.\(turn.id)")
                    if !turn.assistantText.isEmpty {
                        HStack {
                            Text(verbatim: turn.assistantText)
                                .font(DesignTypography.text(.body, weight: .regular))
                                .foregroundStyle(DesignTokens.fg)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                                .frame(maxWidth: bubbleMaxWidth, alignment: .leading)
                                .accessibilityLabel(Text(verbatim: AgentMessageAccessibility.assistant(turn.assistantText, locale: locale)))
                                .accessibilityIdentifier("agent.followup.assistant-message.\(turn.id)")
                            Spacer(minLength: 24)
                        }
                    }
                    if let failure = turn.failure {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: AgentFollowUpFailurePresentation.reason(failure, locale: locale))
                                .font(DesignTypography.text(.callout, weight: .semibold))
                                .foregroundStyle(DesignTokens.amber)
                            Text(verbatim: AgentFollowUpFailurePresentation.nextStep(failure, locale: locale))
                                .font(DesignTypography.text(.caption, weight: .medium))
                                .foregroundStyle(DesignTokens.fg2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("agent.followup.error.\(turn.id)")
                        switch failure.recovery {
                        case .retry:
                            Button("重试") { onRetry(turn.id) }
                                .buttonStyle(.bordered)
                                .accessibilityLabel(Text(verbatim: AgentMessageAccessibility.retry(turnID: turn.id, locale: locale)))
                                .accessibilityIdentifier("agent.followup.retry.\(turn.id)")
                        case .settings:
                            Button("前往设置", action: onSettings)
                                .buttonStyle(.bordered)
                                .accessibilityLabel(Text("前往设置以修复模型服务配置"))
                                .accessibilityIdentifier("agent.followup.settings.\(turn.id)")
                        case .none:
                            EmptyView()
                        }
                    }
                    if turn.isPeerComparison {
                        Text(verbatim: AgentFollowUpPresentation.crossSectionNotice(locale: locale))
                            .font(DesignTypography.text(.caption, weight: .medium))
                            .foregroundStyle(DesignTokens.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .contain)
            }
            if isStreaming {
                HStack {
                    Text(verbatim: streamingText)
                        .font(DesignTypography.text(.body, weight: .regular))
                        .foregroundStyle(DesignTokens.fg)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .frame(maxWidth: bubbleMaxWidth, alignment: .leading)
                        .accessibilityLabel(Text(verbatim: AgentMessageAccessibility.assistant(streamingText, locale: locale)))
                        .accessibilityIdentifier("agent.followup.stream")
                    Spacer(minLength: 24)
                }
            }
            if !remainingSuggestions.isEmpty, !isStreaming {
                suggestionChips
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.followup.transcript")
    }

    private var suggestionChips: some View {
        LazyVGrid(
            columns: suggestionColumns,
            alignment: .leading,
            spacing: 8
        ) {
            ForEach(remainingSuggestions) { item in
                Button {
                    onAsk(item)
                } label: {
                    Text(verbatim: AgentFollowUpPresentation.text(item, locale: locale))
                        .font(DesignTypography.text(.callout, weight: .medium))
                        .foregroundStyle(DesignTokens.acc)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DesignTokens.accSoft)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(DesignTokens.acc, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .accessibilityLabel(Text(verbatim: AgentFollowUpPresentation.text(item, locale: locale)))
                .accessibilityIdentifier(item.accessibilityIdentifier)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var bubbleMaxWidth: CGFloat {
        // Keep the transcript bubbles narrower than the page at every text size.
        // A finite cap still lets accessibility text wrap while preventing the
        // trailing HStack from expanding the bubble to the full viewport.
        300
    }

    private var suggestionColumns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            return [GridItem(.flexible(minimum: 0), spacing: 8, alignment: .leading)]
        }
        return [GridItem(.adaptive(minimum: 148), spacing: 8, alignment: .leading)]
    }
}

struct AgentFollowUpInputBar: View {
    @Binding var draft: String
    var isEnabled: Bool
    var placeholder: LocalizedStringKey = "继续追问"
    var onSubmit: () -> Void

    private var canSend: Bool {
        isEnabled && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var inputAccessibilityLabel: LocalizedStringKey {
        isEnabled ? "追问输入" : "追问输入（暂不可用）"
    }

    private var sendAccessibilityValue: LocalizedStringKey {
        canSend ? "可用" : "不可用"
    }

    var body: some View {
        HStack(spacing: 10) {
            TextField(placeholder, text: $draft, axis: .vertical)
                .font(DesignTypography.text(.body, weight: .regular))
                .foregroundStyle(DesignTokens.fg)
                .lineLimit(1...4)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .submitLabel(.send)
                .onSubmit(onSubmit)
                .disabled(!isEnabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(DesignTokens.raised)
                .clipShape(Capsule())
                .accessibilityLabel(Text(inputAccessibilityLabel))
                .accessibilityIdentifier("agent.followup.input")

            Button(action: onSubmit) {
                Image(systemName: "arrow.up")
                    .font(DesignTypography.text(.body, weight: .bold))
                    .foregroundStyle(DesignTokens.accInk)
                    .frame(width: 36, height: 36)
                    .background(canSend ? DesignTokens.acc : DesignTokens.fg3)
                    .clipShape(Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel(Text("发送"))
            .accessibilityValue(Text(sendAccessibilityValue))
            .accessibilityIdentifier("agent.followup.send")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(DesignTokens.panel)
        .overlay(alignment: .top) {
            AppHairlineDivider()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.followup.composer")
    }
}
