import SwiftUI

struct AgentFollowUpTurn: Identifiable, Equatable {
    let id: String
    var userText: String
    var assistantText: String
    var isPeerComparison: Bool
}

struct AgentFollowUpTranscript: View {
    let turns: [AgentFollowUpTurn]
    let streamingText: String
    let showsPeerNotice: Bool
    let remainingSuggestions: [AgentFollowUpSuggestion]
    let isStreaming: Bool
    let onAsk: (AgentFollowUpSuggestion) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("追问")
                .font(DesignTypography.text(size: 12, weight: .semibold))
                .foregroundStyle(DesignTokens.fg2)
            if showsPeerNotice {
                Text(AgentFollowUpCopy.crossSectionNotice)
                    .font(DesignTypography.text(size: 12, weight: .medium))
                    .foregroundStyle(DesignTokens.amber)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("agent.followup.cross-section")
            }
            ForEach(Array(turns.enumerated()), id: \.element.id) { _, turn in
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: turn.userText)
                        .font(DesignTypography.text(size: 13, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg)
                    if !turn.assistantText.isEmpty {
                        Text(turn.assistantText)
                            .font(DesignTypography.text(size: 13, weight: .regular))
                            .foregroundStyle(DesignTokens.fg)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    if turn.isPeerComparison {
                        Text(AgentFollowUpCopy.crossSectionNotice)
                            .font(DesignTypography.text(size: 11, weight: .medium))
                            .foregroundStyle(DesignTokens.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .contain)
            }
            if isStreaming {
                Text(streamingText)
                    .font(DesignTypography.text(size: 13, weight: .regular))
                    .foregroundStyle(DesignTokens.fg)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("agent.followup.stream")
            }
            if !remainingSuggestions.isEmpty, !isStreaming {
                suggestionChips
            }
        }
    }

    private var suggestionChips: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 148), spacing: 8, alignment: .leading)],
            alignment: .leading,
            spacing: 8
        ) {
            ForEach(remainingSuggestions) { item in
                Button {
                    onAsk(item)
                } label: {
                    Text(verbatim: item.text)
                        .font(DesignTypography.text(size: 12, weight: .medium))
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
                .accessibilityLabel(Text(verbatim: item.text))
                .accessibilityIdentifier(item.accessibilityIdentifier)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

struct AgentFollowUpInputBar: View {
    @Binding var draft: String
    var isEnabled: Bool
    var onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            TextField("继续追问", text: $draft, axis: .vertical)
                .font(DesignTypography.text(size: 13, weight: .regular))
                .foregroundStyle(DesignTokens.fg)
                .lineLimit(1...4)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .submitLabel(.send)
                .onSubmit(onSubmit)
                .accessibilityIdentifier("agent.followup.input")
            Button("发送", action: onSubmit)
                .font(DesignTypography.text(size: 13, weight: .semibold))
                .foregroundStyle(isEnabled && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? DesignTokens.acc
                    : DesignTokens.fg3)
                .disabled(!isEnabled || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("agent.followup.send")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(DesignTokens.panel)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(DesignTokens.line)
                .frame(height: 1)
        }
    }
}
