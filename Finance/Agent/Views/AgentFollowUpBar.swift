import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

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
    @FocusState private var isInputFocused: Bool

    private var canSend: Bool {
        isEnabled && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var inputAccessibilityLabel: LocalizedStringKey {
        isEnabled ? "追问输入" : "追问输入（暂不可用）"
    }

    private var sendAccessibilityValue: LocalizedStringKey {
        canSend ? "可用" : "不可用"
    }

    private func submit() {
        isInputFocused = false
        #if canImport(UIKit)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        onSubmit()
    }

    var body: some View {
        HStack(spacing: 10) {
            TextField(placeholder, text: $draft, axis: .vertical)
                .focused($isInputFocused)
                .font(DesignTypography.text(.body, weight: .regular))
                .foregroundStyle(DesignTokens.fg)
                .lineLimit(1...4)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .submitLabel(.send)
                .onSubmit(submit)
                .disabled(!isEnabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(DesignTokens.raised)
                .clipShape(Capsule())
                .accessibilityLabel(Text(inputAccessibilityLabel))
                .accessibilityIdentifier("agent.followup.input")

            Button(action: submit) {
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
